//! The phone as BlueZ sees it: its link, battery and media player, and sharing its connection over
//! Bluetooth (PAN) when the phone allows it.

use std::collections::HashMap;
use std::sync::Arc;
use std::time::Duration;

use serde_json::{Value, json};
use zbus::blocking::{Connection, MessageIterator, Proxy};
use zbus::zvariant::{OwnedObjectPath, OwnedValue};
use zbus::{MatchRule, message::Type};

use crate::Outcome;
use crate::hub::Hub;

const BLUEZ: &str = "org.bluez";
const DEVICE: &str = "org.bluez.Device1";
const BATTERY: &str = "org.bluez.Battery1";
const PLAYER: &str = "org.bluez.MediaPlayer1";
const NETWORK: &str = "org.bluez.Network1";
/// The hands-free gateway service: of the paired devices, only phones offer it.
const PHONE_SERVICE: &str = "0000111f-0000-1000-8000-00805f9b34fb";

type Properties = HashMap<String, OwnedValue>;
type Objects = HashMap<OwnedObjectPath, HashMap<String, Properties>>;

pub struct Phone {
    bus: Connection,
    hub: Arc<Hub>,
}

fn text(properties: &Properties, name: &str) -> Option<String> {
    properties.get(name).and_then(|value| <&str>::try_from(value).ok()).map(str::to_owned)
}

fn flag(properties: &Properties, name: &str) -> bool {
    properties.get(name).and_then(|value| bool::try_from(value).ok()).unwrap_or_default()
}

fn offers_calls(device: &Properties) -> bool {
    device
        .get("UUIDs")
        .and_then(|value| value.try_clone().ok())
        .and_then(|value| Vec::<String>::try_from(value).ok())
        .is_some_and(|services| services.iter().any(|service| service.eq_ignore_ascii_case(PHONE_SERVICE)))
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

fn media(player: &Properties) -> Value {
    let track: Properties = player
        .get("Track")
        .and_then(|value| value.try_clone().ok())
        .and_then(|value| Properties::try_from(value).ok())
        .unwrap_or_default();
    // The phone's stand-in for a missing title is not one.
    let title = text(&track, "Title").filter(|title| !title.is_empty() && title != "Not Provided");
    json!({
        "playing": text(player, "Status").as_deref() == Some("playing"),
        "title": title,
        "artist": text(&track, "Artist"),
        "album": text(&track, "Album"),
        "durationMs": track.get("Duration").and_then(|value| u32::try_from(value).ok()),
    })
}

impl Phone {
    pub fn connect(hub: Arc<Hub>) -> Outcome<Self> {
        Ok(Self { bus: Connection::system()?, hub })
    }

    fn objects(&self) -> Outcome<Objects> {
        let manager = Proxy::new(&self.bus, BLUEZ, "/", "org.freedesktop.DBus.ObjectManager")?;
        Ok(manager.call("GetManagedObjects", &())?)
    }

    /// Reads everything again and publishes it.
    fn refresh(&self) -> Outcome {
        let objects = self.objects()?;
        let Some(path) = pick(&objects) else {
            for topic in ["phone", "battery", "media", "network"] {
                self.hub.set(topic, Value::Null);
            }
            return Ok(());
        };
        let interfaces = &objects[path];
        let device = &interfaces[DEVICE];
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
        self.hub.set("media", player_of(&objects, path).map_or(Value::Null, |(_, player)| media(player)));
        let network = interfaces.get(NETWORK);
        self.hub.set(
            "network",
            network.map_or(Value::Null, |network| {
                json!({ "connected": flag(network, "Connected"), "interface": text(network, "Interface") })
            }),
        );
        Ok(())
    }

    /// Publishes the phone's state, then again after every change; ends only when the bus is lost.
    pub fn follow(&self) -> Outcome {
        let rule = MatchRule::builder().msg_type(Type::Signal).sender(BLUEZ)?.build();
        let changes = MessageIterator::for_match_rule(rule, &self.bus, Some(256))?;
        // BlueZ may be stopped now and start later; its signals then bring the state in.
        if let Err(e) = self.refresh() {
            eprintln!("my-phone: BlueZ does not answer yet: {e}");
        }
        for change in changes {
            change?;
            // Changes come in bursts, and the song's position is one of them; a short wait joins them.
            std::thread::sleep(Duration::from_millis(50));
            if let Err(e) = self.refresh() {
                eprintln!("my-phone: the phone's state was not read: {e}");
            }
        }
        Err("the system bus is gone".into())
    }

    /// Runs one command of the interface.
    pub fn command(&self, name: &str, _value: &Value) -> Outcome {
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
            "phone.connect" => Proxy::new(&self.bus, BLUEZ, phone, DEVICE)?.call_method("Connect", &())?,
            "phone.disconnect" => Proxy::new(&self.bus, BLUEZ, phone, DEVICE)?.call_method("Disconnect", &())?,
            _ => return Err(format!("unknown command {name}").into()),
        };
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use zbus::zvariant::Value as Variant;

    use super::*;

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
