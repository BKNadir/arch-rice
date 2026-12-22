//! Signed tokens (ES384 JWT): how this computer and the phone prove who wrote a message.

use std::time::{SystemTime, UNIX_EPOCH};

use base64::prelude::{BASE64_URL_SAFE_NO_PAD, Engine as _};
use p384::ecdsa::signature::{Signer, Verifier};
use p384::ecdsa::{Signature, SigningKey};
use serde_json::{Value, json};

use crate::Outcome;
use crate::identity::Identity;

/// How far a token's validity reaches around now, and how far two clocks may differ.
const HALF_DAY: i64 = 12 * 60 * 60;

fn now() -> i64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |time| time.as_secs() as i64)
}

fn encode(value: &Value) -> String {
    BASE64_URL_SAFE_NO_PAD.encode(value.to_string())
}

fn decode(part: &str) -> Outcome<Value> {
    Ok(serde_json::from_slice(&BASE64_URL_SAFE_NO_PAD.decode(part)?)?)
}

/// `data` signed by this computer for one use (`scope`).
pub fn sign(identity: &Identity, scope: &str, data: &Value) -> String {
    let now = now();
    let claims = json!({
        "iss": identity.signer,
        "Data": data.to_string(),
        "SourceId": identity.device,
        "Scope": scope,
        "nbf": now - HALF_DAY,
        "exp": now + HALF_DAY,
    });
    seal(&identity.key, &claims)
}

/// Proves to the relay, which sent `nonce`, that this computer holds its sign-in key.
pub fn prove(identity: &Identity, nonce: &str) -> String {
    let now = now();
    let claims = json!({
        "iss": identity.device,
        "Nonce": nonce,
        "Certificate": identity.sign_in_certificate,
        "nbf": now - HALF_DAY,
        "exp": now + HALF_DAY,
    });
    seal(&identity.sign_in_key, &claims)
}

fn seal(key: &SigningKey, claims: &Value) -> String {
    let body = format!("{}.{}", encode(&json!({ "alg": "ES384", "typ": "JWT" })), encode(claims));
    let signature: Signature = key.sign(body.as_bytes());
    format!("{body}.{}", BASE64_URL_SAFE_NO_PAD.encode(signature.to_bytes()))
}

/// The data of a token the phone signed for `scope`; anything else is refused.
pub fn open(identity: &Identity, scope: &str, token: &str) -> Outcome<Value> {
    let (body, signature) = token.rsplit_once('.').ok_or("the phone's token is malformed")?;
    let (header, claims) = body.split_once('.').ok_or("the phone's token is malformed")?;
    if decode(header)?["alg"] != "ES384" {
        return Err("the phone's token has another signature type".into());
    }
    let signature = Signature::from_slice(&BASE64_URL_SAFE_NO_PAD.decode(signature)?)?;
    identity.phone_key.verify(body.as_bytes(), &signature).map_err(|_| "the reply is not signed by the phone")?;

    let claims = decode(claims)?;
    let is = |name: &str, wanted: &str| claims[name].as_str().is_some_and(|value| value.eq_ignore_ascii_case(wanted));
    if !is("iss", &identity.phone_signer) || claims["Scope"] != scope {
        return Err("the phone's token is for something else".into());
    }
    if claims.get("aud").is_some_and(|audience| !audience.is_null()) && !is("aud", &identity.signer) {
        return Err("the phone's token is for another computer".into());
    }
    let expires = claims["exp"].as_i64().ok_or("the phone's token has no end date")?;
    let starts = claims["nbf"].as_i64().unwrap_or(0);
    if now() > expires + HALF_DAY || now() < starts - HALF_DAY {
        return Err("the phone's token is out of date".into());
    }
    Ok(serde_json::from_str(claims["Data"].as_str().unwrap_or("null"))?)
}

#[cfg(test)]
pub mod tests {
    use p384::ecdsa::VerifyingKey;

    use super::*;

    /// A computer and a phone that trust each other, from each one's side.
    pub fn pair() -> (Identity, Identity) {
        let keys = [(); 2].map(|()| SigningKey::random(&mut rand::rngs::OsRng));
        let side = |own: usize, other: usize| Identity {
            device: format!("d{own}"),
            signer: format!("trust_d{own}"),
            key: keys[own].clone(),
            phone_signer: format!("trust_d{other}"),
            phone_key: VerifyingKey::from(&keys[other]),
            phone: format!("d{other}"),
            logical_device: String::new(),
            sign_in_key: keys[own].clone(),
            sign_in_certificate: String::new(),
        };
        (side(0, 1), side(1, 0))
    }

    #[test]
    fn a_token_opens_only_for_its_reader_and_scope() {
        let (computer, phone) = pair();
        let token = sign(&phone, "reply", &json!({ "a": 1 }));
        assert_eq!(open(&computer, "reply", &token).unwrap(), json!({ "a": 1 }));
        assert!(open(&computer, "other", &token).is_err());
        assert!(open(&phone, "reply", &token).is_err());
    }

    #[test]
    fn a_changed_token_is_refused() {
        let (computer, phone) = pair();
        let token = sign(&phone, "reply", &json!({ "a": 1 }));
        let parts: Vec<&str> = token.split('.').collect();
        let mut claims = decode(parts[1]).unwrap();
        claims["Data"] = json!("{\"a\":2}");
        let forged = format!("{}.{}.{}", parts[0], encode(&claims), parts[2]);
        assert!(open(&computer, "reply", &forged).is_err());
    }
}
