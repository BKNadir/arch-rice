//! The named, typed values that carry every feature's data, on top of protobuf.

use serde_json::{Map, Value as Json, json};

use crate::Outcome;
use crate::proto::{Field, Message, take_varint};

#[derive(Debug, Clone, PartialEq)]
pub enum Item {
    Byte(u8),
    Int(i32),
    Uint(u32),
    Long(i64),
    Float(f32),
    Double(f64),
    Bool(bool),
    Text(String),
    Id(String),
    Set(Set),
    Bytes(Vec<u8>),
    Ints(Vec<i32>),
    Longs(Vec<i64>),
    Bools(Vec<bool>),
    Texts(Vec<String>),
    Sets(Vec<Set>),
    /// 100 ns steps since 1601.
    Time(i64),
    Empty,
    /// A type no feature needs, by its number.
    Other(u64),
}

#[derive(Debug, Clone, Default, PartialEq)]
pub struct Set(Vec<(String, Item)>);

macro_rules! item_from {
    ($($from:ty => $kind:ident),* $(,)?) => {
        $(impl From<$from> for Item {
            fn from(value: $from) -> Self {
                Self::$kind(value.into())
            }
        })*
    };
}

item_from!(
    u8 => Byte, i32 => Int, u32 => Uint, i64 => Long, f32 => Float, f64 => Double, bool => Bool, &str => Text,
    String => Text, Set => Set, Vec<u8> => Bytes, Vec<i32> => Ints, Vec<i64> => Longs, Vec<bool> => Bools,
    Vec<String> => Texts, Vec<Set> => Sets,
);

/// The field a type's value is in. Dates come last in the type list but not in the field list.
fn field_of(kind: u64) -> u32 {
    match kind as u32 {
        kind @ 1..=17 => kind + 1,
        kind @ 18..=34 => kind + 3,
        kind @ 36..=37 => kind - 17,
        kind => kind,
    }
}

impl Item {
    fn kind(&self) -> u64 {
        match self {
            Self::Byte(_) => 1,
            Self::Int(_) => 4,
            Self::Uint(_) => 5,
            Self::Long(_) => 6,
            Self::Float(_) => 8,
            Self::Double(_) => 9,
            Self::Bool(_) => 11,
            Self::Text(_) => 12,
            Self::Id(_) => 13,
            Self::Set(_) => 17,
            Self::Bytes(_) => 18,
            Self::Ints(_) => 21,
            Self::Longs(_) => 23,
            Self::Bools(_) => 28,
            Self::Texts(_) => 29,
            Self::Sets(_) => 34,
            Self::Empty => 35,
            Self::Time(_) => 36,
            Self::Other(kind) => *kind,
        }
    }

    fn encode(&self) -> Message {
        let id = field_of(self.kind());
        let message = Message::default().number(1, self.kind());
        // A default value is left out, as the format wants.
        let number = |value: u64| if value == 0 { message.clone() } else { message.clone().number(id, value) };
        let numbers = |values: Vec<u64>| if values.is_empty() { message.clone() } else { message.clone().numbers(id, &values) };
        match self {
            Self::Byte(value) => number(u64::from(*value)),
            Self::Int(value) => number(i64::from(*value) as u64),
            Self::Uint(value) => number(u64::from(*value)),
            Self::Long(value) | Self::Time(value) => number(*value as u64),
            Self::Bool(value) => number(u64::from(*value)),
            Self::Float(value) if *value != 0.0 => message.fixed32(id, value.to_bits()),
            Self::Double(value) if *value != 0.0 => message.fixed64(id, value.to_bits()),
            Self::Text(value) | Self::Id(value) if !value.is_empty() => message.text(id, value),
            Self::Bytes(value) if !value.is_empty() => message.bytes(id, value),
            Self::Set(value) => message.bytes(id, &value.encode()),
            Self::Ints(values) => numbers(values.iter().map(|value| i64::from(*value) as u64).collect()),
            Self::Longs(values) => numbers(values.iter().map(|value| *value as u64).collect()),
            Self::Bools(values) => numbers(values.iter().map(|value| u64::from(*value)).collect()),
            Self::Texts(values) => values.iter().fold(message, |message, value| message.text(id, value)),
            Self::Sets(values) => values.iter().fold(message, |message, value| message.bytes(id, &value.encode())),
            _ => message,
        }
    }

