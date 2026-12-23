//! The clipboard both devices share: each side says when its own changed, and the other fetches it.

use std::io::{BufRead, BufReader, Write};
use std::process::{Command, Stdio};
use std::sync::{Mutex, PoisonError};

use sha2::{Digest, Sha256};

use crate::Outcome;
use crate::proto::Message;

/// The kinds of content, as the phone numbers them.
const IMAGE: u64 = 1;
const TEXT: u64 = 2;
const HTML: u64 = 3;
/// A longer text or a bigger image is not worth sending unasked.
const LARGEST: usize = 20 * 1024 * 1024;
/// What password managers put next to a secret.
const SECRET: &str = "x-kde-passwordManagerHint";

pub enum Content {
    Text(String),
    /// A PNG.
    Image(Vec<u8>),
}

/// The last content that crossed, either way: it must not come back.
#[derive(Default)]
pub struct Clipboard(Mutex<Option<[u8; 32]>>);

impl Content {
    fn bytes(&self) -> &[u8] {
        match self {
            Self::Text(text) => text.as_bytes(),
            Self::Image(image) => image,
        }
    }

    /// The content as the phone wants it.
    pub fn item(&self) -> Message {
        let item = match self {
            Self::Text(text) => Message::default().number(1, TEXT).text(2, text).bytes(3, &[]),
            Self::Image(image) => Message::default().number(1, IMAGE).text(2, "").bytes(3, image),
        };
        let seconds = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |time| time.as_secs());
        item.message(4, &Message::default().number(1, seconds))
    }

    /// The first usable content of the phone's answer.
    pub fn from_answer(answer: &Message) -> Outcome<Option<Self>> {
        let Some(item) = answer.get_message(1)? else { return Ok(None) };
        let content = match item.get_number(1) {
            IMAGE => Self::Image(item.get_bytes(3).unwrap_or_default()),
            TEXT => Self::Text(item.get_text(2).unwrap_or_default()),
            HTML => Self::Text(plain(&item.get_text(2).unwrap_or_default())),
            _ => return Ok(None),
        };
        Ok((!content.bytes().is_empty()).then_some(content))
    }
}

/// The text of a piece of HTML.
fn plain(html: &str) -> String {
    let mut text = String::new();
    let mut in_tag = false;
    for letter in html.replace("<br", "\n<br").replace("</p>", "\n").chars() {
        match letter {
            '<' => in_tag = true,
            '>' if in_tag => in_tag = false,
            letter if !in_tag => text.push(letter),
            _ => {}
        }
    }
    let known = [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")];
    known.iter().fold(text, |text, (name, letter)| text.replace(name, letter)).trim().to_owned()
}

fn paste(arguments: &[&str]) -> Option<Vec<u8>> {
    let output = Command::new("wl-paste").args(arguments).stderr(Stdio::null()).output().ok()?;
    output.status.success().then_some(output.stdout)
}

/// What is on the clipboard now; nothing when it is empty, secret, too big or of another kind.
pub fn read() -> Option<Content> {
    let types = String::from_utf8(paste(&["--list-types"])?).ok()?;
    let has = |name: &str| types.lines().any(|line| line == name);
    if has(SECRET) {
        return None;
    }
    let content = if has("image/png") {
        Content::Image(paste(&["--type", "image/png"])?)
    } else if types.lines().any(|line| line.starts_with("text/plain") || line == "UTF8_STRING") {
        Content::Text(String::from_utf8(paste(&["--no-newline", "--type", "text"])?).ok()?)
    } else {
        return None;
    };
    (1..=LARGEST).contains(&content.bytes().len()).then_some(content)
}

impl Clipboard {
    /// Remembers `content` as the last to cross; false when it already was.
    fn cross(&self, content: &Content) -> bool {
        let digest: [u8; 32] = Sha256::digest(content.bytes()).into();
        self.0.lock().unwrap_or_else(PoisonError::into_inner).replace(digest) != Some(digest)
    }

    /// Puts what the phone sent on the clipboard.
    pub fn write(&self, content: &Content) -> Outcome {
        let known = !self.cross(content);
        if known || read().is_some_and(|current| current.bytes() == content.bytes()) {
            return Ok(());
        }
        let kind = if matches!(content, Content::Image(_)) { "image/png" } else { "text/plain" };
        let mut child = Command::new("wl-copy").args(["--type", kind]).stdin(Stdio::piped()).spawn()?;
        child.stdin.take().ok_or("wl-copy takes nothing")?.write_all(content.bytes())?;
        child.wait()?;
        Ok(())
    }

    /// Calls `changed` after every change made on this computer; ends when the desktop does.
    pub fn watch(&self, changed: impl Fn()) -> Outcome {
        // What is there at the start is not news.
        if let Some(content) = read() {
            self.cross(&content);
        }
        // It must not outlive the daemon: it would watch for nobody, for ever.
        let mut child = Command::new("setpriv").args(["--pdeathsig", "TERM", "wl-paste", "--watch", "echo"]).stdout(Stdio::piped()).spawn()?;
        let output = child.stdout.take().ok_or("wl-paste says nothing")?;
        for line in BufReader::new(output).lines() {
            line?;
            if read().is_some_and(|content| self.cross(&content)) {
                changed();
            }
        }
        child.wait()?;
        Err("the clipboard is no longer watched".into())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn html_becomes_plain_text() {
        assert_eq!(plain("<p>a &amp; <b>b</b><br>c</p>"), "a & b\nc");
    }

    #[test]
    fn the_same_content_crosses_once() {
        let clipboard = Clipboard::default();
        assert!(clipboard.cross(&Content::Text("a".into())));
        assert!(!clipboard.cross(&Content::Text("a".into())));
        assert!(clipboard.cross(&Content::Text("b".into())));
    }

    #[test]
    fn an_item_survives_the_trip() {
        let answer = Message::default().message(1, &Content::Text("é".into()).item());
        assert!(matches!(Content::from_answer(&answer).unwrap(), Some(Content::Text(text)) if text == "é"));
        assert!(Content::from_answer(&Message::default()).unwrap().is_none());
    }
}
