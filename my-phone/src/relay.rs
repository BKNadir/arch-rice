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

fn hex(bytes: usize) -> String {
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

    fn post(&self, path: &str, account: &str, body: &Value) -> Outcome<Value> {
        let mut request = ureq::post(format!("{BASE}{path}"))
            .config()
            .http_status_as_error(false)
            .timeout_global(Some(TIMEOUT))
            .build()
            .header("AuthorizationPortal", "MSM")
            .header("Authorization", format!("Bearer {account}"))
            .header("Authorization-Type", "MSA")
            .header("UserIdentityType", "MSA")
            .header("UserIdentityToken", account);
        for (name, value) in self.headers() {
            request = request.header(name, value);
        }
        let mut reply = request.send_json(body)?;
        let text = reply.body_mut().read_to_string()?;
        if !reply.status().is_success() {
            let text: String = text.chars().take(200).collect();
            return Err(format!("the relay refused {path}: {} {text}", reply.status()).into());
        }
        Ok(serde_json::from_str(&text)?)
    }

    /// Signs in to the relay; returns its access token.
    pub fn sign_in(&self) -> Outcome<String> {
        let account = Account::load()?.token(SCOPE, CLIENT)?;
        let answer = self.post("Auth/GenerateNonce?api-version=1.1.0", &account, &json!({ "deviceId": self.identity.device }))?;
        let nonce = answer["nonce"].as_str().ok_or("the relay sent no nonce")?;
        let proof = token::prove(&self.identity, nonce);
        let answer = self.post("Auth/SignIn?api-version=1.1.0", &account, &json!({ "certificateJWT": proof }))?;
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
