//! The direct line between this computer and the phone, for what is too heavy for the relay: files, the
//! phone's screen, its camera. Both agree on it through the relay, then talk over the local network.
//!
//! A scenario (one transfer, one screen) gets a group of channels: always one for messages, and what the
//! scenario needs besides.

pub mod flow;
mod line;
mod seal;

use std::collections::{HashMap, HashSet, VecDeque};
use std::io::Read;
use std::net::{IpAddr, SocketAddr};
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender};
use std::sync::{Arc, Condvar, Mutex, MutexGuard};
use std::time::{Duration, Instant};

use serde_json::{Value as Json, json};

pub use crate::link::trace;
use crate::Outcome;
use crate::link::{Link, Message};
use crate::proto;
use crate::relay::{guid, hex};
use flow::Reader;
use line::{Event, Line};

const CONTEXT: &str = "/Context/Message";
/// The ways a line may be opened, as flags. Only the first, on the same network, is used, but the phone
/// prepares none when others are missing.
const EVERY_WAY: u64 = 15;
const PATIENCE: Duration = Duration::from_secs(20);
/// The first channel's scenario, which asks for all others.
const HOST: &str = "DeviceConnection";
/// Bytes of a stream per piece.
const PIECE: usize = 100_000;
/// Pieces the phone may still have to write before this side waits.
const BEHIND: u64 = 10;

/// What a channel carries, as the phone announces its own end.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Kind {
    Messages,
    Streams,
    /// The phone's picture.
    Picture,
    /// This computer's keys and pointer.
    Input,
    Sound,
}

impl Kind {
    fn from_wire(number: &str) -> Option<Self> {
        match number.trim() {
            "1" => Some(Self::Picture),
            "2" => Some(Self::Input),
            "7" => Some(Self::Sound),
            "4" => Some(Self::Messages),
            "5" => Some(Self::Streams),
            _ => None,
        }
    }

    /// The versions this side speaks, said first on the channel.
    fn greeting(self) -> Option<Vec<u8>> {
        match self {
            Self::Messages => Some(frame(1, &[&1u32.to_le_bytes()])),
            Self::Streams => Some(frame(1, &[&2u32.to_le_bytes(), &3u32.to_le_bytes()])),
            // The phone speaks first; what follows is for the one who uses the channel.
            Self::Picture | Self::Input | Self::Sound => None,
        }
    }
}

pub fn frame(kind: u32, parts: &[&[u8]]) -> Vec<u8> {
    let length = parts.iter().map(|part| part.len()).sum::<usize>() as u32;
    let mut out = kind.to_le_bytes().to_vec();
    out.extend_from_slice(&length.to_le_bytes());
    parts.iter().for_each(|part| out.extend_from_slice(part));
    out
}

fn text(reader: &mut Reader) -> Outcome<String> {
    let length = reader.size()?;
    Ok(String::from_utf8_lossy(reader.take(length)?).into_owned())
}

/// How a stream ends.
pub mod end {
    pub const COMPLETE: u32 = 1;
    pub const FAILED: u32 = 2;
    pub const CLOSED: u32 = 4;
    pub const UNWANTED: u32 = 5;
}

/// What a group receives.
#[derive(Debug, PartialEq)]
pub enum Item {
    /// The phone's word on the group: how it went, and why.
    Answer(u64, u64),
    Ready(Kind),
    /// Content of a channel this module does not read, with its step.
    Raw(u8, Vec<u8>),
    /// A message and where it is for.
    Message(String, Vec<u8>),
    StreamStart(String),
    StreamPiece(String, Vec<u8>),
    StreamEnd(String, u32),
    /// A channel of the group is gone, or the whole line.
    Closed,
}

/// What the phone says a channel is for.
pub type Properties = HashMap<String, String>;

struct Channel {
    kind: Kind,
    properties: Properties,
    group: String,
    opened: bool,
    greeted: bool,
    next_message: u32,
    /// Messages not whole yet: their bytes and how many came.
    partial: HashMap<u32, (Vec<u8>, usize)>,
}

