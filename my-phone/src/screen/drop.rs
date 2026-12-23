//! Files dropped on the phone's screen: the phone hears of them, then asks for each.

use std::collections::HashMap;
use std::fs::File;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::mpsc::Sender;
use std::time::{Duration, Instant};

use serde_json::{Value as Json, json};

use crate::Outcome;
use crate::direct::Streams;
use crate::relay::guid;

/// The most the phone takes at once, and the largest file.
const MOST: usize = 100;
const LARGEST: u64 = 500 << 20;
/// The phone needs a moment before each step: a window just open does not hear its keys yet.
const HOLD: Duration = Duration::from_millis(900);
/// How long the phone may stay silent.
const SILENCE: Duration = Duration::from_secs(20);

/// How long the phone may take to say that a file is on its disk.
const CONFIRMATION: Duration = Duration::from_secs(30);

/// What becomes of a drop.
pub enum Told {
    /// The screen is not open yet: to be tried again.
    NotYet,
    Sent(u64),
    Done(Result<(), String>),
}

/// What to do next for a drop.
pub enum Next {
    /// Over an app the files would go to it: at home the phone keeps them.
    Home,
    Say(&'static str, Json),
}

/// The files to drop, and who follows them.
pub struct Files {
    pub paths: Vec<PathBuf>,
    pub told: Sender<Told>,
}

/// The kind of a file, as the system's own tool sees it.
fn mime(path: &Path) -> String {
    let seen = Command::new("file").args(["-b", "--mime-type", "--"]).arg(path).output().ok().filter(|output| output.status.success());
    let seen = seen.map(|output| String::from_utf8_lossy(&output.stdout).trim().to_owned());
    seen.filter(|kind| kind.contains('/') && !kind.contains(' ')).unwrap_or_else(|| "application/octet-stream".into())
}

pub struct Drop {
    id: String,
    pub session: String,
    items: Vec<Json>,
    /// Those the phone did not ask for yet.
    waiting: HashMap<String, PathBuf>,
    told: Sender<Told>,
    /// When the last step was taken, and how many were.
    begun: Instant,
    steps: u8,
    heard: Instant,
    /// Files being sent; each tells when it is over.
    running: usize,
}

impl Drop {
    pub fn new(session: String, files: Files) -> Outcome<Self> {
        let (mut items, mut waiting) = (Vec::new(), HashMap::new());
        for path in files.paths {
            let size = std::fs::metadata(&path)?.len();
            if size > LARGEST {
                return Err("the phone takes no file over 500 MB".into());
            }
            let (id, name) = (guid(), path.file_name().ok_or("the file has no name")?.to_string_lossy().into_owned());
            items.push(json!({ "mimeType": mime(&path), "filename": name, "fileSize": size, "dataId": id }));
            waiting.insert(id, path);
        }
        if items.len() > MOST {
            return Err("the phone takes 100 files at a time".into());
        }
        let now = Instant::now();
        Ok(Self { id: guid(), session, items, waiting, told: files.told, begun: now, steps: 0, heard: now, running: 0 })
    }

    /// The next step, once its time has come: home, the files, then their drop.
    pub fn due(&mut self) -> Option<Next> {
        if self.steps == 3 || self.begun.elapsed() < HOLD {
            return None;
        }
        self.steps += 1;
        (self.begun, self.heard) = (Instant::now(), Instant::now());
        Some(match self.steps {
            1 => Next::Home,
            2 => Next::Say("/drag/startPc", json!({ "Scope": "/drag/startPc", "correlationId": self.id, "clipItems": self.items })),
            _ => Next::Say("/drag/dropPc", json!({ "Scope": "/drag/dropPc", "correlationId": self.id })),
        })
    }

    /// The phone asks for a file: it leaves on its own thread, `over` is called at its end.
    pub fn asked(&mut self, item: &str, streams: Streams, over: impl FnOnce(Option<String>) + Send + 'static) {
        self.heard = Instant::now();
        let Some(path) = self.waiting.remove(item) else { return };
        self.running += 1;
        let (item, told) = (item.to_owned(), self.told.clone());
        std::thread::spawn(move || {
            let result = File::open(path).map_err(Into::into).and_then(|mut file| {
                let (size, mut last) = (file.metadata()?.len(), 0);
                streams.send(&item, size, &mut file, |sent| {
                    let _ = told.send(Told::Sent(sent - last));
                    last = sent;
                })?;
                streams.arrived(&item, CONFIRMATION)
            });
            over(result.err().map(|e: Box<dyn std::error::Error + Send + Sync>| e.to_string()));
        });
    }

    /// One file is over. True once nothing is left.
    pub fn sent(&mut self, error: Option<String>) -> bool {
        self.heard = Instant::now();
        self.running -= 1;
        if let Some(error) = error {
            self.end(Err(error));
            return true;
        }
        if self.running == 0 && self.waiting.is_empty() {
            self.end(Ok(()));
            return true;
        }
        false
    }

    pub fn is_silent(&self) -> bool {
        self.running == 0 && self.heard.elapsed() > SILENCE
    }

    pub fn end(&self, result: Result<(), String>) {
        let _ = self.told.send(Told::Done(result));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_phone_hears_of_a_file_then_of_its_drop() {
        let path = std::env::temp_dir().join(format!("my-phone-test-{}-drop.txt", std::process::id()));
        std::fs::write(&path, "hello").unwrap();
        let (told, _heard) = std::sync::mpsc::channel();
        let mut drop = Drop::new("s".into(), Files { paths: vec![path.clone()], told }).unwrap();
        std::fs::remove_file(&path).unwrap();
        assert!(drop.due().is_none());
        drop.begun -= HOLD;
        assert!(matches!(drop.due(), Some(Next::Home)));
        drop.begun -= HOLD;
        let Some(Next::Say(target, body)) = drop.due() else { panic!("no files") };
        assert_eq!((target, &body["clipItems"][0]["fileSize"]), ("/drag/startPc", &json!(5)));
        assert!(drop.due().is_none());
        drop.begun -= HOLD;
        let Some(Next::Say("/drag/dropPc", end)) = drop.due() else { panic!("no drop") };
        assert_eq!(end["correlationId"], body["correlationId"]);
        drop.begun -= HOLD;
        assert!(drop.due().is_none());
    }
}
