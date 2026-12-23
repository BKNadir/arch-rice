//! What the phone's storage holds, as the phone told it: files and folders by path.

use std::collections::{BTreeSet, HashMap};

use crate::Outcome;
use crate::proto::{Field, Message};

/// The phone's own name for the storage its user sees.
pub const ROOT: &str = "/storage/emulated/0";

#[derive(Debug, Clone, Default, PartialEq)]
pub struct Entry {
    /// How the phone wants it named in requests; empty for a folder it only mentioned in a path.
    pub uri: String,
    pub folder: bool,
    pub size: u64,
    /// Seconds since 1970.
    pub modified: u64,
    /// The phone refuses to touch a file that changed since it gave this.
    pub checksum: u64,
}

impl Entry {
    /// The path and entry of a file's description.
    pub fn read(about: &Message) -> Outcome<(String, Self)> {
        let entry = Self {
            uri: about.get_text(2).unwrap_or_default(),
            folder: about.get_number(10) != 0,
            size: about.get_number(6),
            modified: about.get_message(8)?.map_or(0, |time| time.get_number(1)),
            checksum: about.get_number(9),
        };
        Ok((about.get_text(4).ok_or("a file without a path")?, entry))
    }

    pub fn write(&self, path: &str) -> Message {
        let time = Message::default().number(1, self.modified);
        let about = Message::default().text(2, &self.uri).text(4, path).number(6, self.size).message(8, &time);
        about.number(9, self.checksum).number(10, u64::from(self.folder))
    }
}

/// The number the phone knows a text by.
fn hash(text: &str) -> u32 {
    text.encode_utf16().fold(0, |sum: u32, unit| sum.wrapping_mul(31).wrapping_add(unit.into()))
}

/// The checksum of a file once it is at another path. It is made of the name, the path, the size and an exact time the
/// phone keeps to itself, each weighing 31 times the next: what the first two bring can be replaced.
fn moved_checksum(checksum: u64, old: &str, new: &str) -> u64 {
    let part = |path: &str| hash(name(path)).wrapping_mul(31).wrapping_add(hash(path)).wrapping_mul(31 * 31);
    let sum = (checksum as u32).wrapping_sub(part(old)).wrapping_add(part(new));
    i64::from(sum as i32) as u64
}

#[derive(Default)]
pub struct Catalog {
    entries: HashMap<String, Entry>,
    children: HashMap<String, BTreeSet<String>>,
    /// The number each path has in the mounted folder, and back. Numbers start at 1, the root.
    numbers: HashMap<String, u64>,
    paths: Vec<String>,
}

pub fn parent(path: &str) -> &str {
    path.rfind('/').map_or("", |at| &path[..at])
}

fn name(path: &str) -> &str {
    path.rfind('/').map_or(path, |at| &path[at + 1..])
}

impl Catalog {
    /// Forgets the content but not the numbers: the system may still use them.
    pub fn clear(&mut self) {
        self.entries.clear();
        self.children.clear();
        self.entries.insert(ROOT.into(), Entry { folder: true, ..Entry::default() });
        self.number(ROOT);
    }

    pub fn number(&mut self, path: &str) -> u64 {
        if let Some(number) = self.numbers.get(path) {
            return *number;
        }
        self.paths.push(path.to_owned());
        let number = self.paths.len() as u64;
        self.numbers.insert(path.to_owned(), number);
        number
    }

    pub fn path(&self, number: u64) -> Option<&str> {
        self.paths.get(usize::try_from(number).ok()?.checked_sub(1)?).map(String::as_str)
    }

    pub fn get(&self, path: &str) -> Option<&Entry> {
        self.entries.get(path)
    }

    pub fn get_mut(&mut self, path: &str) -> Option<&mut Entry> {
        self.entries.get_mut(path)
    }

    pub fn len(&self) -> usize {
        self.entries.len()
    }

    /// The files and folders, but the root.
    pub fn all(&self) -> impl Iterator<Item = (&String, &Entry)> {
        self.entries.iter().filter(|(path, _)| *path != ROOT)
    }

    pub fn children(&self, path: &str) -> impl Iterator<Item = &String> {
        self.children.get(path).into_iter().flatten()
    }

    /// Adds or replaces a file, and the folders above it. Paths outside the storage are left out.
    pub fn insert(&mut self, path: &str, entry: Entry) {
        let inside = path.strip_prefix(ROOT).and_then(|rest| rest.strip_prefix('/'));
        if inside.is_none_or(|rest| rest.split('/').any(|part| part.is_empty() || part == "." || part == "..")) {
            return;
        }
        let above = parent(path).to_owned();
        if !self.entries.contains_key(&above) {
            self.insert(&above, Entry { folder: true, ..Entry::default() });
        }
        self.children.entry(above).or_default().insert(name(path).to_owned());
        self.entries.insert(path.to_owned(), entry);
    }

    /// Everything inside `path`, itself first.
    fn inside(&self, path: &str) -> Vec<String> {
        let mut found = vec![path.to_owned()];
        let mut at = 0;
        while at < found.len() {
            let more: Vec<String> = self.children(&found[at]).map(|name| format!("{}/{name}", found[at])).collect();
            found.extend(more);
            at += 1;
        }
        found
    }