#[derive(Default)]
struct State {
    channels: HashMap<u32, Channel>,
    /// The groups, by the id this side gave them; the first channel's is empty.
    groups: HashMap<String, Sender<(u32, Item)>>,
    /// Streams this side takes, and the pieces being put together.
    wanted: HashSet<String>,
    pieces: HashMap<String, Vec<u8>>,
    /// How far behind the phone's disk is, and streams it ended, by name.
    behind: HashMap<String, u64>,
    ended: HashMap<String, u32>,
    /// The line of the phone's screen: whoever opened it gets all its channels.
    whole: bool,
    over: bool,
}

/// Everything a group receives, with the channel it came on.
pub type Items = Receiver<(u32, Item)>;

pub struct Direct {
    line: Line,
    state: Mutex<State>,
    changed: Condvar,
}

/// Exchanges messages about the line through the relay.
struct Meeting<'a> {
    link: &'a Link,
    phone: &'a str,
    own: &'a str,
    inbox: Receiver<proto::Message>,
    /// The same on every message of one agreement: the phone leaves out, without a word, those of another.
    trail: proto::Message,
}

/// The trace every request must carry.
fn trail() -> proto::Message {
    proto::Message::default().text(1, &hex(16)).text(3, &hex(8))
}

impl Meeting<'_> {
    fn send(&self, first: bool, id: u32, content: &proto::Message) -> Outcome {
        let route = if first { CONTEXT.to_owned() } else { format!("{CONTEXT}/{}", self.own) };
        let body = proto::Message::default().message(id, content).encode();
        let headers = [("_route", route.as_str()), ("ms-content-type", "application/x-binary")];
        let mut message = Message::new(true, &headers, body);
        // The trail inside is the one of the envelope.
        if let Some(trail) = content.get_message(if first { 4 } else { 2 })? {
            (message.trail, message.vector) = (trail.get_text(1), trail.get_text(3));
        }
        let reply = self.link.request(message, PATIENCE)?;
        let reply: Json = serde_json::from_slice(&reply.body).unwrap_or_default();
        match reply["processStatus"].as_str() {
            Some(status) if !status.eq_ignore_ascii_case("success") => Err(format!("the phone answered {status}").into()),
            _ => Ok(()),
        }
    }

    /// The next message of one kind that `read` accepts.
    fn wait<T>(&self, id: u32, mut read: impl FnMut(&proto::Message) -> Outcome<Option<T>>) -> Outcome<T> {
        let until = Instant::now() + PATIENCE;
        loop {
            let message = self
                .inbox
                .recv_timeout(until.saturating_duration_since(Instant::now()))
                .map_err(|_| "the phone did not agree on a direct line in time")?;
            if let Some(content) = message.get_message(id)?
                && let Some(found) = read(&content)?
            {
                return Ok(found);
            }
        }
    }

    fn agree(&self) -> Outcome<(SocketAddr, [u8; 16], [u8; 14])> {
        self.send(true, 1, &proto::Message::default().text(2, self.phone).message(4, &self.trail).number(5, EVERY_WAY))?;
        let status = self.wait(2, |answer| Ok(Some(answer.get_number(3))))?;
        if status != 1 {
            return Err(format!("the phone does not open a direct line (status {status})").into());
        }
        let id = guid();
        let offer = json!({ "connectioninformation": {}, "connectionid": id, "connectiontype": 0, "multipleconnections": true });
        self.send(false, 8, &proto::Message::default().text(1, &offer.to_string()).message(2, &self.trail))?;
        let answer = self.wait(8, |answer| {
            let answer: Json = serde_json::from_str(&answer.get_text(1).unwrap_or_default())?;
            Ok((answer["connectionid"] == id.as_str()).then(|| answer["connectioninformation"].clone()))
        })?;
        address(&answer)
    }
}

