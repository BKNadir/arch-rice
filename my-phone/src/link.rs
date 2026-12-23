//! The lasting link to the phone through the relay: finds or wakes the phone, carries messages in
//! acknowledged packets, and matches replies to their requests.

use std::collections::HashMap;
use std::sync::mpsc::{self, RecvTimeoutError};
use std::sync::{Arc, Condvar, Mutex, MutexGuard, PoisonError};
use std::time::{Duration, Instant};

use rmpv::Value;

use crate::Outcome;
use crate::pipe::{MOVED, Pipe, Sender};
use crate::relay::{Client, guid, hex};

const PLATFORM: u64 = 1;
const RESPONSE: &str = "/internal/response";
const VALIDATION: &str = "/SessionValidation";
/// What this computer supports, in the phone's numbering: this exchange, lasting channels and the choice
/// of transport.
const SUPPORTED: &[u64] = &[1, 2, 3];
const ACK: Duration = Duration::from_secs(15);
const WAKE: Duration = Duration::from_secs(20);
const FRAGMENT: usize = 16 * 1024 * 1024;
const RETRY_FIRST: Duration = Duration::from_secs(5);
/// The pauses between two calls to a phone that does not come.
const CALL_FIRST: Duration = Duration::from_secs(3);
/// How long the phone stays when it stays.
const STAY: Duration = Duration::from_secs(60);
const CALL_LAST: Duration = Duration::from_secs(900);
const RETRY_LAST: Duration = Duration::from_secs(300);

#[derive(Debug, Clone, Default, PartialEq)]
pub struct Message {
    /// Whether it belongs to the link itself rather than to a feature.
    pub platform: bool,
    pub headers: Vec<(String, String)>,
    pub body: Vec<u8>,
    /// What made this computer send it, told beside the message: the phone acts on some requests only
    /// when it knows.
    /// The ids its content is followed by, which its envelope must repeat.
    pub vector: Option<String>,
    pub trail: Option<String>,
    pub why: Option<Why>,
}

/// What the user did, what it is part of, in the phone's words.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Why {
    pub trigger: &'static str,
    pub scenario: &'static str,
    pub by_user: bool,
}

impl Message {
    pub fn header(&self, name: &str) -> Option<&str> {
        self.headers.iter().find(|(known, _)| known == name).map(|(_, value)| value.as_str())
    }

    pub fn new(platform: bool, headers: &[(&str, &str)], body: Vec<u8>) -> Self {
        let headers = headers.iter().map(|(name, value)| ((*name).to_owned(), (*value).to_owned())).collect();
        Self { platform, headers, body, why: None, vector: None, trail: None }
    }

    fn encode(&self) -> Vec<u8> {
        let mut table = (self.headers.len() as i32).to_le_bytes().to_vec();
        for text in self.headers.iter().flat_map(|(name, value)| [name, value]) {
            table.extend((text.len() as i32).to_le_bytes());
            table.extend(text.as_bytes());
        }
        let mut out = vec![1];
        out.extend((table.len() as i32).to_le_bytes());
        out.extend(table);
        out.extend((self.body.len() as i64).to_le_bytes());
        out.extend(&self.body);
        out
    }

    fn decode(platform: bool, bytes: &[u8]) -> Outcome<Self> {
        fn take<'a>(rest: &mut &'a [u8], length: usize) -> Outcome<&'a [u8]> {
            let (taken, left) = rest.split_at_checked(length).ok_or("a message is cut short")?;
            *rest = left;
            Ok(taken)
        }
        fn length(rest: &mut &[u8]) -> Outcome<usize> {
            Ok(usize::try_from(i32::from_le_bytes(take(rest, 4)?.try_into()?))?)
        }
        let mut rest = bytes;
        if take(&mut rest, 1)? != [1] {
            return Err("a message has an unknown version".into());
        }
        // The headers' total size: the phone leaves the count out of it, so the texts' own sizes decide.
        length(&mut rest)?;
        let mut headers = Vec::new();
        for _ in 0..length(&mut rest)? {
            let mut text = || -> Outcome<String> {
                let size = length(&mut rest)?;
                Ok(String::from_utf8(take(&mut rest, size)?.to_vec())?)
            };
            headers.push((text()?, text()?));
        }
        let size = usize::try_from(i64::from_le_bytes(take(&mut rest, 8)?.try_into()?))?;
        Ok(Self { platform, headers, body: take(&mut rest, size)?.to_vec(), why: None, vector: None, trail: None })
    }
}

