//! The phone's calls on this computer, through the telephony service of the sound system. Its hands-free
//! part has to be on; without it calls stay on the phone.

use std::collections::HashMap;
use std::process::Command;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde_json::{Value as Json, json};
use zbus::blocking::{Connection, Proxy};
use zbus::zvariant::{OwnedObjectPath, OwnedValue};

use crate::Outcome;
use crate::hub::Hub;

const SERVICE: &str = "org.pipewire.Telephony";
const ROOT: &str = "/org/pipewire/Telephony";
const PHONE: &str = "org.pipewire.Telephony.AudioGateway1";
/// The way of the calls' sound.
const SOUND: &str = "org.pipewire.Telephony.AudioGatewayTransport1";
const CALL: &str = "org.pipewire.Telephony.Call1";
const OBJECTS: &str = "org.freedesktop.DBus.ObjectManager";

/// How often calls are looked at: a ringing phone must show at once, an absent one costs nothing.
const PACE: Duration = Duration::from_millis(700);
const REST: Duration = Duration::from_secs(5);

type Objects = HashMap<OwnedObjectPath, HashMap<String, HashMap<String, OwnedValue>>>;

pub struct Calls {
    bus: Connection,
    hub: Arc<Hub>,
    /// The sound of the calls under way was given back to the phone.
    away: AtomicBool,
}

/// The sound system's name for the phone with this address.
fn card(address: &str) -> String {
    format!("bluez_card.{}", address.replace(':', "_"))
}

/// Remembers when each call was first active, and writes it in the call.
fn timed(calls: &mut [Json], since: &mut HashMap<String, u64>, now: u64) {
    since.retain(|id, _| calls.iter().any(|call| call["id"] == **id));
    for call in calls {
        let id = call["id"].as_str().unwrap_or_default().to_owned();
        if call["state"] == "active" {
            since.entry(id.clone()).or_insert(now);
        }
        call["since"] = json!(since.get(&id));
    }
}

fn known(state: &str) -> &'static str {
    match state {
        "incoming" | "waiting" => "incoming",
        "dialing" | "alerting" => "outgoing",
        "active" => "active",
        "held" => "held",
        _ => "over",
    }
}

/// The calls among a phone's objects, the one to answer first.
fn calls_of(objects: &Objects) -> Vec<Json> {
    let mut calls: Vec<Json> = objects
        .iter()
        .filter_map(|(path, interfaces)| {
            let call = interfaces.get(CALL)?;
            let text = |name: &str| call.get(name).and_then(|value| <&str>::try_from(value).ok()).unwrap_or_default();
            let state = known(text("State"));
            (state != "over").then(|| json!({ "id": path.as_str(), "state": state, "number": text("LineIdentification"), "name": text("Name") }))
        })
        .collect();
    let rank = |call: &Json| ["incoming", "outgoing", "active", "held"].iter().position(|state| call["state"] == *state);
    calls.sort_by(|a, b| rank(a).cmp(&rank(b)).then_with(|| a["id"].as_str().cmp(&b["id"].as_str())));
    calls
}

impl Calls {
    pub fn new(hub: Arc<Hub>) -> Outcome<Self> {
        Ok(Self { bus: Connection::session()?, hub, away: AtomicBool::new(false) })
    }

    fn objects(&self, path: &str) -> Outcome<Objects> {
        Ok(Proxy::new(&self.bus, SERVICE, path, OBJECTS)?.call("GetManagedObjects", &())?)
    }

    /// The phone that can call through this computer, and whether its sound is here.
    fn phone_and_sound(&self) -> Outcome<Option<(OwnedObjectPath, bool)>> {
        let objects = self.objects(ROOT)?;
        let phone = objects.into_iter().filter(|(_, interfaces)| interfaces.contains_key(PHONE)).min_by(|(a, _), (b, _)| a.as_str().cmp(b.as_str()));
        Ok(phone.map(|(path, interfaces)| {
            let state = interfaces.get(SOUND).and_then(|sound| sound.get("State")).and_then(|state| <&str>::try_from(state).ok());
            (path, state == Some("active"))
        }))
    }

    fn phone(&self) -> Outcome<Option<OwnedObjectPath>> {
        Ok(self.phone_and_sound()?.map(|(path, _)| path))
    }

    fn look(&self) -> Outcome<Option<(Vec<Json>, bool)>> {
        let Some((phone, here)) = self.phone_and_sound()? else { return Ok(None) };
        let calls = calls_of(&self.objects(&phone)?);
        // Only for these calls: the next one is heard here again.
        if calls.is_empty() && self.away.load(Ordering::Relaxed) {
            Proxy::new(&self.bus, SERVICE, &phone, SOUND)?.set_property("RejectSCO", false)?;
            self.away.store(false, Ordering::Relaxed);
        }
        Ok(Some((calls, here)))
    }

