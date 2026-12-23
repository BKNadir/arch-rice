//! The phone's screen and its apps, each in a window of this computer.

mod decode;
pub mod drop;
mod input;
mod picture;
mod sound;
mod window;

use std::collections::HashMap;
use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender, channel};
use std::sync::{Arc, Mutex, PoisonError};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use serde_json::{Value as Json, json};

use crate::Outcome;
use crate::direct::{Direct, Item, Items, Kind, trace};
use crate::features::Features;
use crate::hub::Hub;
use crate::relay::{guid, hex};
use crate::values::Set;
use drop::{Drop as Dropped, Files};
use sound::Sound;
use window::{Handle, News};

const CONTRACT: u32 = 6;
/// The name the phone's whole screen has among its apps.
const WHOLE_SCREEN: &str = "yourphone.phonescreen";
/// How a launch goes: without Android's own checks, and as the whole screen.
const UNCHECKED: u32 = 1;
const AS_SCREEN: u32 = 2;
/// Every app in its own window.
const MANY_WINDOWS: u32 = 2;

/// How long the phone may take for each step, and its owner to accept.
const PATIENCE: Duration = Duration::from_secs(30);
const OWNER_PATIENCE: Duration = Duration::from_secs(120);
const BEAT: Duration = Duration::from_millis(100);

/// 100 ns steps since 1601: the phone puts these requests in their order.
fn stamp() -> i64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |now| now.as_nanos() / 100) as i64 + 116_444_736_000_000_000
}

/// What the interface wants.
enum Order {
    Open(String),
    /// The phone's settings for this computer's keyboard.
    Keyboard,
    /// A window is gone, by its user or an error.
    Gone(String, Option<String>),
    CloseAll,
    /// Files to drop on the phone's screen; one of them left, or could not.
    Drop(Files),
    Sent(Option<String>),
}

/// The way to the open screen, when there is one.
#[derive(Default)]
pub struct Screen(Mutex<Option<Sender<Order>>>);

impl Screen {
    /// Passes an order on; false when nothing is open to take it.
    fn tell(&self, order: Order) -> bool {
        let mut orders = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        let told = orders.as_ref().is_some_and(|orders| orders.send(order).is_ok());
        if !told {
            *orders = None;
        }
        told
    }
}

#[derive(Clone, Copy, PartialEq, Debug)]
enum Step {
    /// The line's own channels are opening.
    Opening,
    /// The phone's owner has to accept.
    Accepting,
    /// The part that shows apps is opening.
    Starting,
    Open,
}

struct Seat {
    package: String,
    handle: Option<Handle>,
    channels: Vec<u32>,
    /// What the phone said before the window was there.
    early: Vec<News>,
}

struct Show {
    hub: Arc<Hub>,
    line: Arc<Direct>,
    orders: Receiver<Order>,
    sender: Sender<Order>,
    names: HashMap<String, String>,
    step: Step,
    since: Instant,
    launcher: u32,
    permission: Option<u32>,
    orchestra: Option<u32>,
    audio: Option<u32>,
    sound_asked: bool,
    configuration: String,
    /// The workflows started, to stop them at the end.
    started: Vec<(String, String)>,
    wanted: Vec<String>,
    seats: HashMap<String, Seat>,
    sounds: HashMap<u32, Sound>,
    dropped: Option<Dropped>,
}

impl Show {
    fn say(&self, channel: Option<u32>, target: &str, body: &Json) -> Outcome {
        let channel = channel.ok_or("the phone closed the channel")?;
        let body = if body.is_null() { String::new() } else { body.to_string() };
        self.line.send_message(channel, target, body.as_bytes())
    }

    fn begin(&mut self, workflow: &str) -> Outcome {
        let id = guid();
        self.say(Some(self.launcher), "/workflow", &json!({ "workflow": workflow, "workflowId": id }))?;
        self.started.push((workflow.to_owned(), id));
        Ok(())
    }

    fn step(&mut self, step: Step) {
        trace(|| format!("transfer: screen {step:?} after {:?}", self.since.elapsed()));
        self.step = step;
        self.since = Instant::now();
        self.publish();
    }

    fn publish(&self) {
        let state = match self.step {
            Step::Accepting => "accept",
            Step::Open => "open",
            Step::Opening | Step::Starting => "connecting",
        };
        let mut windows: Vec<&str> = self.seats.values().map(|seat| seat.package.as_str()).collect();
        windows.sort_unstable();
        self.hub.set("screen", json!({ "state": state, "windows": windows }));
    }