    fn decode(bytes: &[u8]) -> Outcome<Self> {
        let message = Message::decode(bytes)?;
        let kind = message.get_number(1);
        let id = field_of(kind);
        let number = message.get_number(id);
        let text = || message.get_text(id).unwrap_or_default();
        let bytes = || message.get_bytes(id).unwrap_or_default();
        Ok(match kind {
            0 | 40.. => return Err("a value has an unknown type".into()),
            1 => Self::Byte(number as u8),
            2 | 4 => Self::Int(number as i32),
            3 | 5 | 10 => Self::Uint(number as u32),
            6 | 7 | 37 => Self::Long(number as i64),
            8 => Self::Float(f32::from_le_bytes(bytes().try_into().unwrap_or_default())),
            9 => Self::Double(f64::from_le_bytes(bytes().try_into().unwrap_or_default())),
            11 => Self::Bool(number != 0),
            12 => Self::Text(text()),
            13 => Self::Id(text()),
            17 => Self::Set(Set::decode(&bytes())?),
            18 => Self::Bytes(bytes()),
            19..=22 => Self::Ints(numbers(&message, id)?.into_iter().map(|value| value as i32).collect()),
            23 | 24 | 38 | 39 => Self::Longs(numbers(&message, id)?.into_iter().map(|value| value as i64).collect()),
            28 => Self::Bools(numbers(&message, id)?.into_iter().map(|value| value != 0).collect()),
            29 | 30 => Self::Texts(
                message.all(id).map(|field| match field {
                    Field::Bytes(bytes) => String::from_utf8_lossy(bytes).into_owned(),
                    _ => String::new(),
                }).collect(),
            ),
            34 => {
                let sets = message.all(id).map(|field| match field {
                    Field::Bytes(bytes) => Set::decode(bytes),
                    _ => Err("a value is malformed".into()),
                });
                Self::Sets(sets.collect::<Outcome<_>>()?)
            }
            35 => Self::Empty,
            36 => Self::Time(number as i64),
            other => Self::Other(other),
        })
    }

    fn json(&self) -> Json {
        match self {
            Self::Byte(value) => json!(value),
            Self::Int(value) => json!(value),
            Self::Uint(value) => json!(value),
            Self::Long(value) | Self::Time(value) => json!(value),
            Self::Float(value) => json!(value),
            Self::Double(value) => json!(value),
            Self::Bool(value) => json!(value),
            Self::Text(value) | Self::Id(value) => json!(value),
            Self::Set(value) => value.json(),
            Self::Bytes(value) => json!(format!("<{} bytes>", value.len())),
            Self::Ints(values) => json!(values),
            Self::Longs(values) => json!(values),
            Self::Bools(values) => json!(values),
            Self::Texts(values) => json!(values),
            Self::Sets(values) => values.iter().map(Set::json).collect(),
            Self::Empty => Json::Null,
            Self::Other(kind) => json!(format!("<type {kind}>")),
        }
    }
}

/// A list of numbers, packed together or one by one.
fn numbers(message: &Message, id: u32) -> Outcome<Vec<u64>> {
    let mut values = Vec::new();
    for field in message.all(id) {
        match field {
            Field::Number(value) => values.push(*value),
            Field::Fixed(_) => return Err("a list is malformed".into()),
            Field::Bytes(packed) => {
                let mut rest = &packed[..];
                while !rest.is_empty() {
                    let (value, length) = take_varint(rest)?.ok_or("a list is cut short")?;
                    values.push(value);
                    rest = &rest[length..];
                }
            }
        }
    }
    Ok(values)
}

impl Set {
    /// Adds a value, or replaces the one of that name.
    pub fn with(mut self, name: &str, value: impl Into<Item>) -> Self {
        self.put(name, value);
        self
    }

    pub fn put(&mut self, name: &str, value: impl Into<Item>) {
        let value = value.into();
        match self.0.iter_mut().find(|(known, _)| known == name) {
            Some((_, old)) => *old = value,
            None => self.0.push((name.to_owned(), value)),
        }
    }

    pub fn get(&self, name: &str) -> Option<&Item> {
        self.0.iter().find(|(known, _)| known == name).map(|(_, value)| value)
    }

