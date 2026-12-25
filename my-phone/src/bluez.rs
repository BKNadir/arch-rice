//! The phone as BlueZ sees it: its link, battery and media player, and sharing its connection over
//! Bluetooth (PAN) when the phone allows it.

use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicU16, Ordering};
use std::sync::mpsc::Sender;
use std::sync::{Arc, Mutex, MutexGuard, OnceLock, PoisonError, TryLockError};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde_json::{Value, json};
use zbus::blocking::{Connection, MessageIterator, Proxy};
use zbus::zvariant::{OwnedObjectPath, OwnedValue};
use zbus::{MatchRule, message::Type};

use crate::Outcome;
use crate::covers::{self, Song};
use crate::hotspot::{self, Network};
use crate::hub::Hub;
use crate::identity::Identity;
use crate::wifi::Wifi;

const BLUEZ: &str = "org.bluez";
const DEVICE: &str = "org.bluez.Device1";
const BATTERY: &str = "org.bluez.Battery1";
const PLAYER: &str = "org.bluez.MediaPlayer1";
const NETWORK: &str = "org.bluez.Network1";
const TRANSPORT: &str = "org.bluez.MediaTransport1";
/// The phone's service that sends its music.
const MUSIC_SERVICE: &str = "0000110a-0000-1000-8000-00805f9b34fb";
/// The hands-free gateway service: of the paired devices, only phones offer it.
const PHONE_SERVICE: &str = "0000111f-0000-1000-8000-00805f9b34fb";

type Properties = HashMap<String, OwnedValue>;
type Objects = HashMap<OwnedObjectPath, HashMap<String, Properties>>;

/// How long the phone's network may take to show up, and then to let this computer in.
const APPEAR: Duration = Duration::from_secs(30);
const JOIN: Duration = Duration::from_secs(40);
/// Why BlueZ says a device left, when it went out of reach.
const OUT_OF_REACH: &str = "org.bluez.Reason.Timeout";
/// How often the phone is called when the daemon starts, and the wait in between.
const ATTEMPTS: usize = 10;
const BETWEEN_ATTEMPTS: Duration = Duration::from_secs(25);
/// How long the phone may take to say it paused its music, once its way out is gone.
const PAUSED: Duration = Duration::from_millis(1500);
/// How long an attempt that is really under way is given to end, before the line is freed.
const UNDER_WAY: Duration = Duration::from_millis(1500);
/// How many times a line that was just freed is tried.
const AFTER_A_CUT: usize = 4;
/// The loudest volume Bluetooth knows.
const LOUDEST: u16 = 127;
/// How often the phone is told a volume it was not ready for, and the wait in between.
const TELLINGS: usize = 8;
const BETWEEN_TELLINGS: Duration = Duration::from_millis(80);
/// What BlueZ says while it believes it is connecting the device already.
const BUSY: &str = "org.bluez.Error.InProgress";

pub struct Phone {
    bus: Connection,
    hub: Arc<Hub>,
    /// The joined hotspot's connection; locked while one is being joined or left.
    joined: Mutex<Option<String>>,
    heard_here: AtomicBool,
    /// The user has connected or disconnected something: the daemon no longer does it by itself.
    chosen: AtomicBool,
    /// The way for the phone's music was cut while it rings.
    hushed: AtomicBool,
    /// Takes what plays, for its cover, when it changes.
    songs: Mutex<(Sender<Song>, Song)>,
    /// The volume the phone should have, and the one telling it.
    volume: AtomicU16,
    telling: Mutex<()>,
    /// The phone is being called back.
    calling: AtomicBool,
    /// The music's way is being closed.
    settling: AtomicBool,
    /// Plays the phone's player with that key again.
    pub resume: OnceLock<Box<dyn Fn(&str) + Send + Sync>>,
}

fn text(properties: &Properties, name: &str) -> Option<String> {
    properties.get(name).and_then(|value| <&str>::try_from(value).ok()).map(str::to_owned)
}

fn flag(properties: &Properties, name: &str) -> bool {
    properties.get(name).and_then(|value| bool::try_from(value).ok()).unwrap_or_default()
}

