//! Who this computer is to the phone: its signing key and the phone's certificate, kept in the session's
//! keyring.

use std::collections::HashMap;

use base64::prelude::{BASE64_STANDARD, Engine as _};
use p384::ecdsa::{SigningKey, VerifyingKey};
use p384::pkcs8::{DecodePrivateKey, DecodePublicKey};
use serde_json::Value;
use x509_cert::Certificate;
use x509_cert::der::{Decode, Encode};
use zbus::blocking::{Connection, Proxy};
use zbus::zvariant::{OwnedObjectPath, OwnedValue, Value as Variant};

use crate::Outcome;

const SECRETS: &str = "org.freedesktop.secrets";
/// The keyring item that holds the link with the phone, as one JSON object.
const ITEM: [(&str, &str); 2] = [("application", "my-phone"), ("item", "identity")];

pub struct Identity {
    /// This computer's id, and the name it signs with.
    pub device: String,
    pub signer: String,
    pub key: SigningKey,
    /// The phone's signing name and key.
    pub phone_signer: String,
    pub phone_key: VerifyingKey,
}

/// Reads the saved link; the keyring may ask the user to unlock it, which is left to them.
fn saved() -> Outcome<Value> {
    type Secret = (OwnedObjectPath, Vec<u8>, Vec<u8>, String);
    let bus = Connection::session()?;
    let service = Proxy::new(&bus, SECRETS, "/org/freedesktop/secrets", "org.freedesktop.Secret.Service")?;
    let (_, session): (OwnedValue, OwnedObjectPath) = service.call("OpenSession", &("plain", Variant::from("")))?;
    let (open, locked): (Vec<OwnedObjectPath>, Vec<OwnedObjectPath>) =
        service.call("SearchItems", &(HashMap::from(ITEM),))?;
    let item = open.first().ok_or(match locked.is_empty() {
        true => "this computer is not linked to the phone yet",
        false => "the keyring is locked",
    })?;
    let item = Proxy::new(&bus, SECRETS, item, "org.freedesktop.Secret.Item")?;
    let (secret,): (Secret,) = item.call_method("GetSecret", &(session,))?.body().deserialize()?;
    Ok(serde_json::from_slice(&secret.2)?)
}

fn decoded(value: &Value) -> Outcome<Vec<u8>> {
    Ok(BASE64_STANDARD.decode(value.as_str().ok_or("a saved value is missing")?)?)
}

/// The key in an X.509 certificate.
fn certificate_key(der: &[u8]) -> Outcome<VerifyingKey> {
    let certificate = Certificate::from_der(der)?;
    let info = certificate.tbs_certificate.subject_public_key_info.to_der()?;
    Ok(VerifyingKey::from_public_key_der(&info)?)
}

impl Identity {
    pub fn load() -> Outcome<Self> {
        let saved = saved()?;
        let text = |name: &str| saved[name].as_str().map(str::to_owned).ok_or("a saved name is missing");
        Ok(Self {
            device: text("device")?,
            signer: text("signer")?,
            key: SigningKey::from_pkcs8_der(&decoded(&saved["key"])?)?,
            phone_signer: text("phoneSigner")?,
            phone_key: certificate_key(&decoded(&saved["phoneCertificate"])?)?,
        })
    }
}