/// Where the phone listens and with what keys.
fn address(answer: &Json) -> Outcome<(SocketAddr, [u8; 16], [u8; 14])> {
    let number = |value: &Json| value.as_u64().or_else(|| value.as_str()?.trim().parse().ok());
    let bytes = |value: &Json| -> Outcome<Vec<u8>> {
        let text = value.as_str().ok_or("the phone gave no key")?;
        let digits: Vec<u32> = text.chars().filter_map(|digit| digit.to_digit(16)).collect();
        Ok(digits.chunks(2).map(|pair| pair.iter().fold(0, |byte, digit| byte << 4 | *digit as u8)).collect())
    };
    let port = u16::try_from(number(&answer["port"]).ok_or("the phone gave no port")?)?;
    let count = number(&answer["ip"]["count"]).unwrap_or(0);
    let places: Vec<(&str, IpAddr)> = (0..count)
        .filter_map(|index| {
            let place = &answer["ip"][index.to_string()];
            Some((place["iname"].as_str().unwrap_or_default(), place["addr"].as_str()?.trim().parse().ok()?))
        })
        .collect();
    trace(|| format!("the phone listens on {:?}", places.iter().map(|(name, ip)| (*name, ip.is_ipv4())).collect::<Vec<_>>()));
    let place = places
        .iter()
        .find(|(name, _)| *name == "wlan0")
        .or_else(|| places.iter().find(|(name, _)| name.starts_with("wl")))
        .or_else(|| places.first())
        .ok_or("the phone is on no network this computer can reach")?;
    let key = bytes(&answer["security"]["key"])?.try_into().map_err(|_| "the phone's key has a wrong size")?;
    let salt = bytes(&answer["security"]["salt"])?.try_into().map_err(|_| "the phone's key has a wrong size")?;
    Ok((SocketAddr::new(place.1, port), key, salt))
}

impl Direct {
    fn start((place, key, salt): (SocketAddr, [u8; 16], [u8; 14]), whole: bool) -> Outcome<(Arc<Self>, Items)> {
        let (line, events) = Line::connect(place, &key, &salt)?;
        trace(|| "direct line open".into());
        let (host, items) = mpsc::channel();
        let state = State { groups: HashMap::from([(String::new(), host)]), whole, ..State::default() };
        let direct = Arc::new(Self { line, state: Mutex::new(state), changed: Condvar::new() });
        let reader = Arc::downgrade(&direct);
        std::thread::spawn(move || {
            for event in events {
                let Some(direct) = reader.upgrade() else { return };
                if let Err(e) = direct.event(event) {
                    trace(|| format!("direct line: {e}"));
                }
            }
        });
        Ok((direct, items))
    }

    /// Opens the line the phone described in `answer`, for one user who gets everything.
    pub fn open_whole(answer: &Json) -> Outcome<(Arc<Self>, Items)> {
        Self::start(address(answer)?, true)
    }

    /// Opens the line. `inbox` gets what the phone says about it through the relay.
    pub fn open(link: &Link, phone: &str, own: &str, inbox: Receiver<proto::Message>) -> Outcome<Arc<Self>> {
        link.reach()?;
        let meeting = Meeting { link, phone, own, inbox, trail: trail() };
        let line = Self::start(meeting.agree()?, false).inspect_err(|_| {
            let sorry = proto::Message::default().text(1, "ConnectionOpenError").message(2, &meeting.trail);
            let _ = meeting.send(false, 9, &sorry);
        });
        let (direct, ready) = line?;
        loop {
            match ready.recv_timeout(PATIENCE) {
                Ok((_, Item::Ready(Kind::Messages))) => return Ok(direct),
                Ok((_, Item::Closed)) | Err(_) => return Err("the phone did not finish opening the direct line".into()),
                Ok(_) => {}
            }
        }
    }

    fn state(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(std::sync::PoisonError::into_inner)
    }

    pub fn is_over(&self) -> bool {
        self.line.is_over()
    }

    fn deliver(state: &State, group: &str, id: u32, item: Item) {
        if let Some(group) = state.groups.get(group) {
            let _ = group.send((id, item));
        }
    }

