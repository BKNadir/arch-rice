//! The phone's shared connection: asks the phone over Bluetooth to turn its hotspot on, and reads the
//! network's name and password from its signed, encrypted answer.

use std::time::Duration;

use base64::prelude::{BASE64_STANDARD, Engine as _};
use rand::RngCore;
use rsa::pkcs8::EncodePublicKey;
use rsa::sha2::Sha256;
use rsa::{Oaep, RsaPrivateKey};
use serde_json::{Value, json};

use crate::{Outcome, keyring};
use crate::identity::Identity;
use crate::proto::Message;
use crate::rfcomm::Channel;
use crate::token;

const SERVICE: &str = "111fab8f-00a2-4935-b6b4-aca388cdd473";
const ANSWER_TIMEOUT: Duration = Duration::from_secs(25);
const ATTEMPTS: u32 = 3;
const TURN_ON_AND_SEND_CREDENTIALS: u64 = 2;
/// The phone's trust check timed out: asking again may work.
const TRUST_TIMEOUT: u64 = 7;
/// The hotspot service itself failed; its response says why.
const SERVICE_ERROR: u64 = 3;

pub struct Network {
    pub name: String,
    pub password: String,
}

fn random_hex(bytes: usize) -> String {
    let mut random = vec![0; bytes];
    rand::rngs::OsRng.fill_bytes(&mut random);
    random.iter().map(|byte| format!("{byte:02x}")).collect()
}

fn request(token: &str) -> Message {
    let mut context = Message::default().text(1, &random_hex(16)).text(3, &random_hex(8));
    for (name, value) in
        [("ypTriggerId", "RequestCredentials"), ("ypScenarioId", "InstantHotspot"), ("isuserinitiated", "False")]
    {
        context = context.message(4, &Message::default().text(1, name).text(2, value));
    }
    Message::default()
        .message(1, &context)
        .message(4, &Message::default().text(1, token))
        .message(5, &Message::default().number(1, TURN_ON_AND_SEND_CREDENTIALS))
}

/// Why the phone cannot share its connection now, by its status number.
fn obstacle(status: u64) -> &'static str {
    match status {
        3 => "airplane mode is on",
        4 => "a policy of the phone forbids it",
        5 | 11 => "the mobile plan does not allow it",
        6 => "data saver is on",
        7 => "the hotspot has no password",
        8 => "it has no hotspot",
        9 => "the SIM card is not ready",
        10 | 12 | 13 => "its Wi-Fi is used for something else",
        14 => "the link to the computer is turned off",
        15 => "the Bluetooth permission is missing",
        _ => "it gave no reason",
    }
}

enum Answer {
    Token(String),
    AskAgain,
}

/// Reads the phone's answer to the request that carried `nonce`.
fn answer(response: &Message, nonce: &str) -> Outcome<Answer> {
    if response.get_number(1) == 0 {
        match response.get_message(2)?.unwrap_or_default().get_number(1) {
            SERVICE_ERROR => {}
            TRUST_TIMEOUT => return Ok(Answer::AskAgain),
            4 | 6 => return Err("the phone does not trust this computer".into()),
            other => return Err(format!("the phone answered with error {other}").into()),
        }
    }
    let hotspot = response.get_message(5)?.ok_or("the phone's answer says nothing about the hotspot")?;
    let reservation = hotspot.get_message(2)?.unwrap_or_default();
    match hotspot.get_number(1) {
        1 => {}
        3 => return Err("the phone does not trust this computer".into()),
        5 => return Err(format!("the phone cannot share its connection: {}", obstacle(reservation.get_number(1))).into()),
        2 => return Err("the phone's hotspot did not start; it may be on already".into()),
        other => return Err(format!("the phone's hotspot answered with status {other}").into()),
    }
    if reservation.get_text(3).as_deref() != Some(nonce) {
        return Err("the phone answered another request".into());
    }
    let token = response.get_message(6)?.and_then(|proof| proof.get_text(1)).ok_or("the phone's answer is not signed")?;
    Ok(Answer::Token(token))
}