/// Calls `method`, which connects something of the device. BlueZ sometimes keeps an attempt that never ends, even after
/// Bluetooth was switched off and on, and refuses all the others from then on: only a disconnection makes it forget it.
fn connect(device: &Proxy, method: &str, service: Option<&str>) -> zbus::Result<()> {
    let ask = || match service {
        Some(service) => device.call_method(method, &(service,)).map(drop),
        None => device.call_method(method, &()).map(drop),
    };
    let mut answer = ask();
    if is_busy(&answer) {
        std::thread::sleep(UNDER_WAY);
        answer = ask();
    }
    if is_busy(&answer) {
        eprintln!("my-phone: Bluetooth is stuck on an old attempt: it starts again");
        device.call_method("Disconnect", &())?;
        // The line may take a moment to be free. A phone that does not answer at all is not called again.
        for _ in 0..AFTER_A_CUT {
            answer = ask();
            if !answer.as_ref().is_err_and(|e| !e.to_string().contains("page-timeout")) {
                break;
            }
            std::thread::sleep(Duration::from_secs(1));
        }
        // The disconnection took the calls away too; the phone does not always bring them back.
        if answer.is_ok() && service.is_some_and(|service| service != PHONE_SERVICE) {
            let _ = device.call_method("ConnectProfile", &(PHONE_SERVICE,));
        }
    }
    answer
}

fn is_busy(answer: &zbus::Result<()>) -> bool {
    matches!(answer, Err(zbus::Error::MethodError(name, ..)) if name.as_str() == BUSY)
}

fn offers_calls(device: &Properties) -> bool {
    device
        .get("UUIDs")
        .and_then(|value| value.try_clone().ok())
        .and_then(|value| Vec::<String>::try_from(value).ok())
        .is_some_and(|services| services.iter().any(|service| service.eq_ignore_ascii_case(PHONE_SERVICE)))
}

/// The user keeps the music on the phone. BlueZ remembers it, as a phone that is not trusted: its music service is then
/// submitted to the desktop's Bluetooth agent (bin/bt-agent), which refuses it and accepts the others.
fn stays_away(device: &Properties) -> bool {
    !flag(device, "Trusted")
}

/// The paired phone, the connected one first; the lowest path settles a tie so the choice is stable.
fn pick(objects: &Objects) -> Option<&OwnedObjectPath> {
    objects
        .iter()
        .filter_map(|(path, interfaces)| Some((path, interfaces.get(DEVICE)?)))
        .filter(|(_, device)| flag(device, "Paired") && offers_calls(device))
        .min_by_key(|(path, device)| (!flag(device, "Connected"), path.as_str().to_owned()))
        .map(|(path, _)| path)
}

fn player_of<'a>(objects: &'a Objects, phone: &OwnedObjectPath) -> Option<(&'a OwnedObjectPath, &'a Properties)> {
    let inside = format!("{phone}/");
    objects
        .iter()
        .filter(|(path, _)| path.as_str().starts_with(&inside))
        .find_map(|(path, interfaces)| Some((path, interfaces.get(PLAYER)?)))
}

/// The way the phone's music has to this computer, when there is one.
fn way_of<'a>(objects: &'a Objects, phone: &OwnedObjectPath) -> Option<(&'a OwnedObjectPath, &'a Properties)> {
    let inside = format!("{phone}/");
    objects
        .iter()
        .filter(|(path, _)| path.as_str().starts_with(&inside))
        .find_map(|(path, interfaces)| Some((path, interfaces.get(TRANSPORT)?)))
}

/// The state of that way.
fn way_here(objects: &Objects, phone: &OwnedObjectPath) -> Option<String> {
    way_of(objects, phone).map(|(_, way)| text(way, "State").unwrap_or_default())
}

/// The phone's media volume, 0 to 127, when it shares it.
fn volume_of(way: &Properties) -> Option<u16> {
    way.get("Volume").and_then(|value| u16::try_from(value).ok())
}

/// Tells a volume until it is taken. The phone hears of one change at a time, and asks for the next one when it is
/// ready; BlueZ keeps a volume it could not tell, and then does nothing when given the same: its neighbour is told.
fn tell(volume: u16, mut set: impl FnMut(u16) -> Outcome) -> Outcome {
    let neighbour = if volume == 0 { 1 } else { volume - 1 };
    let mut answer = set(volume);
    for attempt in 1..TELLINGS {
        if answer.is_ok() {
            break;
        }
        std::thread::sleep(BETWEEN_TELLINGS);
        answer = set(if attempt % 2 == 1 { neighbour } else { volume });
    }
    answer
}

