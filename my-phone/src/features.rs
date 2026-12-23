//! What the phone and this computer do for each other over the link: status, notifications, messages,
//! contacts, calls, photos and apps. Publishes them by topic and runs the commands about them.

use std::collections::{BTreeMap, HashMap};
use std::io::Read;
use std::path::PathBuf;
use std::sync::mpsc::Receiver;
use std::sync::{Arc, Mutex, MutexGuard, OnceLock, PoisonError};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use serde_json::{Map, Value as Json, json};
use sha2::{Digest, Sha256};

use crate::Outcome;
use crate::status;
use crate::banners::{self, Banners};
use crate::clipboard::{self, Clipboard, Content};
use crate::files::{self, Lines};
use crate::hub::Hub;
use crate::players;
use crate::companion::{Companion, Stage};
use crate::link::{Event, Link, Message, trace, Why};
use crate::proto;
use crate::relay::{guid, hex};
use crate::screen::Screen;
use crate::settings::Settings;
use crate::storage::Storage;
use crate::tables::Tables;
use crate::values::{Item, Set};

const CONTENT: &str = "/legacy/phonecontent";
const RESOURCES: &str = "/DeviceResourceManager";
/// The phone's word on the files permission.
const FILES_NEWS: u64 = 3;
const NEWS: &str = "/Context/Publish";
/// What is said about a direct line goes to the speaker's id below this.
const CONTEXT: &str = "/Context/Message/";
/// What a piece of news is about.
/// The phone's files, its room.
const STORAGE_NEWS: u64 = 4;
const STATUS_NEWS: u64 = 8;
const CLIPBOARD_NEWS: u64 = 9;
/// The clipboard's requests and answers.
const CLIPBOARD: &str = "/clipboard";
const OWN_STATUS: &str = "/remotedevicestatus";
const CONTENT_WANTED: u64 = 1;
const SHARING_ON: u64 = 2;
const SHARING_OFF: u64 = 3;
const STATE_WANTED: u64 = 5;
const CHANGED: u64 = 6;
/// The version of the messages' form this computer speaks.
const CONTRACT: f64 = 3.99;
const APP_VERSION: &str = "1.26102.185.0";
const PATIENCE: Duration = Duration::from_secs(60);
/// The phone says at once why it refuses to act on a notification, and often nothing when it did.
const REFUSAL: Duration = Duration::from_secs(3);
/// How long a notification may take to change after one of its buttons is pressed.
const PRESSED: Duration = Duration::from_secs(4);
/// The most recent messages, calls and photos that are published.
const THREAD: usize = 200;
const CALLS: usize = 100;
const PHOTOS: usize = 60;

/// The operations on notifications.
const DISMISS: i32 = 2;
const LIST: i32 = 3;
const CLEAR: i32 = 4;
const ACT: i32 = 5;

struct State {
    tables: Tables,
    status: Set,
    /// Each notification as the phone wrote it, by its key.
    notifications: BTreeMap<String, Json>,
    /// Exchanges under way: which content type each belongs to.
    exchanges: HashMap<String, String>,
    /// The conversation on show.
    open: Option<i64>,
}

pub struct Features {
    pub link: Arc<Link>,
    /// The way for files, once it is known.
    pub companion: OnceLock<Companion>,
    pub hub: Arc<Hub>,
    pub name: String,
    installation: String,
    pub cache: PathBuf,
    pub device: String,
    pub lines: Lines,
    pub screen: Screen,
    pub storage: Storage,
    settings: Settings,
    clipboard: Clipboard,
    banners: Banners,
    state: Mutex<State>,
}

fn now_ms() -> i64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |time| time.as_millis() as i64)
}

fn texts(values: &[&str]) -> Vec<String> {
    values.iter().map(|value| (*value).to_owned()).collect()
}

/// An id for this installation, always the same for the same device id.
fn installation(device: &str) -> String {
    let digest = Sha256::digest(device.as_bytes());
    let mut id: String = digest[..16].iter().map(|byte| format!("{byte:02X}")).collect();
    for at in [20, 16, 12, 8] {
        id.insert(at, '-');
    }
    id
}

fn read(message: &Message) -> Outcome<Set> {
    let packed = message.header("_isGzippedCompressed").is_some_and(|value| value.eq_ignore_ascii_case("true"));
    if !packed {
        return Set::decode(&message.body);
    }
    let mut body = Vec::new();
    flate2::read::GzDecoder::new(&message.body[..]).read_to_end(&mut body)?;
    Set::decode(&body)
}

/// The end of a phone number, the same whether it is written the national or the international way.
fn number_key(number: &str) -> String {
    let digits: Vec<char> = number.chars().filter(char::is_ascii_digit).collect();
    if digits.len() < 7 { number.to_lowercase() } else { digits[digits.len().saturating_sub(9)..].iter().collect() }
}

fn text<'a>(row: &'a Map<String, Json>, name: &str) -> &'a str {
    row.get(name).and_then(Json::as_str).unwrap_or_default()
}

fn long(row: &Map<String, Json>, name: &str) -> i64 {
    row.get(name).and_then(Json::as_i64).unwrap_or_default()
}

/// What the phone's refusal means; the interface translates it.
fn refusal(result: i64) -> Option<&'static str> {
    Some(match result {
        0 | 4 | 20 => return None,
        5 | 6 => "refused on the phone",
        7 | 9 => "the phone needs a permission",
        8 | 12 => "the phone does not sync over mobile data",
        13 => "the phone turned its features off",
        19 => "the phone is locked",
        _ => "the phone could not do it",
    })
}

/// Where what comes from the phone is kept.
pub fn cache_folder() -> Outcome<PathBuf> {
    let cache = std::env::var_os("XDG_CACHE_HOME")
        .map(PathBuf::from)
        .or_else(|| Some(PathBuf::from(std::env::var_os("HOME")?).join(".cache")))
        .ok_or("HOME is not set")?
        .join("my-phone");
    // The images are private.
    std::fs::create_dir_all(&cache)?;
    std::fs::set_permissions(&cache, std::os::unix::fs::PermissionsExt::from_mode(0o700))?;
    Ok(cache)
}