/// Name and password are one text; the phone counts the name in UTF-16 units.
fn split(text: &str, name_length: usize) -> Outcome<Network> {
    let units: Vec<u16> = text.encode_utf16().collect();
    let (name, password) = units.split_at_checked(name_length).ok_or("the network's name is cut short")?;
    if !(1..=32).contains(&name.len()) || !(8..=63).contains(&password.len()) {
        return Err("the phone sent an unusable network".into());
    }
    Ok(Network { name: String::from_utf16(name)?, password: String::from_utf16(password)? })
}

fn decrypt(key: &RsaPrivateKey, data: &Value) -> Outcome<Network> {
    let text = |name: &str| match &data[name] {
        Value::String(text) => Ok(text.clone()),
        Value::Number(number) => Ok(number.to_string()),
        _ => Err("the phone sent no network"),
    };
    let secret = BASE64_STANDARD.decode(text("encryptedCredentials")?.trim())?;
    let plain = key.decrypt(Oaep::new::<Sha256>(), &secret).map_err(|_| "the network's password is unreadable")?;
    split(&String::from_utf8(plain)?, text("encryptedSsidLength")?.trim().parse()?)
}

impl Network {
    /// The phone's network as it was last time.
    pub fn remembered() -> Option<Self> {
        let saved = keyring::load("network").ok()??;
        let text = |name: &str| saved[name].as_str().map(str::to_owned);
        Some(Self { name: text("name")?, password: text("password")? })
    }

    pub fn remember(&self) -> Outcome {
        keyring::save("network", &json!({ "name": self.name, "password": self.password }))
    }
}

/// Has the phone (its BlueZ path) turn its hotspot on; returns the network to join.
pub fn turn_on(identity: &Identity, phone: &str) -> Outcome<Network> {
    let key = RsaPrivateKey::new(&mut rand::rngs::OsRng, 2048)?;
    let public = BASE64_STANDARD.encode(key.to_public_key().to_public_key_der()?.as_bytes());
    let mut random = [0; 128];
    rand::rngs::OsRng.fill_bytes(&mut random);
    let nonce = BASE64_STANDARD.encode(random);
    let data = json!({ "publicKey": public, "nonce": nonce, "DCG-Environment": "Prod" });
    let request = request(&token::sign(identity, "hotspot.request", &data)).encode();

    let mut last = "the phone kept asking to wait".into();
    for _ in 0..ATTEMPTS {
        let exchange = || -> Outcome<Message> {
            let mut channel = Channel::open(phone, SERVICE)?;
            channel.send(&request)?;
            loop {
                let message = Message::decode(&channel.receive(ANSWER_TIMEOUT)?)?;
                if let Some(response) = message.get_message(1)? {
                    return Ok(response);
                }
            }
        };
        match exchange() {
            Ok(response) => match answer(&response, &nonce)? {
                Answer::Token(token) => return decrypt(&key, &token::open(identity, "hotspot.response", &token)?),
                Answer::AskAgain => {}
            },
            Err(e) => last = e,
        }
        std::thread::sleep(Duration::from_secs(1));
    }
    Err(last)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn response(status: u64, reservation: &Message) -> Message {
        Message::default()
            .number(1, 1)
            .message(5, &Message::default().number(1, status).message(2, reservation))
            .message(6, &Message::default().text(1, "token"))
    }

    #[test]
    fn only_the_answer_to_this_request_counts() {
        let good = response(1, &Message::default().text(3, "n"));
        assert!(matches!(answer(&good, "n"), Ok(Answer::Token(token)) if token == "token"));
        assert!(answer(&good, "other").is_err());
    }

    #[test]
    fn the_phones_reason_is_told() {
        let refused = response(5, &Message::default().number(1, 3));
        let error = answer(&refused, "n").err().unwrap().to_string();
        assert!(error.contains("airplane mode"), "{error}");
    }

    #[test]
    fn a_name_is_counted_in_utf16_units() {
        let network = split("📱netpassword", 5).unwrap();
        assert_eq!((network.name.as_str(), network.password.as_str()), ("📱net", "password"));
        assert!(split("netshort", 3).is_err());
        assert!(split("net", 9).is_err());
    }
}
