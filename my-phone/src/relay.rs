//! The relay between this computer and the phone over the internet. This part signs in to it.

use std::time::Duration;

use rand::RngCore;
use serde_json::{Value, json};

use crate::Outcome;
use crate::account::Account;
use crate::identity::Identity;
use crate::token;

const BASE: &str = "https://dcg.microsoft.com/";
const SCOPE: &str = "service::msatoken.dcg.microsoft.com::MBI_SSL";
const CLIENT: &str = "8CF55838-E496-42C5-829B-F8D6945288F3";
const TIMEOUT: Duration = Duration::from_secs(30);

/// What a request says about this computer; the relay only serves the clients it knows.
pub struct Client {
    pub identity: Identity,
    session: String,
}

pub fn hex(bytes: usize) -> String {
    let mut random = vec![0; bytes];
    rand::rngs::OsRng.fill_bytes(&mut random);
    // A trace id may hold no zero byte.
    random.iter().map(|byte| format!("{:02x}", byte.max(&1))).collect()
}

/// A random id in the usual 8-4-4-4-12 form.
pub fn guid() -> String {
    let mut id = hex(16);
    id.replace_range(12..13, "4");
    id.replace_range(16..17, "a");
    for at in [20, 16, 12, 8] {
        id.insert(at, '-');
    }
    id
}

/// `text` as part of an address.
fn escape(text: &str) -> String {
    text.bytes()
        .map(|byte| match byte {
            b'a'..=b'z' | b'A'..=b'Z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => char::from(byte).to_string(),
            byte => format!("%{byte:02X}"),
        })
        .collect()
}

impl Client {
    pub fn new(identity: Identity) -> Self {
        Self { identity, session: guid() }
    }

    pub fn headers(&self) -> Vec<(&'static str, String)> {
        let span = hex(8);
        let state = format!("yppHttpParent={span}");
        vec![
            ("DCG-LogicalDeviceId", self.identity.logical_device.clone()),
            ("DCG-AppVersion", "1.26102.185.0".into()),
            ("DCG-AppId", "Microsoft.YourPhone_8wekyb3d8bbwe".into()),
            ("DCG-SessionId", self.session.clone()),
            ("DCG-RingName", "Public".into()),
            ("DCG-OS", "Windows".into()),
            ("DCG-OSVersion", "10.0.26100".into()),
            ("traceparent", format!("00-{}-{span}-00", hex(16))),
            ("tracestate", state.clone()),
            ("DCG-TraceState", state),
        ]
    }

    /// Sends a request as the account's owner, or with the relay's own access when `relay` is set.
    fn post(&self, path: &str, access: &str, relay: bool, body: &Value) -> Outcome<Value> {
        let mut request = ureq::post(format!("{BASE}{path}"))
            .config()
            .http_status_as_error(false)
            .timeout_global(Some(TIMEOUT))
            .build()
            .header("AuthorizationPortal", "MSM")
            .header("Authorization", format!("Bearer {access}"));
        if !relay {
            request = request
                .header("Authorization-Type", "MSA")
                .header("UserIdentityType", "MSA")
                .header("UserIdentityToken", access);
        }
        for (name, value) in self.headers() {
            request = request.header(name, value);
        }
        let mut reply = request.send_json(body)?;
        let text = reply.body_mut().read_to_string()?;
        if !reply.status().is_success() {
            let text: String = text.chars().take(200).collect();
            return Err(format!("the relay refused {path}: {} {text}", reply.status()).into());
        }
        if text.trim().is_empty() {
            return Ok(Value::Null);
        }
        Ok(serde_json::from_str(&text)?)
    }

    /// Asks the relay to wake the phone, so that it joins the hub of `region`.
    pub fn wake(&self, access: &str, region: Option<&str>, ttl: Duration, urgent: bool) -> Outcome {
        let mut data = json!({
            "DCG-Environment": "Prod",
            "IgnoreDeviceDisabledStatus": "False",
            "DCG-RequestNewSession": "False",
        });
        if let Some(region) = region {
            data["DCG-HubRegion"] = json!(region);
        }
        data["DCG-CryptoWakeJwt"] = json!(token::sign(&self.identity, "wake", &data));
        let body = json!({
            "deviceId": self.identity.phone,
            "ttl": ttl.as_secs(),
            "priority": if urgent { "high" } else { "normal" },
            "collapseKey": "YPPWake",
            "data": data,
        });
        self.post("Dispatcher/Wake?api-version=1.5.0", access, true, &body).map(|_| ())
    }

    /// Asks the hub for a connection; returns its WebSocket address and the access to open it with.
    pub fn negotiate(&self, access: &str) -> Outcome<(String, String)> {
        let (mut hub, mut access) = (format!("{BASE}relayhub/"), access.to_owned());
        for _ in 0..4 {
            let (path, query) = hub.split_once('?').unwrap_or((&hub, ""));
            let join = if query.is_empty() { "" } else { "&" };
            let address = format!("{}/negotiate?{query}{join}negotiateVersion=1", path.trim_end_matches('/'));
            let mut request = ureq::post(address)
                .config()
                .http_status_as_error(false)
                .timeout_global(Some(TIMEOUT))
                .build()
                .header("Authorization", format!("Bearer {access}"));
            for (name, value) in self.hub_headers() {
                request = request.header(name, value);
            }
            let mut reply = request.send_empty()?;
            if !reply.status().is_success() {
                return Err(format!("the hub refused the connection: {}", reply.status()).into());
            }
            let answer: Value = reply.body_mut().read_json()?;
            if let Some(next) = answer["url"].as_str() {
                if let Some(token) = answer["accessToken"].as_str() {
                    access = token.to_owned();
                }
                hub = next.to_owned();
                continue;
            }
            let id = answer["connectionToken"].as_str().or(answer["connectionId"].as_str());
            let id = id.ok_or("the hub gave no connection")?;
            let socket = hub.replacen("http", "ws", 1);
            let join = if hub.contains('?') { '&' } else { '?' };
            return Ok((format!("{socket}{join}id={}", escape(id)), access));
        }
        Err("the hub redirects without end".into())
    }

    pub fn hub_headers(&self) -> Vec<(&'static str, String)> {
        let mut headers = self.headers();
        headers.push(("DCG-PartnerId", self.identity.phone.clone()));
        headers.push(("DCG-HeartBeatFrequency", "15".into()));
        headers
    }

    /// Signs in to the relay; returns its access token.
    pub fn sign_in(&self) -> Outcome<String> {
        let account = Account::load()?.token(SCOPE, CLIENT)?;
        let answer = self.post("Auth/GenerateNonce?api-version=1.1.0", &account, false, &json!({ "deviceId": self.identity.device }))?;
        let nonce = answer["nonce"].as_str().ok_or("the relay sent no nonce")?;
        let proof = token::prove(&self.identity, nonce);
        let answer = self.post("Auth/SignIn?api-version=1.1.0", &account, false, &json!({ "certificateJWT": proof }))?;
        Ok(answer["accessToken"].as_str().ok_or("the relay sent no access")?.to_owned())
    }
}

#[cfg(test)]
mod tests {
    use super::guid;

    #[test]
    fn an_id_has_the_usual_form() {
        let id = guid();
        let lengths: Vec<usize> = id.split('-').map(str::len).collect();
        assert_eq!(lengths, [8, 4, 4, 4, 12]);
        assert_eq!(id.as_bytes()[14], b'4');
    }
}