    pub fn remove(&mut self, path: &str) {
        for gone in self.inside(path) {
            self.entries.remove(&gone);
            self.children.remove(&gone);
        }
        if let Some(names) = self.children.get_mut(parent(path)) {
            names.remove(name(path));
        }
    }

    /// Moves a file or a folder with its content; numbers follow.
    pub fn rename(&mut self, from: &str, to: &str) {
        self.remove(to);
        let moved: Vec<_> = self.inside(from).into_iter().filter_map(|old| Some((self.entries.get(&old)?.clone(), old))).collect();
        self.remove(from);
        for (mut entry, old) in moved {
            let new = format!("{to}{}", &old[from.len()..]);
            entry.checksum = moved_checksum(entry.checksum, &old, &new);
            self.insert(&new, entry);
            if let Some(number) = self.numbers.remove(&old) {
                self.paths[number as usize - 1] = new.clone();
                self.numbers.insert(new, number);
            }
        }
    }

    /// Applies a list of changes.
    pub fn apply(&mut self, changes: &Message) -> Outcome {
        for change in changes.all(1) {
            let Field::Bytes(change) = change else { continue };
            let change = Message::decode(change)?;
            for kind in 1..=3 {
                let Some(about) = change.get_message(kind)?.map(|change| change.get_message(1)).transpose()?.flatten() else { continue };
                if kind < 3 {
                    let (path, entry) = Entry::read(&about)?;
                    // A renamed file comes as an update: its old path is gone.
                    let old = self.entries.iter().find(|(old, known)| !known.uri.is_empty() && known.uri == entry.uri && **old != path);
                    if let Some(old) = old.map(|(old, _)| old.clone()) {
                        self.rename(&old, &path);
                    }
                    self.insert(&path, entry);
                    continue;
                }
                // What is gone may come with its address alone.
                let uri = about.get_text(2).unwrap_or_default();
                let known = self.entries.iter().find(|(_, known)| !uri.is_empty() && known.uri == uri).map(|(path, _)| path.clone());
                if let Some(path) = known {
                    self.remove(&path);
                }
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_checksum_follows_its_file() {
        let sum = |path: &str| {
            let parts = [hash(name(path)), hash(path), 3, 77];
            i64::from(parts.iter().fold(1u32, |sum, part| sum.wrapping_mul(31).wrapping_add(*part)) as i32) as u64
        };
        let (old, new) = ("/storage/emulated/0/a/été.txt", "/storage/emulated/0/b/c/hiver.txt");
        assert_eq!(moved_checksum(sum(old), old, new), sum(new));
        assert_eq!(hash("hello"), 99_162_322);
    }

    fn file(uri: &str) -> Entry {
        Entry { uri: uri.into(), size: 3, ..Entry::default() }
    }

    fn catalog() -> Catalog {
        let mut catalog = Catalog::default();
        catalog.clear();
        catalog.insert("/storage/emulated/0/DCIM/Camera/a.jpg", file("u1"));
        catalog.insert("/storage/emulated/0/DCIM/b.jpg", file("u2"));
        catalog
    }

    #[test]
    fn folders_appear_above_their_files() {
        let mut catalog = catalog();
        assert!(catalog.get("/storage/emulated/0/DCIM/Camera").unwrap().folder);
        assert_eq!(catalog.children("/storage/emulated/0/DCIM").collect::<Vec<_>>(), ["Camera", "b.jpg"]);
        catalog.insert("/data/secret", file("u3"));
        catalog.insert("/storage/emulated/0/../x", file("u4"));
        assert_eq!(catalog.len(), 5);
        assert_eq!(catalog.number(ROOT), 1);
    }

    #[test]
    fn a_folder_moves_with_its_content_and_numbers() {
        let mut catalog = catalog();
        let number = catalog.number("/storage/emulated/0/DCIM/Camera/a.jpg");
        catalog.rename("/storage/emulated/0/DCIM", "/storage/emulated/0/Old");
        assert!(catalog.get("/storage/emulated/0/DCIM").is_none());
        assert_eq!(catalog.path(number), Some("/storage/emulated/0/Old/Camera/a.jpg"));
        assert_eq!(catalog.children(ROOT).collect::<Vec<_>>(), ["Old"]);
        catalog.remove("/storage/emulated/0/Old");
        assert_eq!(catalog.len(), 1);
    }

    #[test]
    fn changes_are_followed() {
        let mut catalog = catalog();
        let about = |uri: &str, path: &str| Message::default().text(2, uri).text(4, path).number(6, 9);
        let change = |kind: u32, about: &Message| Message::default().message(kind, &Message::default().message(1, about));
        let changes = Message::default()
            .message(1, &change(1, &about("u5", "/storage/emulated/0/Music/c.mp3")))
            .message(1, &change(2, &about("u2", "/storage/emulated/0/DCIM/renamed.jpg")))
            .message(1, &change(3, &Message::default().text(2, "u1")));
        catalog.apply(&changes).unwrap();
        assert_eq!(catalog.get("/storage/emulated/0/Music/c.mp3").unwrap().size, 9);
        assert!(catalog.get("/storage/emulated/0/DCIM/b.jpg").is_none());
        assert!(catalog.get("/storage/emulated/0/DCIM/renamed.jpg").is_some());
        assert!(catalog.get("/storage/emulated/0/DCIM/Camera/a.jpg").is_none());
    }
}