#[derive(Default)]
struct State {
    /// The hub connection, its region and the access it was opened with.
    hub: Option<Sender>,
    region: Option<String>,
    /// How many times the hub was joined.
    connection: u64,
    access: String,
    /// Whether the phone is on the hub too.
    present: bool,
    /// The phone is known to be awake: no use waiting longer to call it.
    awake: bool,
    invocation: u64,
    sequence: i64,
    message: i64,
    acks: HashMap<i64, mpsc::Sender<bool>>,
    replies: HashMap<String, mpsc::Sender<Message>>,
    parts: HashMap<(String, i64), Vec<Option<Vec<u8>>>>,
}

pub struct Link {
    client: Client,
    session: String,
    state: Mutex<State>,
    changed: Condvar,
    /// Held while a message is sent: the phone takes one fragment at a time.
    turn: Mutex<()>,
    events: mpsc::Sender<Event>,
}

pub enum Event {
    /// The phone joined or left.
    Present(bool),
    Request(Message),
}

/// Prints what crosses the link, for the person who builds it; never on by default, since it is private.
pub fn trace(text: impl FnOnce() -> String) {
    if std::env::var_os("MY_PHONE_TRACE").is_some() {
        eprintln!("{}", text());
    }
}

fn map(entries: Vec<(&str, Value)>) -> Value {
    Value::Map(entries.into_iter().map(|(name, value)| (name.into(), value)).collect())
}

fn entry<'a>(map: &'a Value, name: &str) -> &'a Value {
    map.as_map()
        .and_then(|entries| entries.iter().find(|(key, _)| key.as_str() == Some(name)))
        .map_or(&Value::Nil, |(_, value)| value)
}

fn context(names: &[(&str, &str)], trail: Option<&str>, vector: Option<&str>) -> Value {
    map(vec![
        ("TraceId", trail.map_or_else(|| hex(16), str::to_owned).into()),
        ("ParentId", vector.map_or_else(|| hex(8), str::to_owned).into()),
        ("TraceFlags", 0.into()),
        ("TraceState", map(names.iter().map(|(name, value)| (*name, (*value).into())).collect())),
    ])
}

impl Link {
    pub fn new(client: Client) -> (Arc<Self>, mpsc::Receiver<Event>) {
        let (events, receiver) = mpsc::channel();
        let link = Self {
            client,
            session: guid(),
            state: Mutex::default(),
            changed: Condvar::new(),
            turn: Mutex::default(),
            events,
        };
        (Arc::new(link), receiver)
    }

    fn state(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(PoisonError::into_inner)
    }

    pub fn is(&self, other: &Self) -> bool {
        std::ptr::eq(self, other)
    }

    pub fn present(&self) -> bool {
        self.state().present
    }

    /// Keeps the hub connection up, for ever.
    pub fn run(&self) -> ! {
        let mut pause = RETRY_FIRST;
        loop {
            let started = Instant::now();
            let mut moved = false;
            if let Err(e) = self.connection() {
                eprintln!("my-phone: relay: {e}");
                moved = e.to_string() == MOVED;
            }
            let was_present = {
                let mut state = self.state();
                state.hub = None;
                state.region = None;
                state.acks.clear();
                state.parts.clear();
                std::mem::take(&mut state.present)
            };
            self.changed.notify_all();
            if was_present {
                let _ = self.events.send(Event::Present(false));
            }
            pause = if started.elapsed() > STAY { RETRY_FIRST } else { (pause * 2).min(RETRY_LAST) };
            std::thread::sleep(if moved { Duration::from_secs(1) } else { pause });
        }
    }

