//! The lists the phone keeps in step with this computer: messages, contacts, calls, photos and apps.
//!
//! They all work the same way. The phone sends the ids it has, with a checksum each; this computer
//! answers with those it lacks; the phone then sends these rows, one array per column.

use std::collections::{BTreeMap, HashMap};
use std::path::{Path, PathBuf};

use serde_json::{Map, Value as Json, json};

use crate::Outcome;
use crate::values::{Item, Set};

/// The action of a row that no longer exists.
const DELETED: i32 = 2;

pub struct Kind {
    pub name: &'static str,
    /// The content type its messages have.
    pub content: &'static str,
    /// In the phone's list: the ids and their checksums. Empty when the phone announces none.
    ids: &'static str,
    checksums: &'static str,
    /// In this computer's answer: where the wanted ids go.
    wanted: &'static str,
    /// In a delivery: the object its columns are in (empty: the message itself) and the id column.
    batch: &'static str,
    id: &'static str,
    actions: &'static str,
    /// A column of images put end to end, and the one with their sizes.
    images: Option<(&'static str, &'static str)>,
}

const fn kind(name: &'static str, content: &'static str, [ids, checksums, batch, id]: [&'static str; 4]) -> Kind {
    Kind { name, content, ids, checksums, wanted: ids, batch, id, actions: "actions", images: None }
}

pub const KINDS: &[Kind] = &[
    kind("sms", "messaging", ["messagingSmsIds", "messagingSmsChecksums", "smsMessages", "messageIds"]),
    kind("mms", "messaging", ["messagingMmsIds", "messagingMmsChecksums", "mmsMessages", "messageIds"]),
    Kind { images: Some(("contentBytes", "contentByteSizes")), ..kind("parts", "messaging", ["", "", "mmsParts", "partIds"]) },
    kind("conversations", "messaging", ["messagingConversationIds", "messagingConversationChecksums", "conversations", "ids"]),
    kind("addresses", "messaging", ["", "", "canonicalAddresses", "ids"]),
    kind("lines", "messaging", ["messagingSubscriptionIds", "messagingSubscriptionChecksums", "subscriptions", "subscriptionIds"]),
    Kind { images: Some(("thumbnails", "thumbnailSizes")), ..kind("contacts", "contactsV2", ["contactIds", "contactChecksums", "contacts", "contactIds"]) },
    kind("numbers", "contactsV2", ["phoneNumberIds", "phoneNumberChecksums", "phoneNumbers", "phoneNumberIds"]),
    kind("emails", "contactsV2", ["contactEmailAddressIds", "contactEmailAddressChecksums", "emailAddresses", "contactEmailAddressIds"]),
    kind("calls", "callLogs", ["callLogsIds", "callLogsLastUpdatedTimes", "", "callLogsIds"]),
    Kind {
        actions: "mediaActions",
        images: Some(("mediaThumbnails", "mediaThumbnailSizes")),
        ..kind("photos", "mediaInfo", ["mediaIds", "checksums", "", "mediaIds"])
    },
    Kind { images: Some(("content", "iconSizes")), ..kind("apps", "phoneApps", ["phoneAppsIds", "checksums", "", "phoneAppsIds"]) },
];

#[derive(Default)]
struct Table {
    /// Each row with the checksum the phone announced for it.
    rows: BTreeMap<i64, (i64, Map<String, Json>)>,
    announced: HashMap<i64, i64>,
}

pub struct Tables {
    tables: HashMap<&'static str, Table>,
    /// Where the images go, one folder per table.
    cache: PathBuf,
}

fn longs<'a>(set: &'a Set, name: &str) -> Option<&'a [i64]> {
    match set.get(name)? {
        Item::Longs(values) => Some(values),
        _ => None,
    }
}

/// The ids of a column: numbers, or texts that hold numbers.
fn ids_in(set: &Set, name: &str) -> Vec<i64> {
    match set.get(name) {
        Some(Item::Longs(values)) => values.clone(),
        Some(Item::Ints(values)) => values.iter().map(|value| i64::from(*value)).collect(),
        Some(Item::Texts(values)) => values.iter().filter_map(|value| value.parse().ok()).collect(),
        _ => Vec::new(),
    }
}

/// Row `index` of a column that has one value per row.
fn cell(item: &Item, index: usize, rows: usize) -> Option<Json> {
    match item {
        Item::Ints(values) if values.len() == rows => Some(json!(values[index])),
        Item::Longs(values) if values.len() == rows => Some(json!(values[index])),
        Item::Bools(values) if values.len() == rows => Some(json!(values[index])),
        Item::Texts(values) if values.len() == rows => Some(json!(values[index])),
        _ => None,
    }
}

pub fn save_image(path: &Path, bytes: &[u8]) -> Outcome {
    let dir = path.parent().ok_or("an image has no folder")?;
    std::fs::create_dir_all(dir)?;
    std::fs::write(path, bytes)?;
    Ok(())
}

impl Tables {
    pub fn new(cache: PathBuf) -> Self {
        Self { tables: HashMap::new(), cache }
    }

    pub fn rows(&self, name: &str) -> impl Iterator<Item = (i64, &Map<String, Json>)> {
        self.tables.get(name).into_iter().flat_map(|table| table.rows.iter().map(|(id, (_, row))| (*id, row)))
    }

    pub fn row(&self, name: &str, id: i64) -> Option<&Map<String, Json>> {
        self.tables.get(name)?.rows.get(&id).map(|(_, row)| row)
    }

    pub fn checksum(&self, name: &str, id: i64) -> Option<i64> {
        self.tables.get(name)?.rows.get(&id).map(|(checksum, _)| *checksum)
    }