/// Whether the phone's music is heard here. An open way is not enough: the phone may prefer its own headset,
/// and the way then stays idle while it plays. Nothing playing tells nothing new.
fn is_heard_here(way: Option<&str>, playing: bool, before: bool) -> bool {
    match way {
        None => false,
        Some("active" | "pending") => true,
        Some(_) => !playing && before,
    }
}

fn track(player: &Properties) -> Properties {
    let track = player.get("Track").and_then(|value| value.try_clone().ok());
    track.and_then(|value| Properties::try_from(value).ok()).unwrap_or_default()
}

fn media(player: &Properties) -> Value {
    let track = track(player);
    // The phone's stand-in for a missing title is not one.
    let title = text(&track, "Title").filter(|title| !title.is_empty() && title != "Not Provided");
    json!({
        "playing": text(player, "Status").as_deref() == Some("playing"),
        "title": title,
        "artist": text(&track, "Artist"),
        "album": text(&track, "Album"),
        // Where the song is, and when that was: it goes on by itself while it plays.
        "positionMs": player.get("Position").and_then(|value| u32::try_from(value).ok()),
        "at": SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_millis() as u64,
        "durationMs": track.get("Duration").and_then(|value| u32::try_from(value).ok()),
    })
}

impl Phone {
    pub fn connect(hub: Arc<Hub>) -> Outcome<Self> {
        hub.set("hotspot", json!({ "state": "off" }));
        let (sender, songs) = std::sync::mpsc::channel();
        let (follower, folder) = (hub.clone(), crate::features::cache_folder()?.join("artwork"));
        std::thread::spawn(move || covers::follow(&songs, &follower, &folder));
        Ok(Self { bus: Connection::system()?, hub, joined: Mutex::new(None), heard_here: AtomicBool::new(false), chosen: AtomicBool::new(false), hushed: AtomicBool::new(false), volume: AtomicU16::new(0), telling: Mutex::new(()), calling: AtomicBool::new(false), settling: AtomicBool::new(false), resume: OnceLock::new(), songs: Mutex::new((sender, Song::default())) })
    }

    fn objects(&self) -> Outcome<Objects> {
        let manager = Proxy::new(&self.bus, BLUEZ, "/", "org.freedesktop.DBus.ObjectManager")?;
        Ok(manager.call("GetManagedObjects", &())?)
    }

    fn tell_song(&self, song: Song) {
        let mut songs = self.songs.lock().unwrap_or_else(PoisonError::into_inner);
        if songs.1 != song {
            songs.1 = song.clone();
            let _ = songs.0.send(song);
        }
    }

    /// Reads everything again and publishes it; tells whether the music came here although it should stay on the phone.
    fn refresh(&self) -> Outcome<bool> {
        let objects = self.objects()?;
        let Some(path) = pick(&objects) else {
            for topic in ["phone", "battery", "media", "network", "sound"] {
                self.hub.set(topic, Value::Null);
            }
            self.tell_song(Song::default());
            return Ok(false);
        };
        let interfaces = &objects[path];
        let device = &interfaces[DEVICE];
        if flag(device, "Connected") {
            self.hub.set("lost", json!(false));
        }
        self.hub.set(
            "phone",
            json!({
                "name": text(device, "Alias"),
                "address": text(device, "Address"),
                "connected": flag(device, "Connected"),
            }),
        );
        let battery = interfaces.get(BATTERY).and_then(|b| b.get("Percentage")).and_then(|v| u8::try_from(v).ok());
        self.hub.set("battery", json!(battery));
        let player = player_of(&objects, path).map(|(_, player)| player).filter(|_| flag(device, "Connected"));
        self.tell_song(match player {
            // BlueZ has no line for what plays while the music stays on the phone.
            _ if flag(device, "Connected") && stays_away(device) => Song { address: text(device, "Address"), away: true, ..Song::default() },
            Some(player) => {
                let track = track(player);
                Song { address: text(device, "Address"), title: text(&track, "Title"), handle: text(&track, "ImgHandle"), away: false }
            }
            None => Song::default(),
        });
        let media = player_of(&objects, path).map_or(Value::Null, |(_, player)| media(player));
        let playing = media["playing"] == json!(true);
        self.hub.set("media", media);
        let here = is_heard_here(way_here(&objects, path).as_deref(), playing, self.heard_here.load(Ordering::Relaxed));
        self.heard_here.store(here, Ordering::Relaxed);
        self.hub.set("sound", json!({ "here": here, "volume": way_of(&objects, path).and_then(|(_, way)| volume_of(way)) }));
        let intruded = stays_away(device) && way_here(&objects, path).is_some();
        let network = interfaces.get(NETWORK);
        self.hub.set(
            "network",
            network.map_or(Value::Null, |network| {
                json!({ "connected": flag(network, "Connected"), "interface": text(network, "Interface") })
            }),
        );
        Ok(intruded)
    }