    /// The part that shows apps is open: the phone learns what this desktop looks like.
    fn configure(&mut self) -> Outcome {
        self.configuration = guid();
        let (width, height, density) = (1920, 1080, 96);
        self.say(
            self.orchestra,
            "/mirror/phone/config",
            &json!({
                "maxMainDisplayFps": 60, "appsFeatureType": MANY_WINDOWS,
                "width": width, "height": height, "dpi": density,
                "hostDisplayWidth": width, "hostDisplayHeight": height, "hostDisplayPpi": 0,
                "transactionId": self.configuration, "freeFormEnabled": false,
            }),
        )
    }

    fn configured(&mut self) -> Outcome {
        self.say(self.orchestra, "/mirror/phone/alwaysInExpandedLayoutChanged", &json!({ "isAlwaysInExpandLayout": false }))?;
        self.step(Step::Open);
        for package in std::mem::take(&mut self.wanted) {
            self.launch(package)?;
        }
        Ok(())
    }

    fn launch(&mut self, package: String) -> Outcome {
        if self.step != Step::Open {
            self.wanted.push(package);
            return Ok(());
        }
        if self.seats.values().any(|seat| seat.package == package) {
            return Ok(());
        }
        let session = guid();
        let flags = if package == WHOLE_SCREEN { UNCHECKED | AS_SCREEN } else { 0 };
        let body = json!({ "packageName": package, "sessionId": session, "targetScreenLayout": 0, "flags": flags });
        self.seats.insert(session, Seat { package, handle: None, channels: Vec::new(), early: Vec::new() });
        self.say(self.orchestra, "/mirror/phone/wakeScreen", &Json::Null)?;
        self.say(self.orchestra, "/mirror/phone/launchApp", &body)?;
        self.publish();
        Ok(())
    }

    /// The channel of that kind a window has.
    fn channel(&self, session: &str, kind: Kind) -> Option<u32> {
        self.seats.get(session)?.channels.iter().copied().find(|channel| self.line.kind(*channel) == Some(kind))
    }

    fn drop_files(&mut self, files: Files) -> Outcome {
        let told = files.told.clone();
        let session = self.seats.iter().find(|(_, seat)| seat.package == WHOLE_SCREEN).map(|(session, _)| session.clone());
        let ready = session.filter(|session| [Kind::Messages, Kind::Streams].iter().all(|kind| self.channel(session, *kind).is_some()));
        let begun = ready.ok_or_else(|| "the phone's screen is not open".into()).and_then(|session| Dropped::new(session, files));
        match begun {
            Ok(dropped) => {
                // The files are dropped in the middle of the screen.
                self.tell(&dropped.session.clone(), News::Middle)?;
                let (target, body) = dropped.start();
                self.say(self.channel(&dropped.session, Kind::Messages), target, &body)?;
                self.dropped = Some(dropped);
            }
            Err(e) => drop(told.send(drop::Told::Done(Err(e.to_string())))),
        }
        Ok(())
    }

    /// Keeps the time of the files being dropped.
    fn follow_drop(&mut self) -> Outcome {
        let Some(dropped) = &mut self.dropped else { return Ok(()) };
        if dropped.is_silent() {
            dropped.end(Err("the phone did not take the files".into()));
            self.dropped = None;
            return Ok(());
        }
        let Some((target, body)) = dropped.due() else { return Ok(()) };
        let session = dropped.session.clone();
        self.tell(&session, News::Middle)?;
        self.say(self.channel(&session, Kind::Messages), target, &body)
    }

    /// A channel is ready to use.
    fn ready(&mut self, channel: u32, kind: Kind) -> Outcome {
        let properties = self.line.properties(channel);
        let property = |name: &str| properties.get(name).map(String::as_str).unwrap_or_default();
        if kind == Kind::Sound {
            self.sounds.insert(channel, Sound::default());
            return Ok(());
        }
        match (property("workflow"), property("sessionId")) {
            ("launcher", _) if self.step == Step::Opening => {
                self.launcher = channel;
                self.begin("permission")?;
            }
            ("permission", _) if kind == Kind::Messages => {
                self.permission = Some(channel);
                self.say(self.permission, "/permission/requestPermission", &json!({ "permission": "screenScrape" }))?;
                self.step(Step::Accepting);
            }
            ("remote", "") if kind == Kind::Messages && self.orchestra.is_none() => {
                self.orchestra = Some(channel);
                self.configure()?;
            }
            ("audio", _) if kind == Kind::Messages => {
                self.audio = Some(channel);
                self.say(self.audio, "/audio/pcStreamingAllowed", &json!({ "isAudioStreamingAllowed": true }))?;
            }
            (_, session) if self.seats.contains_key(session) => {
                self.seats.get_mut(session).ok_or("no window")?.channels.push(channel);
                self.tell(session, News::Channel(kind, channel))?;
            }
            (workflow, _) => trace(|| format!("transfer: channel {channel} of {workflow} has no window")),
        }
        Ok(())
    }