    fn event(&self, event: Event) -> Outcome {
        let mut state = self.state();
        match event {
            Event::Created(id, name) => {
                trace(|| format!("channel {id}: {name}"));
                let mut parts = name.splitn(4, ',');
                let kind = parts.nth(2).and_then(Kind::from_wire);
                let properties = parts.next().unwrap_or_default().split('&').filter_map(|pair| pair.split_once('='));
                let properties: Properties = properties.map(|(name, value)| (name.to_owned(), value.to_owned())).collect();
                let host = state.whole || properties.get("ScenarioId").is_some_and(|scenario| scenario == HOST);
                let group = if host { String::new() } else { properties.get("ConsumerId").cloned().unwrap_or("-".into()) };
                let Some(kind) = kind.filter(|_| state.groups.contains_key(&group)) else {
                    trace(|| format!("channel {id} is not for anything here"));
                    return Ok(());
                };
                let channel = Channel { kind, properties, group, opened: false, greeted: false, next_message: 0, partial: HashMap::new() };
                state.channels.insert(id, channel);
                self.line.open(id);
            }
            Event::Opened(id) => {
                let Some(channel) = state.channels.get_mut(&id) else { return Ok(()) };
                channel.opened = true;
                let greeting = channel.kind.greeting();
                let (kind, group, ready) = (channel.kind, channel.group.clone(), channel.greeted || greeting.is_none());
                if ready {
                    Self::deliver(&state, &group, id, Item::Ready(kind));
                }
                drop(state);
                if let Some(greeting) = greeting {
                    self.line.send(id, greeting)?;
                }
            }
            Event::Content(id, step, content) => {
                let Some(channel) = state.channels.get(&id) else { return Ok(()) };
                let kind = channel.kind;
                if kind.greeting().is_none() {
                    Self::deliver(&state, &channel.group, id, Item::Raw(step, content));
                    return Ok(());
                }
                let mut reader = Reader(&content);
                let step = reader.u32()?;
                let length = reader.size()?;
                let body = reader.take(length)?;
                match (kind, step) {
                    (_, 1) => {
                        let channel = state.channels.get_mut(&id).ok_or("the channel is gone")?;
                        let first = !std::mem::replace(&mut channel.greeted, true);
                        let (group, opened) = (channel.group.clone(), channel.opened);
                        if first && opened {
                            Self::deliver(&state, &group, id, Item::Ready(kind));
                        }
                    }
                    (Kind::Messages, 2) => self.message(state, id, body)?,
                    (Kind::Streams, step) => self.stream(state, id, step, body)?,
                    _ => {}
                }
            }
            Event::Closed(id) => {
                if let Some(channel) = state.channels.remove(&id) {
                    Self::deliver(&state, &channel.group, id, Item::Closed);
                }
                self.changed.notify_all();
            }
            Event::Ended(reason) => {
                trace(|| format!("direct line over: {reason}"));
                state.over = true;
                for group in state.groups.values() {
                    let _ = group.send((0, Item::Closed));
                }
                self.changed.notify_all();
            }
        }
        Ok(())
    }

    fn message(&self, mut state: MutexGuard<State>, id: u32, body: &[u8]) -> Outcome {
        let mut reader = Reader(body);
        let flags = reader.u32()?;
        let number = reader.u32()?;
        reader.u32()?;
        let target = reader.size()?;
        let total = target.checked_add(reader.size()?).filter(|total| *total < 1 << 26).ok_or("a message is too long")?;
        let offset = reader.size()?;
        let length = reader.size()?;
        let part = reader.take(length)?;
        let channel = state.channels.get_mut(&id).ok_or("the channel is gone")?;
        let (bytes, filled) = channel.partial.entry(number).or_insert_with(|| (vec![0; total], 0));
        bytes.get_mut(offset..offset + length).ok_or("a message part is out of place")?.copy_from_slice(part);
        *filled += length;
        if *filled < total {
            return Ok(());
        }
        let (mut bytes, _) = channel.partial.remove(&number).unwrap_or_default();
        let group = channel.group.clone();
        if flags & 2 != 0 {
            // The phone's word that it took one of ours.
            return Ok(());
        }
        let content = bytes.split_off(target);
        let target = String::from_utf8_lossy(&bytes).into_owned();
        trace(|| format!("< {target}, {} bytes", content.len()));
        if group.is_empty() && target.ends_with("/ProtoPeerPlatformChannelCreationResult") {
            let result = proto::Message::decode(&content)?;
            let group = result.get_text(6).unwrap_or_default();
            Self::deliver(&state, &group, id, Item::Answer(result.get_number(3), result.get_number(5)));
        } else {
            Self::deliver(&state, &group, id, Item::Message(target, content));
        }
        drop(state);
        Ok(())
    }

