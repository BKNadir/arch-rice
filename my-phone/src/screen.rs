//! The phone's screen and apps in a window of this computer.

use std::sync::Arc;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use serde_json::{Value as Json, json};

use crate::Outcome;
use crate::direct::{Direct, Item, Items, Kind, trace};
use crate::features::Features;
use crate::relay::{guid, hex};
use crate::values::Set;

const CONTRACT: u32 = 6;
const PATIENCE: Duration = Duration::from_secs(30);

/// 100 ns steps since 1601, the phone's order of these requests.
fn stamp() -> i64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |now| now.as_nanos() / 100) as i64 + 116_444_736_000_000_000
}

/// The line of the phone's screen, with the channel that starts everything on it.
struct Remote {
    line: Arc<Direct>,
    items: Items,
    launcher: u32,
}

impl Remote {
    fn wait<T>(&self, what: &str, mut read: impl FnMut(u32, Item) -> Outcome<Option<T>>) -> Outcome<T> {
        let until = Instant::now() + PATIENCE;
        loop {
            match self.items.recv_timeout(until.saturating_duration_since(Instant::now())) {
                Ok((0, Item::Closed)) => return Err("the phone closed the direct line".into()),
                Ok((channel, item)) => {
                    if let Some(found) = read(channel, item)? {
                        return Ok(found);
                    }
                }
                Err(_) => return Err(format!("the phone did not {what} in time").into()),
            }
        }
    }

    /// Starts one of the phone's workflows; returns the channel for its messages.
    fn begin(&self, workflow: &str) -> Outcome<u32> {
        let body = json!({ "workflow": workflow, "workflowId": guid() }).to_string();
        self.line.send_message(self.launcher, "/workflow", body.as_bytes())?;
        self.wait("start its part", |channel, item| {
            let ours = item == Item::Ready(Kind::Messages)
                && self.line.properties(channel).get("workflow").is_some_and(|name| name == workflow);
            Ok(ours.then_some(channel))
        })
    }
}

impl Features {
    fn remote(&self, workflow: &str) -> Outcome<Remote> {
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
            .with("workflow", workflow);
        let answer = self.send("/nanohandshake", request)?;
        let answer: Json = serde_json::from_str(answer.text("handshake").ok_or("the phone gave no address")?)?;
        let (line, items) = Direct::open_whole(&answer)?;
        let mut remote = Remote { line, items, launcher: 0 };
        remote.launcher = remote.wait("open its channels", |channel, item| {
            let ours = item == Item::Ready(Kind::Messages)
                && remote.line.properties(channel).get("workflow").is_some_and(|name| name == "launcher");
            Ok(ours.then_some(channel))
        })?;
        Ok(remote)
    }

    /// Opens the line and the permission part, asks nothing of the phone's user, and says how it went.
    pub fn try_screen(&self) -> Outcome {
        let remote = self.remote("permission")?;
        trace(|| "transfer: launcher open".into());
        let permission = remote.begin("permission")?;
        trace(|| format!("transfer: permission part open on channel {permission}"));
        while let Ok((channel, item)) = remote.items.recv_timeout(Duration::from_secs(4)) {
            trace(|| format!("transfer: channel {channel} {item:?}"));
        }
        remote.line.hang_up();
        Ok(())
    }
}