    fn connection(&self) -> Outcome {
        let access = self.client.sign_in()?;
        let (address, bearer) = self.client.negotiate(&access)?;
        let mut headers = self.client.hub_headers();
        headers.push(("Authorization", format!("Bearer {bearer}")));
        let pipe = Pipe::open(&address, &headers)?;
        {
            let mut state = self.state();
            state.hub = Some(pipe.sender());
            state.connection += 1;
            state.access = access;
        }
        self.changed.notify_all();
        self.greet()?;
        pipe.run(|frame| self.frame(&frame))
    }

    fn invoke(&self, method: &str, arguments: Vec<Value>) -> Outcome {
        let mut state = self.state();
        state.invocation += 1;
        let id = state.invocation.to_string();
        trace(|| format!("> {method} #{id}"));
        let hub = state.hub.as_ref().ok_or("the relay is not connected")?;
        hub.send(&Value::Array(vec![
            1.into(),
            Value::Map(Vec::new()),
            id.into(),
            method.into(),
            Value::Array(arguments),
            Value::Array(Vec::new()),
        ]))
    }

    /// Tells the phone this computer is on the hub.
    fn greet(&self) -> Outcome {
        let why = [("ypScenarioId", "SendConnectedMessage"), ("ypTriggerId", "ConnectingWithPartner")];
        let phone = self.client.identity.phone.as_str();
        self.invoke("SendConnectedAsync", vec![context(&why, None, None), phone.into(), Value::Map(Vec::new())])
    }

    fn from_phone(&self, sender: &Value) -> bool {
        sender.as_str().is_some_and(|sender| sender.eq_ignore_ascii_case(&self.client.identity.phone))
    }

    fn joined(&self) {
        let new = !std::mem::replace(&mut self.state().present, true);
        self.changed.notify_all();
        if new {
            let _ = self.events.send(Event::Present(true));
        }
    }

    fn frame(&self, frame: &Value) -> Outcome {
        let fields = frame.as_array().ok_or("the hub sent an unknown frame")?;
        let field = |index: usize| fields.get(index).unwrap_or(&Value::Nil);
        match field(0).as_u64() {
            Some(1) => {
                let arguments = field(4).as_array().map_or(&[][..], Vec::as_slice);
                self.called(field(3).as_str().unwrap_or_default(), arguments)
            }
            Some(3) => {
                if field(3).as_u64() == Some(1) {
                    trace(|| format!("< failed #{} {}", field(2), field(4)));
                }
                Ok(())
            }
            Some(7) => Err(format!("the hub ended the connection: {}", field(1)).into()),
            _ => Ok(()),
        }
    }

    fn called(&self, method: &str, arguments: &[Value]) -> Outcome {
        let argument = |index: usize| arguments.get(index).unwrap_or(&Value::Nil);
        trace(|| format!("< {method}"));
        match method {
            "OnConnected" => {
                self.state().region = entry(argument(0), "RegionName").as_str().map(str::to_owned);
                self.changed.notify_all();
            }
            "OnPartnerConnected" if self.from_phone(argument(0)) => {
                self.greet()?;
                self.joined();
            }
            "OnPartnerDisconnected" if self.from_phone(argument(0)) => {
                let was_present = std::mem::take(&mut self.state().present);
                // Who calls the phone back sleeps until told.
                self.changed.notify_all();
                if was_present {
                    let _ = self.events.send(Event::Present(false));
                }
            }
            "OnReceiveMessage" | "OnReceiveSessionBasedMessage" if self.from_phone(argument(0)) => {
                self.joined();
                self.packet(argument(2))?;
            }
            _ => {}
        }
        Ok(())
    }

