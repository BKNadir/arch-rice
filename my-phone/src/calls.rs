//! The phone's calls on this computer, through the telephony service of the sound system. Its hands-free
//! part has to be on; without it calls stay on the phone.

use std::collections::HashMap;
use std::sync::Arc;
use std::time::Duration;

use serde_json::{Value as Json, json};
use zbus::blocking::{Connection, Proxy};
use zbus::zvariant::{OwnedObjectPath, OwnedValue};

use crate::Outcome;
use crate::hub::Hub;

const SERVICE: &str = "org.pipewire.Telephony";
const ROOT: &str = "/org/pipewire/Telephony";
const PHONE: &str = "org.pipewire.Telephony.AudioGateway1";
const CALL: &str = "org.pipewire.Telephony.Call1";
const OBJECTS: &str = "org.freedesktop.DBus.ObjectManager";

/// How often calls are looked at: a ringing phone must show at once, an absent one costs nothing.
const PACE: Duration = Duration::from_millis(700);
const REST: Duration = Duration::from_secs(5);

type Objects = HashMap<OwnedObjectPath, HashMap<String, HashMap<String, OwnedValue>>>;

pub struct Calls {
    bus: Connection,
    hub: Arc<Hub>,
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
        Ok(Self { bus: Connection::session()?, hub })
    }

    fn objects(&self, path: &str) -> Outcome<Objects> {
        Ok(Proxy::new(&self.bus, SERVICE, path, OBJECTS)?.call("GetManagedObjects", &())?)
    }

    /// The phone that can call through this computer.
    fn phone(&self) -> Outcome<Option<OwnedObjectPath>> {
        let objects = self.objects(ROOT)?;
        Ok(objects.into_iter().filter(|(_, interfaces)| interfaces.contains_key(PHONE)).map(|(path, _)| path).min_by(|a, b| a.as_str().cmp(b.as_str())))
    }

    fn look(&self) -> Outcome<Option<Vec<Json>>> {
        let Some(phone) = self.phone()? else { return Ok(None) };
        Ok(Some(calls_of(&self.objects(&phone)?)))
    }

    /// Publishes the calls as they come and go.
    pub fn follow(&self) {
        loop {
            let calls = self.look().ok().flatten();
            let available = calls.is_some();
            self.hub.set("telephony", json!({ "available": available, "calls": calls.unwrap_or_default() }));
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
}