    /// Passes something on to a window; the window opens with the channel of its picture.
    fn tell(&mut self, session: &str, news: News) -> Outcome {
        let Some(seat) = self.seats.get_mut(session) else { return Ok(()) };
        if seat.handle.is_none() && matches!(news, News::Channel(Kind::Picture, _)) {
            let title = self.names.get(&seat.package).cloned().unwrap_or_else(|| "My Phone".into());
            let (orders, gone) = (self.sender.clone(), session.to_owned());
            let line = self.line.clone();
            let post = Arc::new(move |channel, content| line.send_raw(channel, 0, content));
            let handle = window::open(title, post, move |result| {
                let _ = orders.send(Order::Gone(gone, result.err().map(|e| e.to_string())));
            })?;
            seat.early.drain(..).for_each(|news| handle.tell(news));
            seat.handle = Some(handle);
        }
        match &seat.handle {
            Some(handle) => handle.tell(news),
            None => seat.early.push(news),
        }
        Ok(())
    }

    fn heard(&mut self, channel: u32, target: &str, body: &[u8]) -> Outcome {
        let body: Json = serde_json::from_slice(body).unwrap_or_default();
        let session = self.seats.iter().find(|(_, seat)| seat.channels.contains(&channel)).map(|(session, _)| session.clone());
        trace(|| format!("transfer: {target}"));
        match target {
            "/permission/permissionStatus" => match body["status"].as_str() {
                Some("accept") if self.step != Step::Accepting => {}
                Some("accept") => {
                    self.step(Step::Starting);
                    // Sound is an extra: without it the pictures still come.
                    let sound = json!({ "permission": "oemAudio", "transactionId": guid() });
                    self.say(self.permission, "/permission/checkPermission", &sound)?;
                    self.begin("remote")?;
                }
                // Locked, the phone says no before its owner can answer: a later yes still counts.
                status => trace(|| format!("permission: screen {status:?}")),
            },
            "/permission/checkPermissionResult" | "/permission/showPermissionResult" => {
                let status = body["status"].as_str().unwrap_or_default();
                trace(|| format!("permission: sound {status}"));
                if status == "accept" && self.audio.is_none() {
                    self.begin("audio")?;
                } else if status == "deny" && !std::mem::replace(&mut self.sound_asked, true) {
                    let sound = json!({ "permission": "oemAudio", "transactionId": guid() });
                    self.say(self.permission, "/permission/showPermission", &sound)?;
                }
            }
            "/mirror/phone/defaultVirtualDisplaySize"
                if self.step == Step::Starting && body["transactionId"] == self.configuration.as_str() =>
            {
                self.configured()?;
            }
            "/mirror/phone/appLaunchResult" => {
                let result = body["result"].as_str().unwrap_or_default();
                trace(|| format!("transfer: launch {result}"));
                if !result.eq_ignore_ascii_case("success") {
                    let session = body["sessionId"].as_str().unwrap_or_default().to_owned();
                    self.gone(&session);
                    self.hub.set("screenError", json!({ "id": session, "error": result }));
                }
            }
            "/mirror/phone/requestSession" | "/mirror/phone/requestPhoneScreenSession" => {
                let package = body["packageName"].as_str().ok_or("the phone named no app")?.to_owned();
                let known = self.seats.iter().find(|(_, seat)| seat.package == package).map(|(session, _)| session.clone());
                let session = known.clone().unwrap_or_else(guid);
                let answer = json!({
                    "sessionId": session, "transactionId": body["transactionId"],
                    "sessionAlreadyExists": known.is_some(), "targetScreenLayout": 0,
                });
                self.seats.entry(session).or_insert(Seat { package, handle: None, channels: Vec::new(), early: Vec::new() });
                self.say(Some(channel), "/mirror/phone/requestSessionResult", &answer)?;
                self.publish();
            }
            "/mirror/phone/requestBlackScreenState" => {
                self.say(Some(channel), "/mirror/phone/blackScreen", &json!({ "blackScreenToggleState": false }))?;
            }
            "/mirror/phone/requestMoveToVD" => {
                let answer = json!({ "result": true, "transactionId": body["transactionId"] });
                self.say(Some(channel), "/mirror/phone/requestMoveToVDResult", &answer)?;
            }
            "/drag/requestItem" => {
                let streams = session.and_then(|session| self.channel(&session, Kind::Streams));
                if let (Some(channel), Some(dropped), Some(item)) = (streams, &mut self.dropped, body["itemId"].as_str()) {
                    let sender = self.sender.clone();
                    dropped.asked(item, self.line.streams(channel), move |error| drop(sender.send(Order::Sent(error))));
                }
            }
            "/drag/complete" => trace(|| format!("transfer: dropped on {}, {}", body["dropTarget"], body["droppedItemCount"])),
            "/drag/cancel" => {
                if let Some(dropped) = self.dropped.take() {
                    dropped.end(Err(format!("the phone did not take the files (reason {})", body["reason"])));
                }
            }
            "/mirror/phone/disconnecting" => {
                let transaction = body["transactionId"].as_str().unwrap_or_default();
                trace(|| format!("transfer: the phone disconnects, reason {}", body["reason"]));
                self.say(Some(channel), "/mirror/phone/disconnectingResult", &json!({ "transactionId": transaction }))?;
                if let Some(session) = session {
                    self.gone(&session);
                }
            }
            _ => {
                if let Some(session) = session {
                    self.tell(&session, News::Said(target.to_owned(), body))?;
                }
            }
        }
        Ok(())
    }

