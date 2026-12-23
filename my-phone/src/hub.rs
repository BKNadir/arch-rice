//! What the daemon knows, by topic, and the clients that follow it.

use std::collections::BTreeMap;
use std::sync::mpsc::{Receiver, SyncSender, sync_channel};
use std::sync::{Mutex, MutexGuard, PoisonError};

use serde_json::{Value, json};

/// Lines a client may leave unread before it is dropped.
const BACKLOG: usize = 256;

#[derive(Default)]
struct Inner {
    topics: BTreeMap<String, Value>,
    followers: Vec<SyncSender<String>>,
}

#[derive(Default)]
pub struct Hub(Mutex<Inner>);

impl Hub {
    fn inner(&self) -> MutexGuard<'_, Inner> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    pub fn get(&self, topic: &str) -> Value {
        self.inner().topics.get(topic).cloned().unwrap_or_default()
    }

    /// Replaces a topic, and tells the followers when it changed.
    pub fn set(&self, topic: &str, value: Value) {
        let mut inner = self.inner();
        if inner.topics.get(topic) == Some(&value) {
            return;
        }
        let line = json!({ "topic": topic, "value": value }).to_string();
        inner.topics.insert(topic.to_owned(), value);
        inner.followers.retain(|follower| follower.try_send(line.clone()).is_ok());
    }

    /// A new follower: its first line is the whole state, then one line per changed topic.
    pub fn follow(&self) -> (SyncSender<String>, Receiver<String>) {
        let (sender, receiver) = sync_channel(BACKLOG);
        let mut inner = self.inner();
        let _ = sender.try_send(json!({ "state": inner.topics }).to_string());
        inner.followers.push(sender.clone());
        (sender, receiver)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_follower_gets_the_state_then_only_real_changes() {
        let hub = Hub::default();
        hub.set("battery", json!(80));
        let (_sender, lines) = hub.follow();
        hub.set("battery", json!(80));
        hub.set("battery", json!(79));
        let seen: Vec<Value> = lines.try_iter().map(|line| serde_json::from_str(&line).unwrap()).collect();
        assert_eq!(seen, [json!({ "state": { "battery": 80 } }), json!({ "topic": "battery", "value": 79 })]);
    }

    #[test]
    fn a_client_that_stops_reading_is_dropped() {
        let hub = Hub::default();
        let (_sender, _lines) = hub.follow();
        for n in 0..=BACKLOG {
            hub.set("n", json!(n));
        }
        assert!(hub.inner().followers.is_empty());
    }
}