    /// Reads everything again, and sees to it that the music stays where the user wants it: BlueZ opens everything
    /// when the phone comes back.
    fn look(self: &Arc<Self>) -> Outcome {
        if self.refresh()? && !self.settling.swap(true, Ordering::Relaxed) {
            let phone = self.clone();
            std::thread::spawn(move || {
                eprintln!("my-phone: the music came here by itself: it goes back to the phone");
                let playing = phone.playing();
                if let Err(e) = phone.close_music() {
                    eprintln!("my-phone: it did not go back: {e}");
                }
                std::thread::sleep(PAUSED);
                // Android pauses the music whose way out disappears.
                if let (Some(key), Some(resume)) = (playing, phone.resume.get())
                    && phone.playing().as_ref() != Some(&key)
                {
                    resume(&key);
                }
                phone.settling.store(false, Ordering::Relaxed);
                let _ = phone.refresh();
            });
        }
        Ok(())
    }

    /// The key of the player that plays.
    fn playing(&self) -> Option<String> {
        let players = self.hub.get("players");
        players.as_array()?.iter().find(|player| player["playing"] == json!(true))?["key"].as_str().map(str::to_owned)
    }

    fn close_music(&self) -> Outcome {
        let objects = self.objects()?;
        let phone = pick(&objects).ok_or("no phone is paired")?;
        let closed = Proxy::new(&self.bus, BLUEZ, phone, DEVICE)?.call_method("DisconnectProfile", &(MUSIC_SERVICE,));
        // It may have been closed, or never open: only a way that is still there is a failure.
        if closed.is_err() && way_here(&self.objects()?, phone).is_some() {
            closed?;
        }
        Ok(())
    }

    fn keep_away(&self, phone: &OwnedObjectPath, away: bool) -> Outcome {
        Ok(Proxy::new(&self.bus, BLUEZ, phone, DEVICE)?.set_property("Trusted", !away)?)
    }

    /// Connects the phone: all of it, or its calls alone when its music stays there.
    fn call(&self, phone: &OwnedObjectPath, away: bool) -> Outcome {
        let device = Proxy::new(&self.bus, BLUEZ, phone, DEVICE)?;
        // Its call service may be missing, when the sound system does not run.
        if !away || connect(&device, "ConnectProfile", Some(PHONE_SERVICE)).is_err() {
            connect(&device, "Connect", None)?;
        }
        Ok(())
    }

    /// Publishes the phone's state, then again after every change; ends only when the bus is lost.
    pub fn follow(self: &Arc<Self>) -> Outcome {
        let rule = MatchRule::builder().msg_type(Type::Signal).sender(BLUEZ)?.build();
        let changes = MessageIterator::for_match_rule(rule, &self.bus, Some(256))?;
        // BlueZ may be stopped now and start later; its signals then bring the state in.
        if let Err(e) = self.look() {
            eprintln!("my-phone: BlueZ does not answer yet: {e}");
        }
        for change in changes {
            let change = change?;
            let header = change.header();
            if header.member().is_some_and(|name| name == "Disconnected") && header.interface().is_some_and(|name| name == DEVICE) {
                let (reason, _): (String, String) = change.body().deserialize().unwrap_or_default();
                let left = header.path().map(|path| path.as_str().to_owned());
                let is_phone = self.objects().is_ok_and(|objects| pick(&objects).map(|path| path.as_str()) == left.as_deref());
                if is_phone && reason == OUT_OF_REACH {
                    self.lost();
                }
            }
            // Changes come in bursts, and the song's position is one of them; a short wait joins them.
            std::thread::sleep(Duration::from_millis(50));
            if let Err(e) = self.look() {
                eprintln!("my-phone: the phone's state was not read: {e}");
            }
        }
        Err("the system bus is gone".into())
    }