    /// Takes a window and its channels away.
    fn gone(&mut self, session: &str) {
        let Some(seat) = self.seats.remove(session) else { return };
        if let Some(handle) = &seat.handle {
            handle.tell(News::Close);
        }
        seat.channels.iter().for_each(|channel| self.line.close(*channel));
        self.publish();
    }

    fn item(&mut self, channel: u32, item: Item) -> Outcome {
        match item {
            Item::Ready(kind) => self.ready(channel, kind)?,
            Item::Message(target, body) => self.heard(channel, &target, &body)?,
            Item::Raw(step, content) => {
                if let Some(sound) = self.sounds.get_mut(&channel) {
                    match sound.receive(step, &content) {
                        Ok(replies) => {
                            for (step, reply) in replies {
                                self.line.send_raw(channel, step, reply)?;
                            }
                        }
                        Err(e) => trace(|| format!("dropped: sound: {e}")),
                    }
                    return Ok(());
                }
                let seat = self.seats.iter().find(|(_, seat)| seat.channels.contains(&channel));
                if let Some(session) = seat.map(|(session, _)| session.clone()) {
                    let picture = self.line.kind(channel) == Some(Kind::Picture);
                    self.tell(&session, if picture { News::Picture(content) } else { News::Input(content) })?;
                }
            }
            Item::Closed if channel == 0 => return Err("the phone closed the line".into()),
            Item::Closed => {
                self.sounds.remove(&channel);
                if self.orchestra == Some(channel) {
                    return Err("the phone closed its screen".into());
                }
                let seat = self.seats.iter().find(|(_, seat)| seat.channels.contains(&channel));
                if let Some(session) = seat.map(|(session, _)| session.clone()) {
                    self.gone(&session);
                }
            }
            _ => {}
        }
        Ok(())
    }