    pub fn forget(&mut self, name: &str, id: i64) {
        if let Some(table) = self.tables.get_mut(name) {
            table.rows.remove(&id);
        }
    }

    /// Takes the phone's lists in: forgets the rows it no longer has, and adds the ids to ask for to
    /// `answer`. Returns how many there are.
    pub fn announced(&mut self, content: &str, lists: &Set, answer: &mut Set) -> usize {
        let mut total = 0;
        for kind in KINDS.iter().filter(|kind| kind.content == content && !kind.ids.is_empty()) {
            let table = self.tables.entry(kind.name).or_default();
            let mut wanted = Vec::new();
            if let Some(ids) = longs(lists, kind.ids) {
                let checksums = longs(lists, kind.checksums).unwrap_or_default();
                let checksum = |index: usize| checksums.get(index).copied().unwrap_or_default();
                table.announced = ids.iter().enumerate().map(|(index, id)| (*id, checksum(index))).collect();
                table.rows.retain(|id, _| table.announced.contains_key(id));
                let known = |id: &i64, checksum| table.rows.get(id).is_some_and(|(known, _)| *known == checksum);
                wanted = ids.iter().enumerate().filter(|(index, id)| !known(id, checksum(*index))).map(|(_, id)| *id).collect();
            }
            total += wanted.len();
            answer.put(kind.wanted, wanted);
        }
        total
    }

    /// Takes a delivery of rows in.
    pub fn delivered(&mut self, content: &str, delivery: &Set) {
        for kind in KINDS.iter().filter(|kind| kind.content == content) {
            let batch = if kind.batch.is_empty() { Some(delivery) } else { delivery.set(kind.batch) };
            if let Some(batch) = batch {
                self.take(kind, batch);
            }
        }
    }

    fn take(&mut self, kind: &Kind, batch: &Set) {
        let ids = ids_in(batch, kind.id);
        let table = self.tables.entry(kind.name).or_default();
        let images = kind.images.and_then(|(images, sizes)| Some((batch.bytes(images)?, ids_in(batch, sizes))));
        let mut offset = 0;
        for (index, id) in ids.iter().enumerate() {
            let is_deleted = matches!(batch.get(kind.actions), Some(Item::Ints(actions)) if actions.get(index) == Some(&DELETED));
            if is_deleted {
                table.rows.remove(id);
                continue;
            }
            let mut row: Map<String, Json> = batch
                .iter()
                .filter_map(|(name, column)| Some((name.clone(), cell(column, index, ids.len())?)))
                .collect();
            let path = self.cache.join(kind.name).join(id.to_string());
            if let Some((bytes, sizes)) = &images {
                let size = sizes.get(index).and_then(|size| usize::try_from(*size).ok()).unwrap_or(0);
                if let Some(image) = bytes.get(offset..offset + size).filter(|image| !image.is_empty()) {
                    offset += size;
                    if let Err(e) = save_image(&path, image) {
                        eprintln!("my-phone: an image was not saved: {e}");
                    }
                }
            }
            if kind.images.is_some() && path.exists() {
                row.insert("image".into(), json!(path));
            }
            let checksum = table.announced.get(id).copied().unwrap_or_default();
            table.rows.insert(*id, (checksum, row));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tables(name: &str) -> Tables {
        Tables::new(std::env::temp_dir().join(format!("my-phone-test-{}-{name}", std::process::id())))
    }

    #[test]
    fn only_missing_or_changed_rows_are_asked_for() {
        let mut tables = tables("ask");
        let list = |ids: Vec<i64>, sums: Vec<i64>| Set::default().with("callLogsIds", ids).with("callLogsLastUpdatedTimes", sums);
        let mut answer = Set::default();
        assert_eq!(tables.announced("callLogs", &list(vec![1, 2], vec![10, 20]), &mut answer), 2);
        tables.delivered("callLogs", &Set::default().with("callLogsIds", vec![1i64, 2]).with("callLogsType", vec![3i32, 1]));
        assert_eq!(tables.row("calls", 1).unwrap()["callLogsType"], 3);

        let mut answer = Set::default();
        assert_eq!(tables.announced("callLogs", &list(vec![2, 3], vec![21, 30]), &mut answer), 2);
        assert_eq!(answer.get("callLogsIds"), Some(&Item::Longs(vec![2, 3])));
        assert!(tables.row("calls", 1).is_none());
    }

    #[test]
    fn a_deleted_row_goes_away_and_keeps_the_others_images_in_step() {
        let mut tables = tables("images");
        let batch = Set::default()
            .with("contactIds", vec![1i64, 2, 3])
            .with("displayNames", vec!["a".to_owned(), "b".into(), "c".into()])
            .with("actions", vec![0i32, DELETED, 0])
            .with("thumbnailSizes", vec![2i64, 0, 1])
            .with("thumbnails", vec![7u8, 8, 9]);
        tables.delivered("contactsV2", &Set::default().with("contacts", batch));
        assert!(tables.row("contacts", 2).is_none());
        let image = tables.row("contacts", 3).unwrap()["image"].as_str().unwrap().to_owned();
        assert_eq!(std::fs::read(image).unwrap(), [9]);
        std::fs::remove_dir_all(&tables.cache).unwrap();
    }

    #[test]
    fn a_list_that_is_absent_changes_nothing() {
        let mut tables = tables("absent");
        tables.delivered("callLogs", &Set::default().with("callLogsIds", vec![1i64]));
        let mut answer = Set::default();
        tables.announced("callLogs", &Set::default(), &mut answer);
        assert!(tables.row("calls", 1).is_some());
    }
}