    /// The phone went out of reach by itself: it is told, and the phone is called until it is back.
    fn lost(self: &Arc<Self>) {
        self.hub.set("lost", json!(true));
        if !self.calling.swap(true, Ordering::Relaxed) {
            let phone = self.clone();
            std::thread::spawn(move || {
                std::thread::sleep(BETWEEN_ATTEMPTS);
                phone.chosen.store(false, Ordering::Relaxed);
                phone.connect_at_start();
                phone.calling.store(false, Ordering::Relaxed);
            });
        }
    }

    /// Connects the phone once the daemon starts, as a headset would do; the phone may be out of reach at first.
    pub fn connect_at_start(&self) {
        for _ in 0..ATTEMPTS {
            if self.chosen.load(Ordering::Relaxed) {
                return;
            }
            let connected = || -> Outcome<bool> {
                let objects = self.objects()?;
                let Some(phone) = pick(&objects) else { return Ok(false) };
                if !flag(&objects[phone][DEVICE], "Connected") {
                    self.call(phone, stays_away(&objects[phone][DEVICE]))?;
                }
                Ok(true)
            };
            if connected().unwrap_or(false) {
                return;
            }
            std::thread::sleep(BETWEEN_ATTEMPTS);
        }
    }

    fn hotspot_state(&self, state: &str, error: Option<String>) {
        self.hub.set("hotspot", json!({ "state": state, "error": error }));
    }

