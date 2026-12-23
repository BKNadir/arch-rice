//! What plays on the phone: its media players come among its notifications, but are shown apart, with
//! their own buttons.

use std::collections::BTreeMap;
use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};
use std::path::{Path, PathBuf};

use base64::prelude::{BASE64_STANDARD, Engine as _};
use serde_json::{Value as Json, json};

use crate::Outcome;
use crate::features::Features;
use crate::link::Why;
use crate::relay::hex;
use crate::tables::save_image;
use crate::values::Set;

const ROUTE: &str = "/command/audio";
/// The class of the notifications that are media players.
const PLAYER: i64 = 2;
/// Android's state of a player that plays.
const PLAYING: i64 = 3;

pub fn is_player(item: &Json) -> bool {
    item["notificationClass"] == PLAYER
}

/// The phone leaves out the pictures that did not change: they are taken from what was known.
pub fn completed(mut item: Json, known: Option<&Json>) -> Json {
    let Some(known) = known.filter(|known| is_player(known)) else { return item };
    let same = ["appName", "title", "text"].iter().all(|name| item[name] == known[name]);
    if same && let Some(fields) = item.as_object_mut() {
        for name in ["largeIcon", "smallIcon"] {
            if !fields.contains_key(name) && !known[name].is_null() {
                fields.insert(name.to_owned(), known[name].clone());
            }
        }
    }
    item
}

/// The cover in a file of its own: another cover has another name, so that the interface sees it.
fn cover(folder: &Path, item: &Json) -> Option<PathBuf> {
    let text = ["largeIcon", "smallIcon"].iter().find_map(|name| item[*name].as_str().filter(|text| !text.is_empty()))?;
    let mut hasher = DefaultHasher::new();
    text.hash(&mut hasher);
    let path = folder.join(format!("{:016x}", hasher.finish()));
    if !path.exists() {
        save_image(&path, &BASE64_STANDARD.decode(text).ok()?).inspect_err(|e| eprintln!("my-phone: a cover was not saved: {e}")).ok()?;
    }
    Some(path)
}

/// The players as the interface shows them: the one that plays first, then the latest.
pub fn list(notifications: &BTreeMap<String, Json>, folder: &Path) -> Json {
    let mut items: Vec<&Json> = notifications.values().filter(|item| is_player(item)).collect();
    items.sort_by_key(|item| std::cmp::Reverse((item["playbackState"] == PLAYING, item["postTime"].as_i64())));
    let covers: Vec<Option<PathBuf>> = items.iter().map(|item| cover(folder, item)).collect();
    // The covers of what played before are of no use.
    for file in std::fs::read_dir(folder).into_iter().flatten().flatten().map(|file| file.path()) {
        if !covers.iter().flatten().any(|cover| *cover == file) {
            let _ = std::fs::remove_file(file);
        }
    }
    items
        .into_iter()
        .zip(covers)
        .map(|(item, cover)| {
            json!({
                "key": item["key"], "app": item["appName"], "title": item["title"], "artist": item["text"],
                "playing": item["playbackState"] == PLAYING, "image": cover,
            })
        })
        .collect()
}

/// A command's number and its name in the phone's words.
fn order(command: &str) -> Option<(i32, &'static str)> {
    Some(match command {
        "play" => (1, "PlayButtonPressed"),
        "pause" => (2, "PauseButtonPressed"),
        "next" => (3, "NextButtonPressed"),
        "previous" => (4, "PreviousButtonPressed"),
        _ => return None,
    })
}

impl Features {
    /// Presses a button of the player with that key.
    pub fn play(&self, command: &str, key: &str) -> Outcome {
        let (number, trigger) = order(command).ok_or("the player has no such button")?;
        let set = Set::default()
            .with("correlationVector", hex(8))
            .with("audioCommandValue", number)
            .with("key", key)
            .with("isuserinitiated", false)
            .with("ignoreResponse", false)
            .with("transportType", 0i32);
        self.press(ROUTE, set, Why { trigger, scenario: "SendAudioCommand", by_user: true })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn player(key: &str, state: i64) -> Json {
        json!({ "key": key, "notificationClass": 2, "appName": "Music", "title": "Song", "text": "Band", "playbackState": state })
    }

    #[test]
    fn the_one_that_plays_comes_first_with_its_cover() {
        let folder = std::env::temp_dir().join(format!("my-phone-test-{}-covers", std::process::id()));
        let mut loud = player("b", 3);
        loud["largeIcon"] = json!(BASE64_STANDARD.encode(b"cover"));
        let mail = json!({ "key": "c", "title": "Mail" });
        let all = BTreeMap::from([("a".into(), player("a", 2)), ("b".into(), loud), ("c".into(), mail)]);
        let shown = list(&all, &folder);
        assert_eq!(shown.as_array().map(Vec::len), Some(2));
        assert_eq!((&shown[0]["key"], &shown[0]["playing"]), (&json!("b"), &json!(true)));
        assert_eq!(std::fs::read(shown[0]["image"].as_str().unwrap()).unwrap(), b"cover");
        assert_eq!((&shown[1]["playing"], &shown[1]["image"]), (&json!(false), &Json::Null));
        list(&BTreeMap::new(), &folder);
        assert_eq!(std::fs::read_dir(&folder).unwrap().count(), 0);
        std::fs::remove_dir_all(&folder).unwrap();
    }

    #[test]
    fn a_cover_stays_until_the_song_changes() {
        let mut known = player("a", 3);
        known["largeIcon"] = json!("cover");
        assert_eq!(completed(player("a", 2), Some(&known))["largeIcon"], "cover");
        let mut other = player("a", 3);
        other["title"] = json!("Another");
        assert!(completed(other, Some(&known))["largeIcon"].is_null());
    }
}