    fn stream(&self, mut state: MutexGuard<State>, id: u32, step: u32, body: &[u8]) -> Outcome {
        let group = state.channels.get(&id).ok_or("the channel is gone")?.group.clone();
        let mut reader = Reader(body);
        match step {
            2 => {
                reader.take(8 + 8 + 8)?;
                let name = text(&mut reader)?;
                let whole = reader.size()?;
                let offset = reader.size()?;
                let length = reader.size()?;
                let part = reader.take(length)?;
                let piece = state.pieces.get_mut(&name).ok_or("a piece of no stream")?;
                // Everything on a channel comes in order.
                if piece.len() != offset {
                    return Err("a piece is out of place".into());
                }
                piece.extend_from_slice(part);
                if piece.len() >= whole {
                    let piece = std::mem::take(piece);
                    Self::deliver(&state, &group, id, Item::StreamPiece(name, piece));
                }
            }
            3 => {
                let how = reader.u32()?;
                let name = text(&mut reader)?;
                state.ended.insert(name.clone(), how);
                state.pieces.remove(&name);
                Self::deliver(&state, &group, id, Item::StreamEnd(name, how));
                self.changed.notify_all();
            }
            4 => {
                reader.take(8)?;
                let name = text(&mut reader)?;
                if state.wanted.remove(&name) {
                    state.pieces.insert(name.clone(), Vec::new());
                    Self::deliver(&state, &group, id, Item::StreamStart(name));
                } else {
                    drop(state);
                    self.end_stream(id, &name, end::UNWANTED)?;
                }
            }
            5 => {
                let behind = reader.number(4)?;
                let name = text(&mut reader)?;
                state.behind.insert(name, behind);
                self.changed.notify_all();
            }
            _ => {}
        }
        Ok(())
    }

    pub fn hang_up(&self) {
        self.line.hang_up();
    }

    fn end_stream(&self, channel: u32, name: &str, how: u32) -> Outcome {
        self.line.send(channel, frame(3, &[&how.to_le_bytes(), &(name.len() as u32).to_le_bytes(), name.as_bytes()]))
    }

    pub fn properties(&self, channel: u32) -> Properties {
        self.state().channels.get(&channel).map(|channel| channel.properties.clone()).unwrap_or_default()
    }

    pub fn kind(&self, channel: u32) -> Option<Kind> {
        self.state().channels.get(&channel).map(|channel| channel.kind)
    }

    /// The streams of a channel of the phone's screen.
    pub fn streams(self: &Arc<Self>, channel: u32) -> Streams {
        Streams { direct: self.clone(), channel }
    }

    pub fn close(&self, channel: u32) {
        self.line.close(channel);
    }

    /// Sends on a channel this module does not read.
    pub fn send_raw(&self, channel: u32, step: u8, content: Vec<u8>) -> Outcome {
        self.line.send_step(channel, step, content)
    }

    pub fn send_message(&self, id: u32, target: &str, body: &[u8]) -> Outcome {
        let number = {
            let mut state = self.state();
            let channel = state.channels.get_mut(&id).ok_or("the phone closed the channel")?;
            channel.next_message += 1;
            channel.next_message - 1
        };
        let whole = [target.as_bytes(), body].concat();
        let room = self.line.room() - 36;
        let parts: Vec<&[u8]> = whole.chunks(room).collect();
        for (index, part) in parts.iter().enumerate() {
            let head: Vec<u8> =
                [0, number, parts.len() as u32, target.len() as u32, body.len() as u32, (index * room) as u32, part.len() as u32]
                    .iter()
                    .flat_map(|value| value.to_le_bytes())
                    .collect();
            self.line.send(id, frame(2, &[&head, part]))?;
        }
        Ok(())
    }