    fn joined(&self) -> Outcome<MutexGuard<'_, Option<String>>> {
        match self.joined.try_lock() {
            Ok(joined) => Ok(joined),
            Err(TryLockError::Poisoned(e)) => Ok(PoisonError::into_inner(e)),
            Err(TryLockError::WouldBlock) => Err("the hotspot is already being changed".into()),
        }
    }

    /// Turns the phone's hotspot on and joins it.
    fn hotspot_on(&self, phone: &str) -> Outcome {
        let mut joined = self.joined()?;
        let wifi = Wifi::connect()?;
        if joined.as_ref().is_some_and(|active| wifi.is_active(active)) {
            return Ok(());
        }
        // The phone refuses to start a hotspot that is on already, without telling its password: it is joined as it is,
        // with what was kept from last time or with what the user typed once for the network named after the phone.
        let join_known = || -> Option<String> {
            if let Some(network) = Network::remembered().filter(|network| wifi.is_near(&network.name)) {
                self.hotspot_state("joining", None);
                if let Ok(active) = wifi.join(&network, JOIN) {
                    return Some(active);
                }
            }
            let name = self.hub.get("phone")["name"].as_str()?.to_owned();
            let network = wifi.is_near(&name).then(|| wifi.saved(&name))??;
            self.hotspot_state("joining", None);
            wifi.join(&network, JOIN).inspect_err(|e| eprintln!("my-phone: the saved network was not joined: {e}")).ok()
        };
        let join = || -> Outcome<String> {
            self.hotspot_state("asking", None);
            if let Some(active) = join_known() {
                return Ok(active);
            }
            self.hotspot_state("asking", None);
            let network = match hotspot::turn_on(&Identity::load()?, phone) {
                Ok(network) => network,
                // It may have started all the same, or a moment ago.
                Err(e) => return join_known().ok_or(e),
            };
            if let Err(e) = network.remember() {
                eprintln!("my-phone: the phone's network was not saved: {e}");
            }
            self.hotspot_state("joining", None);
            wifi.wait_for(&network.name, APPEAR)?;
            wifi.join(&network, JOIN)
        };
        match join() {
            Ok(active) => {
                *joined = Some(active);
                self.hotspot_state("on", None);
                Ok(())
            }
            Err(e) => {
                self.hotspot_state("off", Some(e.to_string()));
                Err(e)
            }
        }
    }

    /// Leaves the hotspot; the phone turns it off by itself once nobody uses it.
    fn hotspot_off(&self) -> Outcome {
        let mut joined = self.joined()?;
        if let Some(active) = joined.take() {
            let wifi = Wifi::connect()?;
            if wifi.is_active(&active) {
                wifi.leave(&active)?;
            }
        }
        self.hotspot_state("off", None);
        Ok(())
    }

    /// Follows the end of the hotspot from outside: the phone left, or another network was chosen.
    pub fn watch_hotspot(&self) {
        loop {
            std::thread::sleep(Duration::from_secs(5));
            let Ok(mut joined) = self.joined() else { continue };
            let Some(active) = joined.as_ref() else { continue };
            if Wifi::connect().is_ok_and(|wifi| !wifi.is_active(active)) {
                *joined = None;
                self.hotspot_state("off", None);
            }
        }
    }

    /// Runs one command of the interface.
    pub fn command(self: &Arc<Self>, name: &str, value: &Value) -> Outcome {
        let media_method = match name {
            "media.play" => Some("Play"),
            "media.pause" => Some("Pause"),
            "media.next" => Some("Next"),
            "media.previous" => Some("Previous"),
            _ => None,
        };
        let objects = self.objects()?;
        let phone = pick(&objects).ok_or("no phone is paired")?;
        if let Some(method) = media_method {
            let (player, _) = player_of(&objects, phone).ok_or("the phone plays nothing")?;
            Proxy::new(&self.bus, BLUEZ, player, PLAYER)?.call_method(method, &())?;
            return Ok(());
        }
        match name {
            "hotspot.on" => return self.hotspot_on(phone),
            "hotspot.off" => return self.hotspot_off(),
            _ => {}
        }
        match name {
            // The phone's media volume follows the one of this computer.
            "sound.volume" => {
                let wanted = value.as_u64().and_then(|value| u16::try_from(value).ok()).filter(|value| *value <= LOUDEST);
                self.volume.store(wanted.ok_or("not a volume")?, Ordering::Relaxed);
                let _one = self.telling.lock().unwrap_or_else(PoisonError::into_inner);
                let (way, _) = way_of(&objects, phone).ok_or("the phone's music is not heard here")?;
                let way = Proxy::new(&self.bus, BLUEZ, way, TRANSPORT)?;
                // The latest one: others may have come while the phone was told the one before.
                return tell(self.volume.load(Ordering::Relaxed), |volume| Ok(way.set_property("Volume", volume)?));
            }
            // A phone that rings to be found must be heard itself, not through this computer.
            "sound.hush" => {
                if way_here(&objects, phone).is_some() {
                    Proxy::new(&self.bus, BLUEZ, phone, DEVICE)?.call_method("DisconnectProfile", &(MUSIC_SERVICE,))?;
                    self.hushed.store(true, Ordering::Relaxed);
                }
                return Ok(());
            }
            "sound.back" => {
                if self.hushed.swap(false, Ordering::Relaxed) {
                    let device = Proxy::new(&self.bus, BLUEZ, phone.clone(), DEVICE)?;
                    // Refused for a few seconds after a cut.
                    std::thread::spawn(move || {
                        for _ in 0..ATTEMPTS {
                            match connect(&device, "ConnectProfile", Some(MUSIC_SERVICE)) {
                                Ok(_) => return,
                                Err(e) => eprintln!("my-phone: the phone's sound does not come back yet: {e}"),
                            }
                            std::thread::sleep(Duration::from_secs(2));
                        }
                    });
                }
                return Ok(());
            }
            _ => {}
        }
        self.chosen.store(true, Ordering::Relaxed);
        match name {
            // Without it the phone plays on its own headset or loudspeaker.
            "sound.here" => {
                self.keep_away(phone, false)?;
                let device = Proxy::new(&self.bus, BLUEZ, phone, DEVICE)?;
                // A way the phone does not use is opened again: that is when the phone chooses it.
                if way_here(&objects, phone).is_some() {
                    device.call_method("DisconnectProfile", &(MUSIC_SERVICE,))?;
                    std::thread::sleep(Duration::from_secs(2));
                }
                connect(&device, "ConnectProfile", Some(MUSIC_SERVICE))?;
                // While nothing plays the way is idle: the choice is shown all the same.
                self.heard_here.store(true, Ordering::Relaxed);
                self.refresh()?;
            }
            // It stays there until it is asked for here: the phone and BlueZ would open the way again by themselves.
            "sound.away" => {
                self.settling.store(true, Ordering::Relaxed);
                let closed = self.keep_away(phone, true).and_then(|()| self.close_music());
                self.settling.store(false, Ordering::Relaxed);
                closed?;
            }
            "phone.connect" => self.call(phone, stays_away(&objects[phone][DEVICE]))?,
            "phone.disconnect" => {
                Proxy::new(&self.bus, BLUEZ, phone, DEVICE)?.call_method("Disconnect", &())?;
            }
            _ => return Err(format!("unknown command {name}").into()),
        };
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use zbus::zvariant::Value as Variant;

    use super::*;

    #[test]
    fn only_an_attempt_under_way_is_a_busy_line() {
        let refusal = |name: &'static str| {
            let call = zbus::Message::method_call("/", "ConnectProfile").unwrap().build(&()).unwrap();
            Err(zbus::Error::MethodError(name.try_into().unwrap(), None, call))
        };
        assert!(is_busy(&refusal("org.bluez.Error.InProgress")));
        assert!(!is_busy(&refusal("org.bluez.Error.Failed")));
        assert!(!is_busy(&Ok(())));
    }

    fn owned(value: Variant<'_>) -> OwnedValue {
        value.try_to_owned().unwrap()
    }

    fn device(connected: bool, service: &str) -> HashMap<String, Properties> {
        let properties = HashMap::from([
            ("Paired".to_owned(), owned(true.into())),
            ("Connected".to_owned(), owned(connected.into())),
            ("UUIDs".to_owned(), owned(vec![service.to_owned()].into())),
        ]);
        HashMap::from([(DEVICE.to_owned(), properties)])
    }

    fn at(path: &str) -> OwnedObjectPath {
        OwnedObjectPath::try_from(path).unwrap()
    }

    #[test]
    fn music_kept_on_the_phones_headset_is_not_heard_here() {
        assert!(!is_heard_here(Some("idle"), true, true));
        assert!(is_heard_here(Some("active"), true, false));
        assert!(is_heard_here(Some("idle"), false, true));
        assert!(!is_heard_here(None, false, true));
    }

    #[test]
    fn the_connected_phone_is_picked_and_a_headset_never_is() {
        let headset = "0000111e-0000-1000-8000-00805f9b34fb";
        let mut objects = Objects::from([(at("/a"), device(true, headset))]);
        assert_eq!(pick(&objects), None);
        objects.insert(at("/b"), device(false, PHONE_SERVICE));
        assert_eq!(pick(&objects), Some(&at("/b")));
        objects.insert(at("/c"), device(true, PHONE_SERVICE));
        assert_eq!(pick(&objects), Some(&at("/c")));
    }

    #[test]
    fn a_way_for_the_music_belongs_to_its_phone() {
        let way = || HashMap::from([(TRANSPORT.to_owned(), Properties::new())]);
        let mut objects = Objects::from([(at("/b/sep1/fd0"), way())]);
        assert_eq!(way_here(&objects, &at("/a")), None);
        objects.insert(at("/a/sep1/fd0"), way());
        assert!(way_here(&objects, &at("/a")).is_some());
    }

    #[test]
    fn a_volume_the_phone_missed_is_told_again() {
        // As BlueZ does: it keeps what it could not tell, and has nothing to do when that comes again.
        let told = |volume: u16, busy: usize| {
            let (mut kept, mut heard, mut calls) = (64, None, 0);
            let answer = tell(volume, |new| {
                calls += 1;
                if new == kept {
                    return Ok(());
                }
                kept = new;
                if calls <= busy {
                    return Err("not ready".into());
                }
                heard = Some(new);
                Ok(())
            });
            (answer.is_ok(), heard)
        };
        assert_eq!(told(100, 0), (true, Some(100)));
        assert_eq!(told(100, 1), (true, Some(99)));
        assert_eq!(told(0, 2), (true, Some(0)));
        assert_eq!(told(100, TELLINGS), (false, None));
    }

    #[test]
    fn the_volume_is_the_one_of_the_way() {
        assert_eq!(volume_of(&Properties::from([("Volume".to_owned(), owned(24u16.into()))])), Some(24));
        assert_eq!(volume_of(&Properties::new()), None);
    }

    #[test]
    fn a_missing_title_is_not_shown() {
        let track = HashMap::from([("Title", Variant::from("Not Provided"))]);
        let player = Properties::from([
            ("Status".to_owned(), owned("paused".into())),
            ("Track".to_owned(), owned(track.into())),
        ]);
        let media = media(&player);
        assert_eq!((&media["title"], &media["playing"]), (&Value::Null, &json!(false)));
    }
}