    /// Moves the sound of the calls under way to this computer, or back to the phone.
    fn move_sound(&self, phone: &OwnedObjectPath, here: bool) -> Outcome {
        let sound = Proxy::new(&self.bus, SERVICE, phone, SOUND)?;
        sound.set_property("RejectSCO", !here)?;
        self.away.store(!here, Ordering::Relaxed);
        if here {
            sound.call_method("Activate", &())?;
            return Ok(());
        }
        // Nothing closes the way itself: it closes when the sound system lets go of the phone for a moment.
        let address: String = Proxy::new(&self.bus, SERVICE, phone, PHONE)?.get_property("Address")?;
        let profile = |name: &str| -> Outcome {
            let done = Command::new("pactl").args(["set-card-profile", &card(&address), name]).status()?;
            done.success().then_some(()).ok_or_else(|| "the sound did not move".into())
        };
        let closed = profile("off");
        std::thread::sleep(Duration::from_millis(400));
        profile("audio-gateway")?;
        closed
    }

    /// Publishes the calls as they come and go.
    pub fn follow(&self) {
        let mut since = HashMap::new();
        loop {
            let found = self.look().ok().flatten();
            let available = found.is_some();
            let (mut calls, here) = found.unwrap_or_default();
            let now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_millis() as u64;
            timed(&mut calls, &mut since, now);
            self.hub.set("telephony", json!({ "available": available, "calls": calls, "here": here }));
            std::thread::sleep(if available { PACE } else { REST });
        }
    }

    pub fn command(&self, name: &str, value: &Json) -> Outcome {
        let phone = self.phone().ok().flatten().ok_or("calls are not set up on this computer")?;
        let text = value.as_str().unwrap_or_default();
        let on_phone = Proxy::new(&self.bus, SERVICE, &phone, PHONE)?;
        let call = || -> Outcome<Proxy<'_>> {
            // Only a call of this phone: the interface must not reach anything else.
            let path = self.objects(&phone)?.into_keys().find(|path| path.as_str() == text).ok_or("the call is over")?;
            Ok(Proxy::new(&self.bus, SERVICE, path, CALL)?)
        };
        match name {
            "call.dial" => {
                let number: String = text.chars().filter(|sign| sign.is_ascii_digit() || "+*#".contains(*sign)).collect();
                if number.is_empty() {
                    return Err("the number is missing".into());
                }
                on_phone.call_method("Dial", &(number,))?;
            }
            "call.answer" => {
                call()?.call_method("Answer", &())?;
            }
            "call.hangup" => {
                call()?.call_method("Hangup", &())?;
            }
            "call.sound" => self.move_sound(&phone, value.as_bool().ok_or("here or not is missing")?)?,
            "call.tones" => {
                on_phone.call_method("SendTones", &(text,))?;
            }
            _ => return Err(format!("unknown command {name}").into()),
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use zbus::zvariant::Value;

    use super::*;

    #[test]
    fn a_ringing_call_comes_first_and_a_finished_one_not_at_all() {
        let call = |path: &str, state: &str| {
            let text = |text: &str| Value::from(text.to_owned()).try_to_owned().unwrap();
            let properties = HashMap::from([("State".into(), text(state)), ("LineIdentification".into(), text("+3200"))]);
            (OwnedObjectPath::try_from(path.to_owned()).unwrap(), HashMap::from([(CALL.to_owned(), properties)]))
        };
        let calls = calls_of(&Objects::from([call("/a", "active"), call("/b", "waiting"), call("/c", "disconnected")]));
        let seen: Vec<_> = calls.iter().map(|call| (call["id"].as_str().unwrap(), call["state"].as_str().unwrap())).collect();
        assert_eq!(seen, [("/b", "incoming"), ("/a", "active")]);
        assert_eq!(calls[0]["number"], "+3200");
    }

    #[test]
    fn a_call_is_timed_from_its_answer_and_forgotten_after() {
        let mut since = HashMap::new();
        let mut at = |state: &str, now: u64| {
            let mut calls = [json!({ "id": "/a", "state": state })];
            timed(&mut calls, &mut since, now);
            calls[0]["since"].clone()
        };
        assert_eq!((at("incoming", 1), at("active", 5), at("held", 9)), (Json::Null, json!(5), json!(5)));
        timed(&mut [], &mut since, 10);
        assert!(since.is_empty());
    }

    #[test]
    fn a_card_is_named_after_the_address() {
        assert_eq!(card("7C:F0:00:11:22:33"), "bluez_card.7C_F0_00_11_22_33");
    }
}