impl Features {
    pub fn new(link: Arc<Link>, hub: Arc<Hub>, device: &str) -> Outcome<Self> {
        let host = std::fs::read_to_string("/etc/hostname").unwrap_or_default();
        let cache = cache_folder()?;
        let settings = Settings::load()?;
        hub.set("settings", settings.json());
        Ok(Self {
            link,
            companion: OnceLock::new(),
            hub,
            device: device.to_owned(),
            lines: Lines::default(),
            screen: Screen::default(),
            storage: Storage::default(),
            settings,
            clipboard: Clipboard::default(),
            banners: Banners::new()?,
            name: host.trim().split('.').next().unwrap_or_default().to_owned(),
            installation: installation(device),
            state: Mutex::new(State {
                tables: Tables::new(cache.clone()),
                status: Set::default(),
                notifications: BTreeMap::new(),
                exchanges: HashMap::new(),
                open: None,
            }),
            cache,
        })
    }

    fn state(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Follows the link, for ever.
    pub fn follow(self: &Arc<Self>, events: Receiver<Event>) {
        for event in events {
            match event {
                Event::Present(present) => {
                    self.hub.set("linked", json!(present));
                    if present {
                        if let Ok(companion) = self.companion() {
                            companion.link.renew();
                        }
                        // Not here: the phone's requests must be answered while it waits.
                        let this = self.clone();
                        std::thread::spawn(move || {
                            // Without this meeting the phone sends nothing, so one lost reply must not end it.
                            for pause in [5, 15, 30, 60, 0] {
                                let Err(e) = this.link.validate().and_then(|()| this.meet()) else { return };
                                eprintln!("my-phone: meeting the phone: {e}");
                                std::thread::sleep(Duration::from_secs(pause));
                                if !this.link.present() {
                                    return;
                                }
                            }
                        });
                    }
                }
                Event::Request(message) => {
                    if let Err(e) = self.answer(&message) {
                        eprintln!("my-phone: answering the phone: {e}");
                    }
                }
            }
        }
    }

    fn signed(&self, set: Set) -> Set {
        set.with("displayName", self.name.as_str())
            .with("appVersion", APP_VERSION)
            .with("installationId", self.installation.as_str())
            .with("contractVersion", CONTRACT)
    }

    pub fn send(&self, route: &str, set: Set) -> Outcome<Set> {
        self.link.reach()?;
        self.accepted(route, &self.link.request(self.message(route, set), PATIENCE)?)
    }

    fn message(&self, route: &str, set: Set) -> Message {
        let vector = set.text("correlationVector").map(str::to_owned);
        let mut message = Message::new(false, &[("_route", route)], self.signed(set).encode());
        message.vector = vector;
        message
    }

    /// What the reply holds, unless it is a refusal.
    fn accepted(&self, route: &str, reply: &Message) -> Outcome<Set> {
        let values = read(reply)?;
        trace(|| format!("< reply to {route}: {}", shape(&values)));
        let result = reply.header("result").and_then(|value| value.trim().parse().ok()).or(values.number("result"));
        match refusal(result.unwrap_or(-1)) {
            None => Ok(values),
            Some(reason) => Err(reason.into()),
        }
    }

    /// Acts on the phone's notifications.
    fn notify(&self, trigger: &'static str, set: Set) -> Outcome {
        let why = Why { trigger, scenario: "Notifications", by_user: false };
        self.press("/notifications", asked("notifications", false, set), why)
    }

    /// Sends what a button does; the phone may do it without a word.
    pub fn press(&self, route: &str, set: Set, why: Why) -> Outcome {
        self.link.reach()?;
        let mut message = self.message(route, set);
        message.why = Some(why);
        match self.link.offer(message, REFUSAL)? {
            Some(reply) => self.accepted(route, &reply).map(|_| ()),
            None => Ok(()),
        }
    }

    /// A feature's request.
    fn ask(&self, route: &str, content: &str, by_user: bool, set: Set) -> Outcome<Set> {
        self.send(route, asked(content, by_user, set))
    }

    /// Asks one of the phone's resources, by its number or its path; returns its answer.
    pub fn resource(&self, kind: u64, path: &str, action: u64, payload: &proto::Message) -> Outcome<proto::Message> {
        Self::resource_on(&self.link, kind, path, action, payload)
    }

    pub fn resource_on(link: &Link, kind: u64, path: &str, action: u64, payload: &proto::Message) -> Outcome<proto::Message> {
        link.reach()?;
        let body = proto::Message::default().number(1, kind).number(2, action).message(3, payload).text(4, path);
        let headers = [("_route", RESOURCES), ("ms-content-type", "application/x-binary")];
        let reply = link.request(Message::new(true, &headers, body.encode()), PATIENCE)?;
        let reply = proto::Message::decode(&reply.body)?;
        if reply.get_number(2) == 2 {
            return Err("the phone does not offer this".into());
        }
        proto::Message::decode(&reply.get_bytes(1).unwrap_or_default())
    }

    /// The first message of each meeting: what this computer wants kept in step.
    fn meet(&self) -> Outcome {
        let nothing_yet = [
            "media_info", "mms", "sms", "conversation", "subscription", "phoneApps", "call_logs", "contact", "phonenumber",
            "emailaddress", "postaladdress", "contactdate", "contacturl", "browserHistory", "continuityAppContext",
        ];
        let sequences = nothing_yet.iter().fold(Set::default(), |set, name| set.with(name, -1i64));
        let configuration = Set::default()
            .with("BatteryIndicator", true)
            .with("DeviceIndicators", true)
            .with("DeviceIndicatorsBluetooth", true)
            .with("DeviceIndicatorsDND", true)
            .with("DeviceIndicatorsVolume", true)
            .with("AirplaneMode", true)
            .with("Wallpaper", false)
            .with("RemoteControlPhoneToPc", true)
            .with("SequencedContentSyncs", true)
            .with("SyncSkipMetadataForAuto", false)
            .with("AndroidCanaryOptInNotifications", false)
            .with("yppPresenceFlowConfig", false)
            .with("UnlinkableVersion", 2i32)
            .with("MediaInfoSync", true)
            .with("PhotosLegacySync", false)
            .with("MediaInfoSnapshotSize", 500i32)
            .with("AutoHydratedThumbnailsCount", PHOTOS as i32);
        let configuration = messages_configuration(configuration)
            .with("AudioInfoSyncEnabled", true)
            .with("RecentApps", false)
            .with("AppHandoff", false)
            .with("Exp006", true)
            .with("CallLogs", true)
            .with("ContactsV2Sync", true)
            .with("ContactThumbnails", true)
            .with("fileTransferToPcRetryEnabled", false)
            .with("btWakeUserEnabled", false)
            .with("BrowserHistory", false)
            .with("TaskContinuityVersion", 1u32)
            .with("TaskContinuity", false);
        let attributes = Set::default()
            .with("flightRing", "Public")
            .with("appVersion", APP_VERSION)
            .with("displayName", self.name.as_str());
        let mut request = Set::default()
            .with("correlationVector", hex(8))
            .with("contentType", "connect")
            .with("sequenceNumbers", sequences)
            .with("configuration", configuration)
            .with("attributes", attributes);
        for (name, value) in self.known_notifications().iter() {
            request.put(name, value.clone());
        }
        request.put("supportsNotificationSyncCompletion", true);
        let reply = self.send("/connect/v1", request)?;
        self.status(&reply);

        // The phone now sends every list by itself; only these two wait to be asked.
        let set = Set::default().with("relatedCorrelationIds", texts(&[&hex(8)])).with("subcontentTypes", texts(&["deviceStatus"]));
        if let Err(e) = self.ask("/devicestatus", "deviceStatus", false, set) {
            eprintln!("my-phone: the phone's state: {e}");
        }
        let known = self.known_notifications();
        self.ask("/notifications", "notifications", false, known)?;
        self.share_clipboard()
    }

    /// Tells the phone whether this computer shares its clipboard.
    fn share_clipboard(&self) -> Outcome {
        let state = if self.settings.is_on("clipboard") { SHARING_ON } else { SHARING_OFF };
        self.resource(4, CLIPBOARD, 1, &proto::Message::default().number(1, state)).map(|_| ())
    }

    /// Tells the phone about every change of this computer's clipboard, for ever.
    pub fn watch_clipboard(&self) {
        let result = self.clipboard.watch(|| {
            if !self.settings.is_on("clipboard") || !self.link.present() {
                return;
            }
            let news = proto::Message::default().number(2, CHANGED).text(3, &guid());
            let news = proto::Message::default().message(1, &news);
            let body = proto::Message::default()
                .number(1, CLIPBOARD_NEWS)
                .text(2, &self.device)
                .text(3, &guid())
                .message(4, &news)
                .number(5, 1)
                .number(6, 1);
            let headers = [("_route", NEWS), ("ms-content-type", "application/x-binary")];
            if let Err(e) = self.link.request(Message::new(true, &headers, body.encode()), PATIENCE) {
                eprintln!("my-phone: clipboard: {e}");
            }
        });
        if let Err(e) = result {
            eprintln!("my-phone: clipboard: {e}");
        }
    }

    /// News the phone publishes.
    fn news(self: &Arc<Self>, link: &Link, message: &Message) -> Outcome {
        link.respond(message, &[("ms-content-type", "text/json")], b"{}".to_vec())?;
        let news = proto::Message::decode(&message.body)?;
        let payload = news.get_message(4)?.unwrap_or_default();
        let payload = payload.get_message(2)?.unwrap_or_default();
        trace(|| format!("< news {}", news.get_number(1)));
        match news.get_number(1) {
            FILES_NEWS => {
                if let Ok(companion) = self.companion() && companion.link.is(link) {
                    companion.set(Stage::Open);
                }
            }
            STORAGE_NEWS => self.files_news(&payload)?,
            STATUS_NEWS if payload.get_number(1) == 1 => {
                if let Some(state) = payload.get_message(2)? {
                    self.status(&status_news(&state));
                }
            }
            CLIPBOARD_NEWS if payload.get_number(2) == CHANGED && self.settings.is_on("clipboard") => {
                let wanted = proto::Message::default().number(1, CONTENT_WANTED).text(2, &payload.get_text(3).unwrap_or_default());
                // Not here: the answer comes through the thread that reads the news.
                let this = self.clone();
                std::thread::spawn(move || {
                    let result = this.resource(4, CLIPBOARD, 1, &wanted).and_then(|answer| match Content::from_answer(&answer)? {
                        Some(content) => this.clipboard.write(&content),
                        None => Ok(()),
                    });
                    if let Err(e) = result {
                        eprintln!("my-phone: clipboard: {e}");
                    }
                });
            }
            _ => {}
        }
        Ok(())
    }

    /// Answers a request for one of this computer's resources.
    fn own_resource(self: &Arc<Self>, link: &Link, message: &Message) -> Outcome {
        let request = proto::Message::decode(&message.body)?;
        let path = request.get_text(4).unwrap_or_default();
        trace(|| format!("< wants {path}"));
        if path.starts_with(files::OFFER) {
            return self.offered(link, message, &request);
        }
        if path.split('?').next() == Some(OWN_STATUS) {
            let body = proto::Message::default().message(1, &status::answer()).number(2, 1);
            return link.respond(message, &[("ms-content-type", "application/x-binary")], body.encode());
        }
        if path.split('?').next() != Some(CLIPBOARD) {
            return link.refuse(message);
        }
        let wanted = request.get_message(3)?.unwrap_or_default();
        let answer = proto::Message::default();
        let answer = match wanted.get_number(1) {
            _ if !self.settings.is_on("clipboard") => answer.number(2, 9),
            CONTENT_WANTED => match clipboard::read() {
                Some(content) => answer.message(1, &content.item()).number(2, 1),
                None => answer.number(2, 7),
            },
            STATE_WANTED => answer.number(2, 8),
            _ => answer.number(2, 4),
        };
        let answer = answer.text(3, &wanted.get_text(2).filter(|id| !id.is_empty()).unwrap_or_else(guid));
        let body = proto::Message::default().message(1, &answer).number(2, 1);
        link.respond(message, &[("ms-content-type", "application/x-binary")], body.encode())
    }

    fn known_notifications(&self) -> Set {
        let state = self.state();
        let keys: Vec<String> = state.notifications.keys().cloned().collect();
        let times: Vec<i64> = state.notifications.values().map(|item| item["postTime"].as_i64().unwrap_or(0)).collect();
        Set::default()
            .with("operation", LIST)
            .with("notificationKeysCount", keys.len() as i32)
            .with("notificationKeys", keys)
            .with("postTimes", times)
    }

    /// Answers a request that is not about the phone's content, on the link it came by.
    pub fn platform(self: &Arc<Self>, link: &Link, message: &Message) -> Outcome {
        match message.header("_route") {
            Some(NEWS) => self.news(link, message),
            Some(RESOURCES) => self.own_resource(link, message),
            Some(route) if route.starts_with(CONTEXT) => {
                let news = proto::Message::decode(&message.body)?;
                link.respond(message, &[("ms-content-type", "text/json")], br#"{"processStatus":"Success"}"#.to_vec())?;
                self.lines.told(news);
                Ok(())
            }
            route => {
                trace(|| format!("< refused {route:?}"));
                link.refuse(message)
            }
        }
    }

    /// Answers one request from the phone.
    fn answer(self: &Arc<Self>, message: &Message) -> Outcome {
        if message.platform {
            return self.platform(&self.link, message);
        }
        if message.header("_route").is_some_and(|route| route != CONTENT) {
            trace(|| format!("< refused {:?}", message.header("_route")));
            return self.link.refuse(message);
        }
        let result = read(message).and_then(|values| self.content(message, &values));
        let answer = result.unwrap_or_else(|e| {
            eprintln!("my-phone: the phone's content was not understood: {e}");
            Set::default().with("result", 1i32)
        });
        let result = answer.number("result").unwrap_or(1).to_string();
        self.link.respond(message, &[("result", &result)], answer.encode())
    }

    fn content(&self, message: &Message, values: &Set) -> Outcome<Set> {
        let named = |name: &str| values.text(name).or_else(|| message.header(name)).unwrap_or_default().to_owned();
        let vector = named("correlationVector");
        let exchange = values.text("syncID").map_or_else(|| vector.clone(), str::to_owned);
        let content = named("contentType");
        trace(|| format!("< {content} {}", shape(values)));
        self.status(values);
        let done = Set::default().with("result", 0i32);

        if values.has("metadata") {
            let mut answer = Set::default()
                .with("correlationVector", vector.as_str())
                .with("contentType", content.as_str())
                .with("contractVersion", CONTRACT);
            let mut state = self.state();
            let total = match content.as_str() {
                "notifications" => values.texts("notificationKeys").len(),
                "contactsV2" => {
                    // Not kept, but the phone waits for a word about each.
                    for unused in ["contactPostalAddressIds", "contactDateIds", "contactUrlIds"] {
                        answer.put(unused, Vec::<i64>::new());
                    }
                    state.tables.announced(&content, values, &mut answer)
                }
                "messaging" => {
                    answer.put("messagingMmsPartIds", Vec::<i64>::new());
                    state.tables.announced(&content, values, &mut answer)
                }
                "mediaInfo" => {
                    let total = state.tables.announced(&content, values, &mut answer);
                    let first = match answer.get("mediaIds") {
                        Some(Item::Longs(ids)) => ids.iter().take(PHOTOS).copied().collect(),
                        _ => Vec::new(),
                    };
                    answer.put("mediaRequestedIds", first);
                    total
                }
                "callLogs" | "phoneApps" => state.tables.announced(&content, values, &mut answer),
                "deviceStatus" | "permissions" => 0,
                _ => return Ok(Set::default().with("result", 2i32)),
            };
            state.exchanges.insert(exchange, content.clone());
            drop(state);
            self.publish(&content);
            answer.put("itemCount", i32::try_from(total)?);
            return Ok(answer.with("result", 0i32));
        }

        let content = self.state().exchanges.get(&exchange).cloned().unwrap_or(content);
        match content.as_str() {
            "notifications" => self.notified(values)?,
            "messaging" | "contactsV2" | "callLogs" | "mediaInfo" | "phoneApps" => {
                self.state().tables.delivered(&content, values);
                self.publish(&content);
            }
            "deviceStatus" | "permissions" | "heartbeat" => {}
            _ => return Ok(Set::default().with("result", 1i32)),
        }
        Ok(done)
    }

    /// Any message may carry news of the phone's state.
    fn status(&self, values: &Set) {
        let mut state = self.state();
        let names = [
            ("batteryPercent", "batteryPercent"), ("batteryCharging", "charging"), ("batteryPowersave", "powerSave"),
            ("batteryPowerSave", "powerSave"), ("bluetoothState", "bluetooth"), ("doNotDisturbStatus", "doNotDisturb"),
            ("networkOperator", "operator"), ("networkSignalStrength", "signal"), ("networkSignalStrengthMax", "signalMax"),
            ("mobileDataStatus", "mobileData"), ("ringerMode", "ringer"), ("wifiSignalLevel", "wifiSignal"),
            ("wifiState", "wifi"), ("airplaneMode", "airplane"),
        ];
        let mut changed = false;
        for (wire, name) in names {
            if let Some(value) = values.get(wire) {
                state.status.put(name, value.clone());
                changed = true;
            }
        }
        if changed {
            self.hub.set("status", state.status.json());
        }
    }

    fn notified(&self, values: &Set) -> Outcome {
        let operations = match values.get("operations") {
            Some(Item::Ints(operations)) => operations,
            _ => return Err("notifications without operations".into()),
        };
        let mut state = self.state();
        let (mut news, mut gone) = (Vec::new(), Vec::new());
        for ((key, operation), item) in values.texts("notificationKeys").iter().zip(operations).zip(values.texts("notifications")) {
            match operation {
                1 | 3 => {
                    let item: Json = serde_json::from_str(item)?;
                    if let Some(key) = item["key"].as_str() {
                        let item = players::completed(item.clone(), state.notifications.get(key));
                        let known = state.notifications.insert(key.to_owned(), item.clone()).is_some();
                        // 3 is one that was there already.
                        if *operation == 1 && banners::deserves(&item, known) {
                            news.push(notification(&state.tables, &item));
                        }
                    }
                }
                2 => {
                    state.notifications.remove(key);
                    gone.push(key);
                }
                // The phone starts over: the keys before belong to a session that is gone.
                7 if !key.is_empty() => state.notifications.clear(),
                _ => {}
            }
        }
        drop(state);
        self.publish("notifications");
        gone.into_iter().for_each(|key| self.banners.hide(key));
        if self.settings.is_on("banners") {
            for item in &news {
                if let Err(e) = self.banners.show(item) {
                    eprintln!("my-phone: banner: {e}");
                }
            }
        }
        Ok(())
    }

    /// Passes the buttons pressed on banners to the phone, for ever.
    pub fn watch_banners(self: &Arc<Self>) {
        let result = self.banners.listen(|key, index, answer| {
            // On its own thread: the next press must not wait for the phone.
            let (features, pressed) = (self.clone(), json!({ "key": key, "index": index, "text": answer }));
            std::thread::spawn(move || {
                if let Err(e) = features.command("notifications.act", &pressed) {
                    eprintln!("my-phone: banner: {e}");
                }
            });
        });
        if let Err(e) = result {
            eprintln!("my-phone: banners: {e}");
        }
    }

    /// Publishes the topics a content type feeds.
    fn publish(&self, content: &str) {
        let state = self.state();
        let tables = &state.tables;
        match content {
            "notifications" => {
                let mut items: Vec<Json> = state.notifications.values().filter(|item| !players::is_player(item)).map(|item| notification(tables, item)).collect();
                items.sort_by_key(|item| std::cmp::Reverse(item["time"].as_i64()));
                self.hub.set("notifications", json!(items));
                self.hub.set("players", players::list(&state.notifications, &self.cache.join("covers")));
            }
            "messaging" => {
                self.hub.set("conversations", conversations(tables));
                self.hub.set("thread", state.open.map_or(Json::Null, |id| thread(tables, id)));
            }
            "contactsV2" => {
                self.hub.set("contacts", contacts(tables));
                self.hub.set("conversations", conversations(tables));
                self.hub.set("calls", calls(tables));
            }
            "callLogs" => self.hub.set("calls", calls(tables)),
            "mediaInfo" => {
                let mut photos: Vec<Json> = tables
                    .rows("photos")
                    .map(|(id, row)| {
                        json!({
                            "id": id, "name": row.get("mediaNames"), "time": long(row, "mediaTakenTimes"),
                            "size": row.get("mediaSizes"), "image": row.get("image"),
                        })
                    })
                    .collect();
                photos.sort_by_key(|photo| std::cmp::Reverse(photo["time"].as_i64()));
                photos.truncate(PHOTOS);
                self.hub.set("photos", json!(photos));
            }
            "phoneApps" => {
                let mut apps: Vec<Json> = tables
                    .rows("apps")
                    .map(|(_, row)| json!({ "package": row.get("appPackageNames"), "name": row.get("appNames"), "image": row.get("image") }))
                    .collect();
                apps.sort_by_key(|app| app["name"].as_str().unwrap_or_default().to_lowercase());
                self.hub.set("apps", json!(apps));
                drop(state);
                // They show the apps' icons.
                self.publish("notifications");
            }
            _ => {}
        }
    }

    /// The apps' names, by package.
    pub fn app_names(&self) -> HashMap<String, String> {
        let state = self.state();
        state.tables.rows("apps").map(|(_, row)| (text(row, "appPackageNames").to_owned(), text(row, "appNames").to_owned())).collect()
    }

    pub fn command(self: &Arc<Self>, name: &str, value: &Json) -> Outcome {
        let given = |field: &str| value[field].as_str().ok_or_else(|| format!("{field} is missing"));
        match name {
            "notifications.dismiss" => {
                let key = value.as_str().ok_or("the notification is missing")?;
                self.notify("NotificationsDismiss", Set::default().with("operation", DISMISS).with("key", key))?;
                // The phone says when it is gone; until then it is still there.
                let until = Instant::now() + REFUSAL;
                while self.state().notifications.contains_key(key) {
                    if Instant::now() > until {
                        return Err("the phone kept the notification".into());
                    }
                    std::thread::sleep(Duration::from_millis(50));
                }
            }
            "notifications.clear" => {
                let state = self.state();
                let keys: Vec<String> =
                    state.notifications.iter().filter(|(_, item)| !players::is_player(item)).map(|(key, _)| key.clone()).collect();
                drop(state);
                let set = Set::default().with("operation", CLEAR).with("notificationKeysCount", keys.len() as i32).with("notificationKeys", keys);
                self.notify("NotificationsClearAll", set)?;
            }
            "notifications.act" => {
                let mut trigger = "NotificationsFeedAction";
                let mut set = Set::default().with("operation", ACT).with("key", given("key")?);
                set.put("actionIndex", i32::try_from(value["index"].as_i64().ok_or("index is missing")?)?);
                if let Some(reply) = value["text"].as_str().filter(|text| !text.is_empty()) {
                    set.put("inlineReplyMessage", reply);
                    trigger = "NotificationsFeedInlineReply";
                }
                let key = given("key")?;
                let before = self.state().notifications.get(key).cloned();
                self.notify(trigger, set)?;
                if trigger == "NotificationsFeedAction" {
                    // The phone says yes even when its app then loses the press: only a change proves it.
                    let until = Instant::now() + PRESSED;
                    while self.state().notifications.get(key).cloned() == before {
                        if Instant::now() > until {
                            return Err("the phone did not press the button".into());
                        }
                        std::thread::sleep(Duration::from_millis(50));
                    }
                }
            }
            "player.play" | "player.pause" | "player.next" | "player.previous" => {
                let command = name.strip_prefix("player.").unwrap_or_default();
                self.play(command, value.as_str().ok_or("the player is missing")?)?;
            }
            "messages.open" => {
                self.state().open = value.as_i64();
                self.publish("messaging");
            }
            "messages.send" => self.send_message(value)?,
            "messages.read" => {
                let id = value.as_i64().ok_or("the conversation is missing")?;
                let set = Set::default().with("requestType", 3i32).with("threadId", id).with("timestamp", now_ms());
                self.ask("/chat/v1", "messaging", true, set.with("configuration", messages_configuration(Set::default())))?;
            }
            // 0 silent, 1 vibrate, 2 ring.
            "status.ringer" => self.status_command(3, value)?,
            "status.doNotDisturb" => self.status_command(2, value)?,
            "phone.ring" => {
                let on = value.as_bool().unwrap_or(true);
                let reply = self.resource(7, "/ringmyphone", 2, &proto::Message::default().number(1, if on { 1 } else { 2 }))?;
                if reply.get_number(1) != 1 {
                    return Err("the phone could not do it".into());
                }
            }
            "photos.open" => {
                let id = value.as_i64().ok_or("the photo is missing")?;
                let path = self.photo(id)?;
                std::process::Command::new("xdg-open").arg(path).spawn()?;
            }
            "photos.save" => {
                let path = self.photo(value.as_i64().ok_or("the photo is missing")?)?;
                files::keep(&path)?;
            }
            "photos.delete" => self.delete_photo(value.as_i64().ok_or("the photo is missing")?)?,
            "files.send" => {
                let paths: Vec<PathBuf> = match value {
                    Json::String(path) => vec![path.into()],
                    paths => paths.as_array().into_iter().flatten().filter_map(|path| path.as_str().map(Into::into)).collect(),
                };
                self.send_files(&paths)?;
            }
            "screen.open" => self.open_screen(value.as_str().unwrap_or_default())?,
            "screen.close" => self.close_screen(),
            "screen.keyboard" => self.phone_keyboard()?,
            "storage.open" => self.open_storage()?,
            "files.cancel" => self.lines.cancel(),
            "settings.set" => {
                let name = given("name")?;
                self.settings.set(name, value["on"].as_bool().ok_or("the value is missing")?)?;
                self.hub.set("settings", self.settings.json());
                if name == "clipboard" && self.link.present() {
                    self.share_clipboard()?;
                }
            }
            "sync" => self.link.reach().and_then(|()| self.meet())?,
            _ => return Err(format!("unknown command: {name}").into()),
        }
        Ok(())
    }

    fn status_command(&self, kind: i32, value: &Json) -> Outcome {
        let value = value.as_i64().or_else(|| value.as_str()?.parse().ok()).ok_or("the value is missing")?;
        let set = Set::default().with("deviceStatusCommandType", kind).with("deviceStatusCommandValue", i32::try_from(value)?);
        self.ask("/command/devicestatus", "deviceStatusCommand", true, set).map(|_| ())
    }

    fn send_message(&self, value: &Json) -> Outcome {
        let body = value["text"].as_str().filter(|text| !text.trim().is_empty()).ok_or("the message is empty")?;
        let thread = value["thread"].as_i64();
        let mut to: Vec<String> = value["to"].as_array().into_iter().flatten().filter_map(|to| to.as_str().map(str::to_owned)).collect();
        let line = {
            let state = self.state();
            if let (true, Some(thread)) = (to.is_empty(), thread) {
                to = members(&state.tables, thread);
            }
            let last = state.tables.rows("sms").filter(|(_, row)| Some(long(row, "threadIds")) == thread).last();
            let last = last.and_then(|(_, row)| row.get("subscriptionIds")?.as_i64()).filter(|line| *line >= 0);
            let default = || state.tables.rows("lines").find(|(_, row)| row.get("isDefaultSmsSubscriptions") == Some(&json!(true))).map(|(id, _)| id);
            last.or_else(default).unwrap_or(-1)
        };
        if to.is_empty() {
            return Err("nobody to write to".into());
        }
        let id = now_ms();
        let mut set = Set::default()
            .with("requestType", 2i32)
            .with("id", id)
            .with("tempId", id.to_string())
            .with("subscriptionId", i32::try_from(line)?);
        if let Some(thread) = thread {
            set.put("threadId", thread);
        }
        let set = set.with("recipients", to).with("body", body).with("configuration", messages_configuration(Set::default()));
        let reply = self.ask("/chat/v1", "messaging", true, set)?;
        match reply.number("sendMessageFailureReason").unwrap_or(0) {
            0 => Ok(()),
            1 => Err("the phone is in airplane mode".into()),
            2 => Err("the phone has no SIM card".into()),
            16 | 17 => Err("the phone has no network".into()),
            _ => Err("the message was not sent".into()),
        }
    }

    /// Deletes a photo on the phone, for good.
    fn delete_photo(&self, id: i64) -> Outcome {
        let checksum = self.state().tables.checksum("photos", id).ok_or("the photo is not known")?;
        let set = Set::default().with("requestType", 0i32).with("mediaIds", vec![id]).with("checksums", vec![checksum]);
        let reply = self.ask("/media/v1", "photos", true, set)?;
        // The phone names what it deleted; anything else is still there.
        if !matches!(reply.get("mediaSuccessfullyDeletedIds"), Some(Item::Longs(ids)) if ids.contains(&id)) {
            return Err("the phone did not delete the photo".into());
        }
        self.state().tables.forget("photos", id);
        self.publish("mediaInfo");
        Ok(())
    }

    /// Fetches a photo in full; returns its file.
    fn photo(&self, id: i64) -> Outcome<PathBuf> {
        let name = {
            let state = self.state();
            let row = state.tables.row("photos", id).ok_or("the photo is not known")?;
            // The phone's name for it, kept inside the folder.
            text(row, "mediaNames").replace('/', "_")
        };
        let dir = self.cache.join("full").join(id.to_string());
        let path = dir.join(if name.is_empty() || name.starts_with('.') { "photo".to_owned() } else { name });
        if path.exists() {
            return Ok(path);
        }
        let reply = self.ask("/media/v1", "photos", false, Set::default().with("mediaIds", vec![id]))?;
        let bytes = reply.bytes("content").filter(|bytes| !bytes.is_empty()).ok_or("the phone did not send the photo")?;
        std::fs::create_dir_all(&dir)?;
        std::fs::write(&path, bytes)?;
        Ok(path)
    }
}

fn messages_configuration(set: Set) -> Set {
    set.with("MessagingSync", true)
        .with("MessagingMassText", true)
        .with("MessagingSend", true)
        .with("MessagingRcsReceive", false)
        .with("MessagingRcsSend", false)
}

/// The names in a set and how much each holds, without what they hold: traces must not tell secrets.
fn shape(set: &Set) -> String {
    let parts: Vec<String> = set
        .iter()
        .map(|(name, value)| match value {
            Item::Set(inner) => format!("{name}{}", shape(inner)),
            Item::Text(text) => format!("{name}:text{}", text.len()),
            Item::Ints(values) => format!("{name}:{}ints", values.len()),
            Item::Longs(values) => format!("{name}:{}longs", values.len()),
            Item::Bools(values) => format!("{name}:{}flags", values.len()),
            Item::Texts(values) => format!("{name}:{}texts", values.len()),
            Item::Sets(values) => format!("{name}:{}sets", values.len()),
            Item::Bytes(values) => format!("{name}:{}bytes", values.len()),
            Item::Id(_) => format!("{name}:id"),
            value => format!("{name}={value:?}"),
        })
        .collect();
    format!("{{{}}}", parts.join(", "))
}

/// A feature's request, with what every one of them says.
fn asked(content: &str, by_user: bool, set: Set) -> Set {
    let mut request = Set::default().with("correlationVector", hex(8)).with("contentType", content);
    for (name, value) in set.iter() {
        request.put(name, value.clone());
    }
    request.with("isuserinitiated", by_user).with("ignoreResponse", false).with("transportType", 0i32)
}

/// The state in a piece of news, under the names the other messages use.
fn status_news(state: &proto::Message) -> Set {
    let number = |id| state.get_number(id) as i32;
    Set::default()
        .with("batteryPercent", number(1))
        .with("batteryCharging", number(2) != 0)
        .with("batteryPowersave", number(3) != 0)
        .with("bluetoothState", number(4))
        .with("doNotDisturbStatus", number(5))
        .with("networkOperator", state.get_text(6).unwrap_or_default())
        .with("networkSignalStrength", number(7))
        .with("networkSignalStrengthMax", number(8))
        .with("mobileDataStatus", number(9))
        .with("ringerMode", number(10))
        .with("wifiSignalLevel", number(11))
        .with("wifiState", number(12) != 0)
        .with("airplaneMode", number(15) != 0)
}

fn notification(tables: &Tables, item: &Json) -> Json {
    let app = tables.rows("apps").find(|(_, row)| row.get("appPackageNames") == Some(&item["packageName"]));
    let long_text = item["bigText"].as_str().filter(|text| !text.is_empty());
    let actions: Vec<Json> = item["notificationActions"]
        .as_array()
        .into_iter()
        .flatten()
        .map(|action| json!({ "name": action["actionName"], "reply": action["isActionInlineReply"], "index": action["actionIndex"] }))
        .collect();
    json!({
        "key": item["key"],
        "app": item["appName"],
        "package": item["packageName"],
        "image": app.and_then(|(_, row)| row.get("image")),
        "title": item["title"],
        "text": long_text.map_or_else(|| item["text"].clone(), |text| json!(text)),
        "time": item["timestamp"].as_i64().filter(|time| *time > 0).or(item["postTime"].as_i64()),
        "actions": actions,
    })
}

/// Who a number belongs to: the contact's name and picture.
fn people(tables: &Tables) -> HashMap<String, (String, Json)> {
    tables
        .rows("numbers")
        .filter_map(|(_, row)| {
            let contact = tables.row("contacts", long(row, "contactIds"))?;
            let person = (text(contact, "displayNames").to_owned(), contact.get("image").cloned().unwrap_or_default());
            Some((number_key(text(row, "phoneNumbers")), person))
        })
        .collect()
}

fn contacts(tables: &Tables) -> Json {
    let mut numbers: HashMap<i64, Vec<&str>> = HashMap::new();
    for (_, row) in tables.rows("numbers") {
        numbers.entry(long(row, "contactIds")).or_default().push(text(row, "phoneNumbers"));
    }
    let mut list: Vec<Json> = tables
        .rows("contacts")
        .filter_map(|(id, row)| {
            Some(json!({ "id": id, "name": text(row, "displayNames"), "image": row.get("image"), "numbers": numbers.get(&id)? }))
        })
        .collect();
    list.sort_by_key(|contact| contact["name"].as_str().unwrap_or_default().to_lowercase());
    json!(list)
}

fn calls(tables: &Tables) -> Json {
    let people = people(tables);
    let mut list: Vec<Json> = tables
        .rows("calls")
        .map(|(id, row)| {
            let number = text(row, "callLogsPhoneNumbers");
            let person = people.get(&number_key(number));
            let kind = match long(row, "callLogsType") {
                1 | 7 => "incoming",
                2 => "outgoing",
                3 => "missed",
                4 => "voicemail",
                5 | 6 => "refused",
                _ => "unknown",
            };
            json!({
                "id": id, "number": number, "name": person.map(|(name, _)| name), "image": person.map(|(_, image)| image),
                "kind": kind, "time": long(row, "callLogsDate"), "seconds": long(row, "callLogsDuration"),
            })
        })
        .collect();
    list.sort_by_key(|call| std::cmp::Reverse(call["time"].as_i64()));
    list.truncate(CALLS);
    json!(list)
}

/// The numbers in a conversation.
fn members(tables: &Tables, thread: i64) -> Vec<String> {
    let Some(row) = tables.row("conversations", thread) else { return Vec::new() };
    let ids = text(row, "recipientIds").split_whitespace().filter_map(|id| id.parse().ok());
    ids.filter_map(|id| Some(text(tables.row("addresses", id)?, "addresses").to_owned())).collect()
}

/// A message as the interface shows it.
fn message(tables: &Tables, mms: bool, id: i64, row: &Map<String, Json>) -> Json {
    let mut body = text(row, "bodies").to_owned();
    let mut images = Vec::new();
    if mms {
        for (_, part) in tables.rows("parts").filter(|(_, part)| long(part, "messageIds") == id) {
            let kind = text(part, "contentTypes");
            if kind == "text/plain" {
                body.push_str(text(part, "texts"));
            } else if kind.starts_with("image/") {
                images.push(part.get("image").cloned().unwrap_or_default());
            }
        }
    }
    let kind = long(row, if mms { "messageBoxTypes" } else { "messageTypes" });
    json!({
        "id": format!("{}{id}", if mms { "m" } else { "s" }),
        "thread": long(row, "threadIds"), "text": body, "images": images, "time": long(row, "dates"),
        "mine": kind != 1, "failed": kind == 5, "read": row.get("readFlags").is_none_or(|read| read == &json!(true) || read == &json!(1)),
        "from": row.get("fromAddresses"),
    })
}

fn messages(tables: &Tables) -> impl Iterator<Item = (bool, i64, &Map<String, Json>)> {
    let sms = tables.rows("sms").map(|(id, row)| (false, id, row));
    // Type 3 is a draft.
    let mms = tables.rows("mms").map(|(id, row)| (true, id, row)).filter(|(_, _, row)| long(row, "messageBoxTypes") != 3);
    sms.filter(|(_, _, row)| long(row, "messageTypes") != 3).chain(mms)
}

fn conversations(tables: &Tables) -> Json {
    let people = people(tables);
    let mut last: HashMap<i64, (i64, bool, i64)> = HashMap::new();
    let mut unread: HashMap<i64, usize> = HashMap::new();
    for (mms, id, row) in messages(tables) {
        let (thread, time) = (long(row, "threadIds"), long(row, "dates"));
        let newest = last.entry(thread).or_insert((time, mms, id));
        if time >= newest.0 {
            *newest = (time, mms, id);
        }
        let shown = message(tables, mms, id, row);
        if shown["mine"] == false && shown["read"] == false {
            *unread.entry(thread).or_default() += 1;
        }
    }
    let mut list: Vec<Json> = last
        .into_iter()
        .filter_map(|(thread, (time, mms, id))| {
            let last = message(tables, mms, id, tables.row(if mms { "mms" } else { "sms" }, id)?);
            let numbers = members(tables, thread);
            let names: Vec<&str> = numbers.iter().map(|number| people.get(&number_key(number)).map_or(number.as_str(), |(name, _)| name)).collect();
            let image = match &numbers[..] {
                [number] => people.get(&number_key(number)).map(|(_, image)| image.clone()),
                _ => None,
            };
            Some(json!({
                "id": thread, "name": names.join(", "), "numbers": numbers, "image": image, "time": time,
                "text": last["text"], "mine": last["mine"], "unread": unread.get(&thread).copied().unwrap_or(0),
            }))
        })
        .collect();
    list.sort_by_key(|conversation| std::cmp::Reverse(conversation["time"].as_i64()));
    json!(list)
}

fn thread(tables: &Tables, id: i64) -> Json {
    let mut list: Vec<Json> =
        messages(tables).filter(|(_, _, row)| long(row, "threadIds") == id).map(|(mms, id, row)| message(tables, mms, id, row)).collect();
    list.sort_by_key(|message| message["time"].as_i64());
    let start = list.len().saturating_sub(THREAD);
    json!({ "id": id, "messages": list.split_off(start) })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_number_is_the_same_in_both_notations() {
        assert_eq!(number_key("+33 6 12 34 56 78"), number_key("0612345678"));
        assert_ne!(number_key("36179"), number_key("36180"));
        assert_eq!(number_key("INFO"), "info");
    }

    #[test]
    fn an_installation_keeps_its_id() {
        let id = installation("device");
        assert_eq!(id, installation("device"));
        assert_eq!(id.split('-').map(str::len).collect::<Vec<_>>(), [8, 4, 4, 4, 12]);
    }

    #[test]
    fn a_conversation_has_its_contacts_name_and_unread_count() {
        let mut tables = Tables::new(std::env::temp_dir().join("my-phone-test-none"));
        let batch = |sets: &[(&str, Set)]| sets.iter().fold(Set::default(), |all, (name, set)| all.with(name, set.clone()));
        let one = |text: &str| vec![text.to_owned()];
        tables.delivered("contactsV2", &batch(&[
            ("contacts", Set::default().with("contactIds", vec![9i64]).with("displayNames", one("Zoé"))),
            ("phoneNumbers", Set::default().with("phoneNumberIds", vec![1i64]).with("contactIds", vec![9i64]).with("phoneNumbers", one("+33612345678"))),
        ]));
        let messages = Set::default()
            .with("messageIds", vec![1i64, 2])
            .with("threadIds", vec![5i64, 5])
            .with("dates", vec![100i64, 200])
            .with("bodies", vec!["old".to_owned(), "new".into()])
            .with("messageTypes", vec![2i32, 1])
            .with("readFlags", vec![true, false]);
        tables.delivered("messaging", &batch(&[
            ("smsMessages", messages),
            ("conversations", Set::default().with("ids", vec![5i64]).with("recipientIds", one("3"))),
            ("canonicalAddresses", Set::default().with("ids", one("3")).with("addresses", one("0612345678"))),
        ]));
        let list = conversations(&tables);
        assert_eq!((&list[0]["name"], &list[0]["text"], &list[0]["unread"]), (&json!("Zoé"), &json!("new"), &json!(1)));
        assert_eq!(thread(&tables, 5)["messages"][0]["mine"], true);
    }
}
