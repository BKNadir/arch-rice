//! Who this computer is to the phone: its signing key and the phone's certificate, kept in the session's
//! keyring.

use base64::prelude::{BASE64_STANDARD, Engine as _};
use p384::ecdsa::{SigningKey, VerifyingKey};
use p384::pkcs8::{DecodePrivateKey, DecodePublicKey};
use serde_json::Value;
use x509_cert::Certificate;
use x509_cert::der::{Decode, Encode};

use crate::{Outcome, keyring};

pub struct Identity {
    /// This computer's id, and the name it signs with.
    pub device: String,
    pub signer: String,
    pub key: SigningKey,
    /// The phone's signing name and key.
    pub phone_signer: String,
    pub phone_key: VerifyingKey,
    /// The phone's id on the relay.
    pub phone: String,
    pub logical_device: String,
    /// The key this computer signs in to the relay with, and its certificate (base64).
    pub sign_in_key: SigningKey,
    pub sign_in_certificate: String,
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
        let saved = keyring::load("identity")?.ok_or("this computer is not linked to the phone yet")?;
        let text = |name: &str| saved[name].as_str().map(str::to_owned).ok_or("a saved name is missing");
        Ok(Self {
            device: text("device")?,
            signer: text("signer")?,
            key: SigningKey::from_pkcs8_der(&decoded(&saved["key"])?)?,
            phone_signer: text("phoneSigner")?,
            phone_key: certificate_key(&decoded(&saved["phoneCertificate"])?)?,
            phone: text("phone")?,
            logical_device: text("logicalDevice")?,
            sign_in_key: SigningKey::from_pkcs8_der(&decoded(&saved["signInKey"])?)?,
            sign_in_certificate: text("signInCertificate")?,
        })
    }
}
