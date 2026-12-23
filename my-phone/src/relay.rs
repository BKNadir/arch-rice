//! The relay between this computer and the phone over the internet. This part signs in to it.

use std::time::Duration;

use rand::RngCore;
use serde_json::{Value, json};

use crate::Outcome;
use crate::account::Account;
use crate::identity::Identity;
use crate::token;

const BASE: &str = "https://dcg.microsoft.com/";
pub const SCOPE: &str = "service::msatoken.dcg.microsoft.com::MBI_SSL";
pub const CLIENT: &str = "8CF55838-E496-42C5-829B-F8D6945288F3";
pub const SYSTEM_VERSION: &str = "10.0.26100";
const TIMEOUT: Duration = Duration::from_secs(30);

/// What this computer says it runs.
pub struct App {
    pub kind: &'static str,
    /// The id it signs in to the account with.
    pub client: &'static str,
    package: &'static str,
    pub version: &'static str,
    /// What it tells the phone it can do.
    pub capabilities: &'static [&'static str],
    /// Whether waking the phone starts a new session there.
    fresh: bool,
}

pub const MAIN: App = App {
    kind: "PL",
    client: CLIENT,
    package: "Microsoft.YourPhone_8wekyb3d8bbwe",
    version: "1.26102.185.0",
    capabilities: &["UNLINKABLE_V1", "UNLINKABLE_V2"],
    fresh: false,
};

pub const COMPANION: App = App {
    kind: "WEA",
    client: "ca3b40e4-3001-4842-8f21-49c0045404f8",
    package: "MicrosoftWindows.CrossDevice_cw5n1h2txyewy",
    version: "1.26102.73.0",
    capabilities: &["DEVICE_STATUS", "UNLINKABLE_V1", "FILE_TRANSFER"],
    fresh: true,
};

/// The relay's services, as this computer calls them; they only serve the clients they know.
pub struct Service {
    app: &'static App,
    logical_device: String,
    session: String,
}

/// Who a request comes from.
#[derive(Clone, Copy)]
pub enum Access<'a> {
    /// The account's owner.
    Owner(&'a str),
    /// The account's owner, proving who they are to the sign-in service.
    OwnerProof(&'a str),
    /// The account's owner on this computer, which holds the relay's own access.
    Computer { owner: &'a str, relay: &'a str },
    /// This computer, by the relay's own access.
    Relay(&'a str),
}

/// The relay for a linked computer.
pub struct Client {
    pub identity: Identity,
    service: Service,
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

impl Service {
    pub fn new(logical_device: String, app: &'static App) -> Self {
        Self { app, logical_device, session: guid() }
    }

    fn headers(&self) -> Vec<(&'static str, String)> {
        let span = hex(8);
        let state = format!("yppHttpParent={span}");
        vec![
            ("DCG-LogicalDeviceId", self.logical_device.clone()),
            ("DCG-AppVersion", self.app.version.into()),
            ("DCG-AppId", self.app.package.into()),
            ("DCG-SessionId", self.session.clone()),
            ("DCG-RingName", "Public".into()),
            ("DCG-OS", "Windows".into()),
            ("DCG-OSVersion", SYSTEM_VERSION.into()),
            ("traceparent", format!("00-{}-{span}-00", hex(16))),
            ("tracestate", state.clone()),
            ("DCG-TraceState", state),
        ]
    }

    /// Calls the service at `path`; `Null` when it has nothing to say.
    pub fn call(&self, method: &str, path: &str, access: Access, body: Option<&Value>) -> Outcome<Value> {
        let mut request = ureq::http::Request::builder()
            .method(method)
            .uri(format!("{BASE}{path}"))
            .header("AuthorizationPortal", "MSM");
        for (name, value) in self.headers() {
            request = request.header(name, value);
        }
        let bearer = match access {
            Access::Owner(owner) | Access::OwnerProof(owner) | Access::Computer { owner, .. } => {
                request = request.header("Authorization-Type", "MSA");
                owner
            }
            Access::Relay(relay) => relay,
        };
        request = request.header("Authorization", format!("Bearer {bearer}"));
        match access {
            Access::OwnerProof(owner) => {
                request = request.header("UserIdentityType", "MSA").header("UserIdentityToken", owner);
            }
            Access::Computer { relay, .. } => request = request.header("Dcg-Token", relay),
            Access::Owner(_) | Access::Relay(_) => {}
        }
        let text = body.map(Value::to_string).unwrap_or_default();
        if body.is_some() {
            request = request.header("Content-Type", "application/json");
        }
        let agent: ureq::Agent =
            ureq::Agent::config_builder().http_status_as_error(false).timeout_global(Some(TIMEOUT)).build().into();
        let mut reply = if method == "GET" { agent.run(request.body(())?)? } else { agent.run(request.body(text)?)? };
        let text = reply.body_mut().read_to_string()?;
        if !reply.status().is_success() {
            let path = path.split('?').next().unwrap_or(path);
            let text: String = text.chars().take(200).collect();
            return Err(format!("the relay refused {path}: {} {text}", reply.status()).into());
        }
        if text.trim().is_empty() {
            return Ok(Value::Null);
        }
        Ok(serde_json::from_str(&text)?)
    }

    /// Signs this computer in to the relay; `prove` signs the relay's one-time text.
    pub fn enter(&self, owner: &str, action: &str, device: &str, prove: impl Fn(&str) -> String) -> Outcome<String> {
        let owner = Access::OwnerProof(owner);
        let answer = self.call("POST", "Auth/GenerateNonce?api-version=1.1.0", owner, Some(&json!({ "deviceId": device })))?;
        let proof = prove(answer["nonce"].as_str().ok_or("the relay sent no nonce")?);
        let path = format!("Auth/{action}?api-version=1.1.0");
        let answer = self.call("POST", &path, owner, Some(&json!({ "certificateJWT": proof })))?;
        Ok(answer["accessToken"].as_str().ok_or("the relay sent no access")?.to_owned())
    }
}

impl Client {
    pub fn new(identity: Identity, app: &'static App) -> Self {
        Self { service: Service::new(identity.logical_device.clone(), app), identity }
    }

    /// Which of this computer's two places on the account this is.
    pub fn kind(&self) -> &'static str {
        self.service.app.kind
    }

    /// Asks the relay to wake the phone, so that it joins the hub of `region`.
    pub fn wake(&self, access: &str, region: Option<&str>, ttl: Duration, urgent: bool) -> Outcome {
        let fresh = if self.service.app.fresh { "True" } else { "False" };
        let mut data = json!({
            "DCG-Environment": "Prod",
            "IgnoreDeviceDisabledStatus": fresh,
            "DCG-RequestNewSession": fresh,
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
        self.service.call("POST", "Dispatcher/Wake?api-version=1.5.0", Access::Relay(access), Some(&body)).map(|_| ())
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
        let mut headers = self.service.headers();
        headers.push(("DCG-PartnerId", self.identity.phone.clone()));
        headers.push(("DCG-HeartBeatFrequency", "15".into()));
        headers
    }

    /// Signs in to the relay; returns its access token.
    pub fn sign_in(&self) -> Outcome<String> {
        let owner = Account::load()?.token(SCOPE, self.service.app.client)?;
        let own = &self.identity;
        self.service.enter(&owner, "SignIn", &own.device, |nonce| {
            token::prove(&own.device, &own.sign_in_key, &own.sign_in_certificate, nonce)
        })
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