    fn packet(&self, packet: &Value) -> Outcome {
        let properties = entry(packet, "Properties");
        // The phone writes some of these as decimals.
        let number = |name: &str| entry(properties, name).as_f64().map_or(-1, |value| value as i64);
        let sequence = number("SequenceNumber");
        trace(|| format!("< packet {properties}"));
        if number("Type") == 1 {
            if let Some(waiting) = self.state().acks.remove(&sequence) {
                let _ = waiting.send(entry(properties, "Success").as_bool().unwrap_or(false));
            }
            return Ok(());
        }
        let session = entry(properties, "SessionId").as_str().unwrap_or_default().to_owned();
        let phone = self.client.identity.phone.as_str();
        self.invoke("SendMessageAsync", vec![context(&[], None, None), phone.into(), map(vec![
            ("Properties", map(vec![
                ("Version", 1.0.into()),
                ("Type", 1.into()),
                ("SessionId", session.as_str().into()),
                ("SequenceNumber", sequence.into()),
                ("Success", true.into()),
                ("ErrorNo", 0.into()),
            ])),
            ("Type", "ms-dcg".into()),
            ("Raw", Value::Nil),
        ])])?;

        let raw = entry(packet, "Raw").as_slice().unwrap_or_default().to_vec();
        let (index, count) = (number("FragmentId"), number("FragmentCount"));
        let platform = number("MessageType") == PLATFORM as i64;
        let whole = if count <= 1 {
            raw
        } else {
            let key = (session, number("MessageId"));
            let mut state = self.state();
            let parts = state.parts.entry(key.clone()).or_insert_with(|| vec![None; count as usize]);
            let Some(part) = usize::try_from(index - 1).ok().and_then(|index| parts.get_mut(index)) else {
                return Ok(());
            };
            *part = Some(raw);
            if parts.iter().any(Option::is_none) {
                return Ok(());
            }
            state.parts.remove(&key).into_iter().flatten().flatten().flatten().collect()
        };
        match Message::decode(platform, &whole) {
            Ok(message) => self.message(message),
            Err(e) => eprintln!("my-phone: a message from the phone was dropped: {e}"),
        }
        Ok(())
    }

    fn message(&self, message: Message) {
        trace(|| format!("< message {:?} {} bytes", message.headers, message.body.len()));
        if message.header("_route") == Some(RESPONSE) {
            let request = message.header("_originalRequestId").unwrap_or_default();
            if let Some(waiting) = self.state().replies.remove(request) {
                let _ = waiting.send(message);
            }
            return;
        }
        let _ = self.events.send(Event::Request(message));
    }

    /// Waits until `ready` answers, or for `patience`.
    fn wait_for<T>(&self, patience: Duration, ready: impl Fn(&State) -> Option<T>) -> Option<T> {
        let end = Instant::now() + patience;
        let mut state = self.state();
        loop {
            if let Some(value) = ready(&state) {
                return Some(value);
            }
            let left = end.checked_duration_since(Instant::now())?;
            state = self.changed.wait_timeout(state, left).unwrap_or_else(PoisonError::into_inner).0;
        }
    }

    /// Calls the phone back whenever it is away, for ever: at once after a new hub connection or a real stay,
    /// less and less often while it does not answer, since each call wakes it.
    pub fn keep(&self) -> ! {
        let mut pause = CALL_FIRST;
        let mut last = 0;
        loop {
            let away = |state: &State| (state.hub.is_some() && !state.present).then_some(state.connection);
            let Some(connection) = self.wait_for(CALL_LAST, away) else { continue };
            if connection == last {
                // Waits, unless the phone or a new connection comes first.
                let news = self.wait_for(pause, |state| {
                    (state.present || state.awake || state.connection != last).then_some(state.present)
                });
                let awake = std::mem::take(&mut self.state().awake);
                pause = if awake { CALL_FIRST } else { (pause * 2).min(CALL_LAST) };
                if news == Some(true) {
                    pause = self.stay(pause);
                    continue;
                }
            } else {
                pause = CALL_FIRST;
            }
            last = self.state().connection;
            match self.reach() {
                Ok(()) => pause = self.stay(pause),
                Err(e) => eprintln!("my-phone: reaching the phone: {e}"),
            }
        }
    }