    /// Asks the phone for a group of channels.
    pub fn group(self: &Arc<Self>, kind: u64, suffix: &str, scenario: &str, channels: &[Kind], properties: &[(&str, &str)]) -> Outcome<Group> {
        let id = guid();
        let (sender, items) = mpsc::channel();
        let host = {
            let mut state = self.state();
            state.groups.insert(id.clone(), sender);
            state.channels.iter().find(|(_, channel)| channel.group.is_empty()).map(|(id, _)| *id)
        };
        let mut group =
            Group { direct: self.clone(), id, target: format!("/{scenario}/{suffix}"), items, early: VecDeque::new() };
        let mut request = proto::Message::default().number(1, kind).text(2, scenario).text(3, &group.id).message(4, &trail());
        for (name, value) in properties {
            request = request.message(5, &proto::Message::default().text(1, name).text(2, value));
        }
        self.send_message(host.ok_or("the direct line is closed")?, "/Channel/ProtoCreatePlatformChannelRequest", &request.encode())?;
        let until = Instant::now() + PATIENCE;
        let (mut answered, mut missing) = (false, channels.to_vec());
        while !answered || !missing.is_empty() {
            match group.items.recv_timeout(until.saturating_duration_since(Instant::now())) {
                Ok((_, Item::Answer(1, _))) => answered = true,
                Ok((_, Item::Answer(_, why))) => {
                    return Err(match why {
                        2 => "the phone lacks the permission".into(),
                        4 => "the phone refuses to use its mobile data".into(),
                        5 => "the phone is busy with another transfer".into(),
                        _ => format!("the phone refused (reason {why})").into(),
                    });
                }
                Ok((_, Item::Ready(kind))) => missing.retain(|channel| *channel != kind),
                Ok((_, Item::Closed)) => return Err("the phone closed the direct line".into()),
                Ok((_, item)) => group.early.push_back(item),
                Err(_) => return Err("the phone did not open its channels in time".into()),
            }
        }
        Ok(group)
    }
}

/// The channels of one scenario; closed when dropped.
pub struct Group {
    direct: Arc<Direct>,
    id: String,
    /// What the messages' targets start with.
    target: String,
    items: Items,
    early: VecDeque<Item>,
}

impl Group {
    fn channel(&self, kind: Kind) -> Outcome<u32> {
        let state = self.direct.state();
        let found = state.channels.iter().find(|(_, channel)| channel.kind == kind && channel.group == self.id);
        Ok(found.map(|(id, _)| *id).ok_or("the phone closed the channel")?)
    }

    /// The next thing the phone sends; `None` once `patience` is over.
    pub fn next(&mut self, patience: Duration) -> Option<Item> {
        if let Some(item) = self.early.pop_front() {
            return Some(item);
        }
        match self.items.recv_timeout(patience) {
            Ok((_, item)) => Some(item),
            Err(RecvTimeoutError::Timeout) => None,
            Err(RecvTimeoutError::Disconnected) => Some(Item::Closed),
        }
    }

    pub fn sender(&self) -> Outcome<Streams> {
        Ok(Streams { direct: self.direct.clone(), channel: self.channel(Kind::Streams)? })
    }

    pub fn target(&self) -> &str {
        &self.target
    }

    pub fn send(&self, target: &str, body: &[u8]) -> Outcome {
        self.direct.send_message(self.channel(Kind::Messages)?, target, body)
    }
}

impl Drop for Group {
    fn drop(&mut self) {
        let mut state = self.direct.state();
        state.groups.remove(&self.id);
        let ids: Vec<u32> = state.channels.iter().filter(|(_, channel)| channel.group == self.id).map(|(id, _)| *id).collect();
        for id in ids {
            state.channels.remove(&id);
            self.direct.line.close(id);
        }
    }
}

/// The streams of a group.
#[derive(Clone)]
pub struct Streams {
    direct: Arc<Direct>,
    channel: u32,
}

impl Streams {
    /// Lets the phone send a stream of this name.
    pub fn want(&self, name: &str) {
        self.direct.state().wanted.insert(name.to_owned());
    }

