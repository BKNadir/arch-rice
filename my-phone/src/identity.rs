//! Who this computer is to the phone: its signing key and the phone's certificate, kept in the session's
//! keyring.

use std::str::FromStr;
use std::time::{Duration, SystemTime};

use base64::prelude::{BASE64_STANDARD, Engine as _};
use p384::ecdsa::{DerSignature, SigningKey, VerifyingKey};
use p384::pkcs8::{DecodePrivateKey, DecodePublicKey};
use rand::RngCore;
use serde_json::Value;
use x509_cert::Certificate;
use x509_cert::builder::{Builder, CertificateBuilder, Profile};
use x509_cert::der::{Decode, Encode};
use x509_cert::ext::pkix::{BasicConstraints, KeyUsage, KeyUsages};
use x509_cert::name::Name;
use x509_cert::serial_number::SerialNumber;
use x509_cert::spki::SubjectPublicKeyInfoOwned;
use x509_cert::time::{Time, Validity};

use crate::{Outcome, keyring};

/// How long a certificate lasts, and how much earlier it starts, for clocks that differ.
const VALIDITY: Duration = Duration::from_secs(365 * 24 * 60 * 60);
const EARLIER: Duration = Duration::from_secs(12 * 60 * 60);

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

/// A new key and its certificate, which only says whose key it is (`name`).
pub fn new_key(name: &str) -> Outcome<(SigningKey, Vec<u8>)> {
    let key = SigningKey::random(&mut rand::rngs::OsRng);
    let now = SystemTime::now();
    let validity =
        Validity { not_before: Time::try_from(now - EARLIER)?, not_after: Time::try_from(now + VALIDITY)? };
    // A serial number is positive and never starts with a zero byte.
    let mut serial = [0; 16];
    rand::rngs::OsRng.fill_bytes(&mut serial);
    serial[0] = serial[0] & 0x7f | 0x40;
    let mut builder = CertificateBuilder::new(
        Profile::Manual { issuer: None },
        SerialNumber::new(&serial)?,
        validity,
        Name::from_str(&format!("CN={name}"))?,
        SubjectPublicKeyInfoOwned::from_key(*key.verifying_key())?,
        &key,
    )?;
    builder.add_extension(&BasicConstraints { ca: false, path_len_constraint: None })?;
    builder.add_extension(&KeyUsage(KeyUsages::DigitalSignature.into()))?;
    let certificate = builder.build::<DerSignature>()?.to_der()?;
    Ok((key, certificate))
}

/// The key in an X.509 certificate.
pub fn certificate_key(der: &[u8]) -> Outcome<VerifyingKey> {
    let certificate = Certificate::from_der(der)?;
    let info = certificate.tbs_certificate.subject_public_key_info.to_der()?;
    Ok(VerifyingKey::from_public_key_der(&info)?)
}

impl Identity {
    pub fn load() -> Outcome<Self> {
        Self::named("identity")?.ok_or_else(|| "this computer is not linked to the phone yet".into())
    }

    /// The identity saved as `name`, if there is one.
    pub fn named(name: &str) -> Outcome<Option<Self>> {
        keyring::load(name)?.map(|saved| Self::read(&saved)).transpose()
    }

    pub fn read(saved: &Value) -> Outcome<Self> {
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_new_certificate_holds_its_key_and_name() {
        let (key, certificate) = new_key("trust_d1").unwrap();
        assert_eq!(certificate_key(&certificate).unwrap(), *key.verifying_key());
        let certificate = Certificate::from_der(&certificate).unwrap().tbs_certificate;
        assert_eq!(certificate.subject.to_string(), "CN=trust_d1");
        assert_eq!(certificate.issuer, certificate.subject);
    }
}