    /// Meets the phone afresh: it has just come back by another way, and the hub does not always tell
    /// every link that it had left.
    pub fn renew(&self) {
        let was_present = {
            let mut state = self.state();
            state.awake = true;
            std::mem::take(&mut state.present)
        };
        self.changed.notify_all();
        if was_present {
            let _ = self.events.send(Event::Present(false));
        }
    }

    /// Calls the phone now if it is away: it was just heard by another way.
    pub fn hurry(&self) {
        let mut state = self.state();
        state.awake = !state.present;
        drop(state);
        self.changed.notify_all();
    }

    /// Waits for the phone to leave; returns the pause before calling it again.
    fn stay(&self, pause: Duration) -> Duration {
        let since = Instant::now();
        while self.wait_for(CALL_LAST, |state| (!state.present).then_some(())).is_none() {}
        // One that leaves as soon as it came is not called at the same pace for ever.
        if since.elapsed() >= STAY { CALL_FIRST } else { pause }
    }

    /// Brings the phone on the hub, waking it when it sleeps.
    pub fn reach(&self) -> Outcome {
        let hub = self.wait_for(Duration::from_secs(10), |state| state.hub.as_ref().map(|_| state.access.clone()));
        let mut access = hub.ok_or("the relay is not connected")?;
        if self.present() {
            return Ok(());
        }
        trace(|| format!("calling the {} phone", self.client.kind()));
        self.greet()?;
        let region = self.wait_for(Duration::from_secs(10), |state| state.region.clone());
        for urgent in [false, true] {
            if self.present() {
                return Ok(());
            }
            if self.client.wake(&access, region.as_deref(), WAKE, urgent).is_err() {
                // The access of a long connection runs out.
                access = self.client.sign_in()?;
                self.state().access.clone_from(&access);
                self.client.wake(&access, region.as_deref(), WAKE, urgent)?;
            }
            trace(|| format!("called, urgent {urgent}"));
            if self.wait_for(WAKE, |state| state.present.then_some(())).is_some() {
                return Ok(());
            }
        }
        Err("the phone does not answer".into())
    }

    fn send(&self, message: &Message) -> Outcome {
        let bytes = message.encode();
        let why = message.why.map_or_else(Vec::new, |why| {
            vec![
                ("ypTriggerId", why.trigger),
                ("ypScenarioId", why.scenario),
                ("isuserinitiated", if why.by_user { "True" } else { "False" }),
                ("isForeground", "True"),
            ]
        });
        let _turn = self.turn.lock().unwrap_or_else(PoisonError::into_inner);
        trace(|| format!("> message {:?} {} bytes", message.headers, message.body.len()));
        let id = {
            let mut state = self.state();
            state.message += 1;
            state.message
        };
        let count = bytes.len().div_ceil(FRAGMENT);
        let phone = self.client.identity.phone.as_str();
        for (index, part) in bytes.chunks(FRAGMENT).enumerate() {
            let (sender, ack) = mpsc::channel();
            let sequence = {
                let mut state = self.state();
                state.sequence += 1;
                let sequence = state.sequence;
                state.acks.insert(sequence, sender);
                sequence
            };
            self.invoke("SendMessageAsync", vec![context(&why, message.trail.as_deref(), message.vector.as_deref()), phone.into(), map(vec![
                ("Properties", map(vec![
                    ("Version", 1.0.into()),
                    ("Type", 2.into()),
                    ("SessionId", self.session.as_str().into()),
                    ("SequenceNumber", sequence.into()),
                    ("MessageId", id.into()),
                    ("MessageType", u64::from(message.platform).into()),
                    ("FragmentId", (index as u64 + 1).into()),
                    ("FragmentCount", (count as u64).into()),
                ])),
                ("Type", "ms-dcg".into()),
                ("Raw", Value::Binary(part.to_vec())),
            ])])?;
            let answer = ack.recv_timeout(ACK);
            self.state().acks.remove(&sequence);
            match answer {
                Ok(true) => {}
                Ok(false) => return Err("the phone refused a message".into()),
                Err(RecvTimeoutError::Timeout) => return Err("the phone does not answer".into()),
                Err(RecvTimeoutError::Disconnected) => return Err("the relay is not connected".into()),
            }
        }
        Ok(())
    }

