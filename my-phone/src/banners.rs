//! The phone's notifications as banners of this desktop, through the session's notification service.

use std::collections::HashMap;
use std::sync::{Mutex, MutexGuard, PoisonError};

use serde_json::Value as Json;
use zbus::blocking::{Connection, MessageIterator, Proxy};
use zbus::zvariant::Value;
use zbus::{MatchRule, message::Type};

use crate::Outcome;

const SERVICE: &str = "org.freedesktop.Notifications";
const PATH: &str = "/org/freedesktop/Notifications";

pub struct Banners {
    bus: Connection,
    /// The banner on show for each of the phone's notifications.
    shown: Mutex<HashMap<String, Banner>>,
}

struct Banner {
    id: u32,
    /// The number of the action that takes an answer.
    reply: Option<i64>,
}

/// The service reads the body as markup.
fn escaped(text: &str) -> String {
    text.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;")
}

/// Whether the phone itself would draw the eye to this notification.
pub fn deserves(item: &Json, known: bool) -> bool {
    let flags = item["flags"].as_i64().unwrap_or(0);
    let (once, summary, ongoing) = (flags & 0x8 != 0, flags & 0x200 != 0, flags & 0x2 != 0);
    let quiet = item["importance"].as_i64().is_some_and(|importance| importance < 3);
    // Class 2 is a media player.
    !(summary || ongoing || quiet || (once && known) || item["notificationClass"] == 2)
}

impl Banners {
    pub fn new() -> Outcome<Self> {
        Ok(Self { bus: Connection::session()?, shown: Mutex::default() })
    }

    fn shown(&self) -> MutexGuard<'_, HashMap<String, Banner>> {
        self.shown.lock().unwrap_or_else(PoisonError::into_inner)
    }

    fn service(&self) -> Outcome<Proxy<'_>> {
        Ok(Proxy::new(&self.bus, SERVICE, PATH, SERVICE)?)
    }

    fn takes_answers(&self) -> bool {
        let known: Outcome<Vec<String>> = self.service().and_then(|service| Ok(service.call("GetCapabilities", &())?));
        known.is_ok_and(|known| known.iter().any(|name| name == "inline-reply"))
    }

    /// Shows a notification as the hub publishes it, in place of its earlier banner.
    pub fn show(&self, item: &Json) -> Outcome {
        let field = |name: &str| item[name].as_str().unwrap_or_default();
        let mut actions = Vec::new();
        for action in item["actions"].as_array().into_iter().flatten().filter(|action| action["reply"] != true) {
            if let (Some(index), Some(name)) = (action["index"].as_i64(), action["name"].as_str()) {
                actions.extend([index.to_string(), name.to_owned()]);
            }
        }
        // Where the service has a field for it, the answer is written in the banner.
        let answer = item["actions"].as_array().into_iter().flatten().find(|action| action["reply"] == true);
        let answer = answer.and_then(|action| Some((action["index"].as_i64()?, action["name"].as_str()?)));
        let answer = answer.filter(|_| self.takes_answers());
        if let Some((_, name)) = answer {
            actions.extend(["inline-reply".to_owned(), name.to_owned()]);
        }
        let mut hints: HashMap<&str, Value<'_>> = HashMap::from([("desktop-entry", Value::from("my-phone"))]);
        if let Some(image) = item["image"].as_str() {
            hints.insert("image-path", Value::from(image));
        }
        let title = if field("title").is_empty() { field("app") } else { field("title") };
        let earlier = self.shown().get(field("key")).map_or(0, |banner| banner.id);
        let arguments = (field("app"), earlier, "", title, escaped(field("text")), actions, hints, -1i32);
        let id: u32 = self.service()?.call("Notify", &arguments)?;
        self.shown().insert(field("key").to_owned(), Banner { id, reply: answer.map(|(index, _)| index) });
        Ok(())
    }

    /// Takes the banner away: the notification is gone from the phone.
    pub fn hide(&self, key: &str) {
        let banner = self.shown().remove(key);
        if let (Some(Banner { id, .. }), Ok(service)) = (banner, self.service()) {
            // It may have left the screen already.
            let _ = service.call_method("CloseNotification", &(id,));
        }
    }

    /// Calls `chosen` with the notification, the action's number and the answer at each press, for ever.
    pub fn listen(&self, chosen: impl Fn(&str, i64, Option<&str>)) -> Outcome {
        let rule = MatchRule::builder().msg_type(Type::Signal).interface(SERVICE)?.path(PATH)?.build();
        for message in MessageIterator::for_match_rule(rule, &self.bus, None)? {
            let message = message?;
            match message.header().member().map(|name| name.as_str()) {
                Some("ActionInvoked") => {
                    let (id, action): (u32, String) = message.body().deserialize()?;
                    let key = self.shown().iter().find(|(_, shown)| shown.id == id).map(|(key, _)| key.clone());
                    if let (Some(key), Ok(index)) = (key, action.parse()) {
                        chosen(&key, index, None);
                    }
                }
                Some("NotificationReplied") => {
                    let (id, answer): (u32, String) = message.body().deserialize()?;
                    let found = self.shown().iter().find(|(_, shown)| shown.id == id).and_then(|(key, shown)| Some((key.clone(), shown.reply?)));
                    if let Some((key, index)) = found.filter(|_| !answer.trim().is_empty()) {
                        chosen(&key, index, Some(&answer));
                    }
                }
                Some("NotificationClosed") => {
                    let (id, _reason): (u32, u32) = message.body().deserialize()?;
                    self.shown().retain(|_, shown| shown.id != id);
                }
                _ => {}
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use serde_json::json;

    use super::*;

    #[test]
    fn only_what_matters_becomes_a_banner() {
        assert!(deserves(&json!({ "importance": 4, "flags": 8 }), false));
        assert!(!deserves(&json!({ "importance": 4, "flags": 8 }), true));
        assert!(!deserves(&json!({ "importance": 2 }), false));
        assert!(!deserves(&json!({ "importance": 4, "flags": 0x200 }), false));
        assert_eq!(escaped("a<b & c"), "a&lt;b &amp; c");
    }
}