    /// Follows the orders and the phone until the last window is closed.
    fn run(&mut self, items: &Items) -> Outcome {
        loop {
            match items.recv_timeout(BEAT) {
                Ok((channel, item)) => self.item(channel, item)?,
                Err(RecvTimeoutError::Timeout) => {}
                Err(RecvTimeoutError::Disconnected) => return Err("the phone closed the line".into()),
            }
            while let Ok(order) = self.orders.try_recv() {
                match order {
                    Order::Open(package) => self.launch(package)?,
                    Order::Keyboard => {
                        self.say(self.orchestra, "/mirror/phone/launchCustomIntent", &json!({ "intentKey": "hardware_keyboard_settings" }))?;
                    }
                    Order::Gone(session, error) => {
                        self.gone(&session);
                        if let Some(error) = error {
                            return Err(error.into());
                        }
                    }
                    Order::CloseAll => return Ok(()),
                    Order::Drop(files) => self.drop_files(files)?,
                    Order::Sent(error) => {
                        if self.dropped.as_mut().is_some_and(|dropped| dropped.sent(error)) {
                            self.dropped = None;
                        }
                    }
                }
            }
            self.follow_drop()?;
            let waited = self.since.elapsed();
            match self.step {
                Step::Open if self.seats.is_empty() => return Ok(()),
                Step::Open => {}
                Step::Accepting if waited > OWNER_PATIENCE => return Err("nobody accepted on the phone".into()),
                Step::Accepting => {}
                // Not every phone confirms what it was told of this desktop.
                Step::Starting if self.orchestra.is_some() && waited > PATIENCE / 3 => self.configured()?,
                _ if waited > PATIENCE => return Err("the phone did not open its screen in time".into()),
                _ => {}
            }
        }
    }

    fn end(&mut self) {
        if let Some(dropped) = self.dropped.take() {
            dropped.end(Err("the phone's screen was closed".into()));
        }
        let sessions: Vec<String> = self.seats.keys().cloned().collect();
        sessions.iter().for_each(|session| self.gone(session));
        for (workflow, id) in std::mem::take(&mut self.started).into_iter().rev() {
            let _ = self.say(Some(self.launcher), "/stopWorkflow", &json!({ "workflow": workflow, "workflowId": id }));
        }
        self.line.hang_up();
    }
}

impl Features {
    /// Agrees with the phone on the line of its screen.
    fn screen_line(&self) -> Outcome<(Arc<Direct>, Items)> {
        let offer = json!({
            "contractVersion": { "versionMin": CONTRACT, "versionMax": CONTRACT },
            "settings": { "remoteTaskTransfer": true, "connectionType": 0, "audio": true },
            "instanceId": guid(),
            "multipleConnections": false,
        });
        let request = Set::default()
            .with("isuserinitiated", true)
            .with("correlationVector", hex(8))
            .with("contentType", "nanoHandshake")
            .with("handshake", offer.to_string())
            .with("sequenceNumber", stamp())
            .with("workflow", "permission");
        let answer = self.send("/nanohandshake", request)?;
        let answer = answer.text("handshake").ok_or("the phone gave no address")?;
        Direct::open_whole(&serde_json::from_str(answer)?)
    }

    /// Opens an app of the phone, or its whole screen when `package` is empty.
    pub fn open_screen(&self, package: &str) -> Outcome {
        let package = if package.is_empty() { WHOLE_SCREEN } else { package };
        if self.screen.tell(Order::Open(package.to_owned())) {
            return Ok(());
        }
        self.hub.set("screen", json!({ "state": "connecting", "windows": [] }));
        let (sender, orders) = channel();
        *self.screen.0.lock().unwrap_or_else(PoisonError::into_inner) = Some(sender.clone());
        let failed = |e: &dyn std::fmt::Display| json!({ "state": "failed", "windows": [], "error": e.to_string() });
        let (line, items) = self.screen_line().inspect_err(|e| self.hub.set("screen", failed(e)))?;
        let mut show = Show {
            hub: self.hub.clone(),
            line,
            orders,
            sender,
            names: self.app_names(),
            step: Step::Opening,
            since: Instant::now(),
            launcher: 0,
            permission: None,
            orchestra: None,
            audio: None,
            sound_asked: false,
            configuration: String::new(),
            started: Vec::new(),
            wanted: vec![package.to_owned()],
            seats: HashMap::new(),
            sounds: HashMap::new(),
            dropped: None,
        };
        std::thread::spawn(move || {
            let result = show.run(&items);
            show.end();
            trace(|| format!("transfer: screen over: {result:?}"));
            show.hub.set("screen", match result {
                Ok(()) => json!({ "state": "closed", "windows": [] }),
                Err(e) => failed(&e),
            });
        });
        Ok(())
    }

    /// Drops files on the open screen; false when it is not open.
    pub fn drop_on_screen(&self, files: Files) -> bool {
        self.screen.tell(Order::Drop(files))
    }

    pub fn close_screen(&self) {
        self.screen.tell(Order::CloseAll);
    }

    pub fn phone_keyboard(&self) -> Outcome {
        self.screen.tell(Order::Keyboard).then_some(()).ok_or_else(|| "the phone's screen is not open".into())
    }
}
