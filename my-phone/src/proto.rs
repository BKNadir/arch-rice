//! Just enough of the protobuf wire format: messages as lists of numbered fields.

use crate::Outcome;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Field {
    Number(u64),
    Bytes(Vec<u8>),
    /// 4 or 8 bytes, a floating number most of the time.
    Fixed(Vec<u8>),
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Message(Vec<(u32, Field)>);

pub fn put_varint(out: &mut Vec<u8>, mut value: u64) {
    while value > 0x7f {
        out.push(value as u8 | 0x80);
        value >>= 7;
    }
    out.push(value as u8);
}

/// The number at the start of `bytes` and its length; `None` while it is incomplete.
pub fn take_varint(bytes: &[u8]) -> Outcome<Option<(u64, usize)>> {
    let mut value = 0;
    for (index, byte) in bytes.iter().enumerate().take(10) {
        value |= u64::from(byte & 0x7f).checked_shl(7 * index as u32).unwrap_or(0);
        if byte & 0x80 == 0 {
            return Ok(Some((value, index + 1)));
        }
    }
    if bytes.len() < 10 { Ok(None) } else { Err("a number is too long".into()) }
}

impl Message {
    pub fn number(mut self, id: u32, value: u64) -> Self {
        self.0.push((id, Field::Number(value)));
        self
    }

    pub fn text(mut self, id: u32, value: &str) -> Self {
        self.0.push((id, Field::Bytes(value.as_bytes().to_vec())));
        self
    }

    pub fn message(mut self, id: u32, value: &Self) -> Self {
        self.0.push((id, Field::Bytes(value.encode())));
        self
    }

    pub fn bytes(mut self, id: u32, value: &[u8]) -> Self {
        self.0.push((id, Field::Bytes(value.to_vec())));
        self
    }

    /// A packed list.
    pub fn numbers(self, id: u32, values: &[u64]) -> Self {
        let mut packed = Vec::new();
        values.iter().for_each(|value| put_varint(&mut packed, *value));
        self.bytes(id, &packed)
    }

    pub fn fixed32(mut self, id: u32, bits: u32) -> Self {
        self.0.push((id, Field::Fixed(bits.to_le_bytes().to_vec())));
        self
    }

    pub fn fixed64(mut self, id: u32, bits: u64) -> Self {
        self.0.push((id, Field::Fixed(bits.to_le_bytes().to_vec())));
        self
    }

    pub fn encode(&self) -> Vec<u8> {
        let mut out = Vec::new();
        for (id, field) in &self.0 {
            match field {
                Field::Number(value) => {
                    put_varint(&mut out, u64::from(*id) << 3);
                    put_varint(&mut out, *value);
                }
                Field::Bytes(bytes) => {
                    put_varint(&mut out, u64::from(*id) << 3 | 2);
                    put_varint(&mut out, bytes.len() as u64);
                    out.extend_from_slice(bytes);
                }
                Field::Fixed(bytes) => {
                    put_varint(&mut out, u64::from(*id) << 3 | if bytes.len() == 8 { 1 } else { 5 });
                    out.extend_from_slice(bytes);
                }
            }
        }
        out
    }

    pub fn decode(mut bytes: &[u8]) -> Outcome<Self> {
        let mut fields = Vec::new();
        let number = |bytes: &mut &[u8]| -> Outcome<u64> {
            let (value, length) = take_varint(bytes)?.ok_or("a message is cut short")?;
            *bytes = &bytes[length..];
            Ok(value)
        };
        while !bytes.is_empty() {
            let tag = number(&mut bytes)?;
            let id = u32::try_from(tag >> 3)?;
            let length = match tag & 7 {
                0 => {
                    fields.push((id, Field::Number(number(&mut bytes)?)));
                    continue;
                }
                1 => 8,
                2 => usize::try_from(number(&mut bytes)?)?,
                5 => 4,
                _ => return Err("a message has an unknown field type".into()),
            };
            let (value, rest) = bytes.split_at_checked(length).ok_or("a message is cut short")?;
            let value = value.to_vec();
            fields.push((id, if tag & 7 == 2 { Field::Bytes(value) } else { Field::Fixed(value) }));
            bytes = rest;
        }
        Ok(Self(fields))
    }

    fn field(&self, id: u32) -> Option<&Field> {
        self.0.iter().rev().find(|(field, _)| *field == id).map(|(_, value)| value)
    }

    /// A number, enum or flag; 0 when absent, as the format says.
    pub fn get_number(&self, id: u32) -> u64 {
        match self.field(id) {
            Some(Field::Number(value)) => *value,
            _ => 0,
        }
    }

    pub fn get_text(&self, id: u32) -> Option<String> {
        match self.field(id)? {
            Field::Bytes(bytes) => String::from_utf8(bytes.clone()).ok(),
            _ => None,
        }
    }

    pub fn get_bytes(&self, id: u32) -> Option<Vec<u8>> {
        match self.field(id)? {
            Field::Bytes(bytes) | Field::Fixed(bytes) => Some(bytes.clone()),
            Field::Number(_) => None,
        }
    }

    /// Which fields are there and how long, for the trace.
    pub fn shape(&self) -> String {
        let fields = self.0.iter().map(|(id, field)| match field {
            Field::Number(value) => format!("{id}={value}"),
            Field::Bytes(bytes) => match Self::decode(bytes) {
                Ok(inner) if !bytes.is_empty() && !inner.0.is_empty() => format!("{id}{{{}}}", inner.shape()),
                _ => format!("{id}:{} bytes", bytes.len()),
            },
            Field::Fixed(_) => format!("{id}:fixed"),
        });
        fields.collect::<Vec<_>>().join(" ")
    }

    /// Every value of a repeated field, in order.
    pub fn all(&self, id: u32) -> impl Iterator<Item = &Field> {
        self.0.iter().filter(move |(field, _)| *field == id).map(|(_, value)| value)
    }

    pub fn get_message(&self, id: u32) -> Outcome<Option<Self>> {
        match self.field(id) {
            Some(Field::Bytes(bytes)) => Self::decode(bytes).map(Some),
            _ => Ok(None),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_message_survives_the_trip() {
        let inner = Message::default().number(1, 300);
        let message = Message::default().text(4, "é").message(2, &inner).number(9, u64::MAX);
        let read = Message::decode(&message.encode()).unwrap();
        assert_eq!(read, message);
        assert_eq!(read.get_message(2).unwrap().unwrap().get_number(1), 300);
        assert_eq!((read.get_text(4).as_deref(), read.get_number(7)), (Some("é"), 0));
    }

    #[test]
    fn the_known_encoding_of_150_is_produced() {
        assert_eq!(Message::default().number(1, 150).encode(), [0x08, 0x96, 0x01]);
    }

    #[test]
    fn a_cut_message_is_an_error() {
        let bytes = Message::default().text(1, "hello").encode();
        assert!(Message::decode(&bytes[..4]).is_err());
    }
}