    pub fn has(&self, name: &str) -> bool {
        self.get(name).is_some()
    }

    pub fn text(&self, name: &str) -> Option<&str> {
        match self.get(name)? {
            Item::Text(value) | Item::Id(value) => Some(value),
            _ => None,
        }
    }

    /// Any whole number or date.
    pub fn number(&self, name: &str) -> Option<i64> {
        match self.get(name)? {
            Item::Byte(value) => Some(i64::from(*value)),
            Item::Int(value) => Some(i64::from(*value)),
            Item::Uint(value) => Some(i64::from(*value)),
            Item::Long(value) | Item::Time(value) => Some(*value),
            _ => None,
        }
    }

    pub fn double(&self, name: &str) -> Option<f64> {
        match self.get(name)? {
            Item::Double(value) => Some(*value),
            Item::Float(value) => Some(f64::from(*value)),
            _ => None,
        }
    }

    pub fn flag(&self, name: &str) -> Option<bool> {
        match self.get(name)? {
            Item::Bool(value) => Some(*value),
            _ => None,
        }
    }

    pub fn set(&self, name: &str) -> Option<&Self> {
        match self.get(name)? {
            Item::Set(value) => Some(value),
            _ => None,
        }
    }

    pub fn sets(&self, name: &str) -> &[Self] {
        match self.get(name) {
            Some(Item::Sets(values)) => values,
            _ => &[],
        }
    }

    pub fn texts(&self, name: &str) -> &[String] {
        match self.get(name) {
            Some(Item::Texts(values)) => values,
            _ => &[],
        }
    }

    pub fn bytes(&self, name: &str) -> Option<&[u8]> {
        match self.get(name)? {
            Item::Bytes(value) => Some(value),
            _ => None,
        }
    }

    pub fn iter(&self) -> impl Iterator<Item = &(String, Item)> {
        self.0.iter()
    }

    pub fn encode(&self) -> Vec<u8> {
        let entries = self.0.iter().fold(Message::default(), |message, (name, value)| {
            message.message(1, &Message::default().text(1, name).message(2, &value.encode()))
        });
        entries.encode()
    }

    pub fn decode(bytes: &[u8]) -> Outcome<Self> {
        let mut set = Self::default();
        for field in Message::decode(bytes)?.all(1) {
            let Field::Bytes(entry) = field else { return Err("a value is malformed".into()) };
            let entry = Message::decode(entry)?;
            let value = Item::decode(&entry.get_bytes(2).ok_or("a value is missing")?)?;
            set.put(&entry.get_text(1).unwrap_or_default(), value);
        }
        Ok(set)
    }

    pub fn json(&self) -> Json {
        Json::Object(self.0.iter().map(|(name, value)| (name.clone(), value.json())).collect::<Map<_, _>>())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_kind_survives_the_trip() {
        let set = Set::default()
            .with("byte", 7u8)
            .with("negative", -5i32)
            .with("unsigned", 9u32)
            .with("long", i64::MIN)
            .with("float", 1.5f32)
            .with("version", 3.99)
            .with("yes", true)
            .with("no", false)
            .with("text", "é")
            .with("nothing", "")
            .with("inner", Set::default().with("a", 1i32))
            .with("bytes", vec![0u8, 255])
            .with("ints", vec![-1i32, 300])
            .with("longs", vec![0i64, 1 << 40])
            .with("bools", vec![true, false])
            .with("texts", vec!["a".to_owned(), String::new()])
            .with("sets", vec![Set::default(), Set::default().with("b", 2i32)])
            .with("time", Item::Time(133_000_000_000_000_000))
            .with("empty", Item::Empty);
        assert_eq!(Set::decode(&set.encode()).unwrap(), set);
    }

    #[test]
    fn a_value_has_its_known_encoding() {
        // {"a": Int 1}: entry 1 { key 1: "a", value 2 { type 1: 4, int32 5: 1 } }
        assert_eq!(Set::default().with("a", 1i32).encode(), [10, 9, 10, 1, 97, 18, 4, 8, 4, 40, 1]);
    }

    #[test]
    fn an_unknown_type_is_an_error() {
        assert!(Set::decode(&[10, 7, 10, 1, 97, 18, 2, 8, 99]).is_err());
    }
}