    /// The phone's id on the relay.
    pub fn phone(&self) -> &str {
        &self.client.identity.phone
    }

    /// Sends a request and waits for its reply.
    pub fn request(&self, message: Message, patience: Duration) -> Outcome<Message> {
        self.offer(message, patience)?.ok_or_else(|| "the phone did not reply in time".into())
    }

    /// Sends a request the phone may leave without a reply: `None` when it took it and said nothing.
    pub fn offer(&self, mut message: Message, patience: Duration) -> Outcome<Option<Message>> {
        self.reach()?;
        let id = guid();
        message.headers.insert(0, ("_requestId".into(), id.clone()));
        message.headers.push(("_rejectionVersion".into(), "1".into()));
        let (sender, reply) = mpsc::channel();
        self.state().replies.insert(id.clone(), sender);
        let result = self.send(&message).and_then(|()| {
            let Ok(reply) = reply.recv_timeout(patience) else { return Ok(None) };
            match reply.header("_rejectedReason") {
                None | Some("None") => Ok(Some(reply)),
                Some(reason) => Err(format!("the phone refused the request: {reason}").into()),
            }
        });
        self.state().replies.remove(&id);
        result
    }

    /// Answers a request the phone made; one without an id wants no answer.
    pub fn respond(&self, request: &Message, headers: &[(&str, &str)], body: Vec<u8>) -> Outcome {
        let Some(id) = request.header("_requestId") else { return Ok(()) };
        let mut all = vec![("_originalRequestId", id), ("_route", RESPONSE)];
        all.extend_from_slice(headers);
        all.push(("_rejectionVersion", "1"));
        self.send(&Message::new(request.platform, &all, body))
    }

    /// Tells the phone nobody here handles its request.
    pub fn refuse(&self, request: &Message) -> Outcome {
        let kind = if request.platform { &[("_rejectedReason", "NotSubscribedToRoute"), ("ms-content-type", "text/json")][..] }
            else { &[("_rejectedReason", "NotSubscribedToRoute")][..] };
        self.respond(request, kind, b"{}".to_vec())
    }

    /// The first exchange of each meeting: what both sides support.
    pub fn validate(&self) -> Outcome {
        let headers = [("_route", VALIDATION), ("ms-content-type", "application/x-binary")];
        let supported = crate::proto::Message::default().numbers(1, SUPPORTED);
        self.request(Message::new(true, &headers, supported.encode()), Duration::from_secs(60)).map(|_| ())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_message_survives_its_envelope() {
        let message = Message::new(false, &[("_route", "/é"), ("a", "")], vec![1, 2, 3]);
        assert_eq!(Message::decode(false, &message.encode()).unwrap(), message);
    }

    #[test]
    fn an_envelope_has_its_known_bytes() {
        let bytes = Message::new(true, &[("a", "b")], vec![9]).encode();
        assert_eq!(bytes, [1, 14, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, b'a', 1, 0, 0, 0, b'b', 1, 0, 0, 0, 0, 0, 0, 0, 9]);
    }

    #[test]
    fn a_cut_envelope_is_an_error() {
        let bytes = Message::new(true, &[("a", "b")], vec![9]).encode();
        assert!((0..bytes.len()).all(|length| Message::decode(true, &bytes[..length]).is_err()));
    }
}