    /// Tells the phone a piece is on the disk.
    pub fn written(&self, name: &str) -> Outcome {
        let body = frame(5, &[&0u32.to_le_bytes(), &(name.len() as u32).to_le_bytes(), name.as_bytes()]);
        self.direct.line.send(self.channel, body)
    }

    pub fn end(&self, name: &str, how: u32) -> Outcome {
        self.direct.end_stream(self.channel, name, how)
    }

    /// Waits until the phone keeps up; an error once it ended the stream.
    fn keep_step(&self, name: &str) -> Outcome {
        let mut state = self.direct.state();
        loop {
            if state.over || !state.channels.contains_key(&self.channel) {
                return Err("the direct line broke".into());
            }
            if let Some(how) = state.ended.get(name) {
                return Err(if *how == 3 { "cancelled on the phone".into() } else { format!("the phone stopped the file (status {how})").into() });
            }
            if state.behind.get(name).is_none_or(|behind| *behind < BEHIND) {
                return Ok(());
            }
            state = self.direct.changed.wait(state).unwrap_or_else(std::sync::PoisonError::into_inner);
        }
    }

    /// Waits for the phone's word that a stream sent whole is on its disk.
    pub fn arrived(&self, name: &str, patience: Duration) -> Outcome {
        const WRITTEN: u32 = 4;
        let until = Instant::now() + patience;
        let mut state = self.direct.state();
        loop {
            match state.ended.remove(name) {
                Some(WRITTEN) => return Ok(()),
                Some(how) => return Err(format!("the phone could not keep the file (status {how})").into()),
                None => {}
            }
            let left = until.saturating_duration_since(Instant::now());
            if state.over || !state.channels.contains_key(&self.channel) {
                return Err("the direct line broke".into());
            }
            if left.is_zero() {
                return Err("the phone did not confirm the file".into());
            }
            state = self.direct.changed.wait_timeout(state, left).unwrap_or_else(std::sync::PoisonError::into_inner).0;
        }
    }

    /// Sends a whole stream; `progress` gets the bytes sent so far.
    pub fn send(&self, name: &str, size: u64, source: &mut impl Read, mut progress: impl FnMut(u64)) -> Outcome {
        let line = &self.direct.line;
        let short = (name.len() as u32).to_le_bytes();
        line.send(self.channel, frame(4, &[&size.to_le_bytes(), &short, name.as_bytes()]))?;
        let room = line.room() - 56 - name.len();
        let mut sent = 0;
        for index in 0u64.. {
            let mut piece = Vec::with_capacity(PIECE);
            source.by_ref().take(PIECE as u64).read_to_end(&mut piece)?;
            if piece.is_empty() {
                break;
            }
            self.keep_step(name)?;
            let count = piece.len().div_ceil(room) as u32;
            for (part, bytes) in piece.chunks(room).enumerate() {
                line.send(self.channel, frame(2, &[
                    &0u32.to_le_bytes(),
                    &count.to_le_bytes(),
                    &index.to_le_bytes(),
                    &size.to_le_bytes(),
                    &short,
                    name.as_bytes(),
                    &(piece.len() as u32).to_le_bytes(),
                    &((part * room) as u32).to_le_bytes(),
                    &(bytes.len() as u32).to_le_bytes(),
                    bytes,
                ]))?;
            }
            sent += piece.len() as u64;
            progress(sent);
        }
        self.keep_step(name)?;
        self.end(name, end::COMPLETE)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_phones_wifi_address_is_chosen() {
        let answer = json!({
            "security": { "key": "000102030405060708090a0b0c0d0e0f", "salt": "00112233445566778899aabbccdd" },
            "ip": { "count": "3", "0": { "iname": "rmnet0", "addr": "10.0.0.1" }, "1": { "iname": "wlan2", "addr": "192.0.2.1" },
                "2": { "iname": "wlan0", "addr": "192.0.2.2" } },
            "port": "4242",
        });
        let (place, key, salt) = address(&answer).unwrap();
        assert_eq!(place, "192.0.2.2:4242".parse().unwrap());
        assert_eq!((key[15], salt[13]), (15, 0xdd));
    }
}
