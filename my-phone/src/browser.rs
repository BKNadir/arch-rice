//! Signing in to the Microsoft account in the user's own browser: this computer shows a short code, the
//! user types it on Microsoft's page, and the account service hands over the tokens.

use std::time::{Duration, Instant};

use serde_json::{Value, json};

use crate::Outcome;

const CODE: &str = "https://login.live.com/oauth20_connect.srf";
const TOKEN: &str = "https://login.live.com/oauth20_token.srf";
const SLOWER: Duration = Duration::from_secs(5);

/// What the user has to type, and where.
pub struct Code {
    pub code: String,
    pub address: String,
    device: String,
    pause: Duration,
    until: Instant,
}

pub struct Tokens {
    pub access: String,
    /// Gives new tokens later, without the user.
    refresh: String,
}

impl Tokens {
    /// What the keyring keeps.
    pub fn saved(&self) -> Value {
        json!({ "refreshToken": self.refresh })
    }
}

fn post(address: &str, form: &[(&str, &str)]) -> Outcome<Value> {
    let mut reply = ureq::post(address)
        .config()
        .http_status_as_error(false)
        .timeout_global(Some(Duration::from_secs(30)))
        .build()
        .send_form(form.iter().copied())?;
    Ok(reply.body_mut().read_json()?)
}

/// The scope that also asks for a lasting token.
fn lasting(scope: &str) -> String {
    format!("{scope} offline_access")
}

pub fn ask(scope: &str, client: &str) -> Outcome<Code> {
    let answer = post(CODE, &[("client_id", client), ("scope", &lasting(scope)), ("response_type", "device_code")])?;
    let text = |name: &str| answer[name].as_str().map(str::to_owned).ok_or("the account service gave no code");
    Ok(Code {
        code: text("user_code")?,
        address: text("verification_uri")?,
        device: text("device_code")?,
        pause: Duration::from_secs(answer["interval"].as_u64().unwrap_or(5).max(1)),
        until: Instant::now() + Duration::from_secs(answer["expires_in"].as_u64().unwrap_or(900)),
    })
}

/// The tokens in an answer; `None` while the user has not finished.
fn tokens(answer: &Value, earlier: Option<&str>) -> Outcome<Option<Tokens>> {
    if let Some(access) = answer["access_token"].as_str() {
        let refresh = answer["refresh_token"].as_str().or(earlier).ok_or("the account gave no lasting sign-in")?;
        return Ok(Some(Tokens { access: access.to_owned(), refresh: refresh.to_owned() }));
    }
    match answer["error"].as_str().unwrap_or_default() {
        "authorization_pending" | "slow_down" => Ok(None),
        "authorization_declined" | "access_denied" => Err("the sign-in was declined".into()),
        "expired_token" | "code_expired" => Err("the sign-in code has expired".into()),
        "invalid_grant" => Err("the Microsoft sign-in has expired".into()),
        other => Err(format!("the Microsoft account refused: {other}").into()),
    }
}

impl Code {
    /// Waits for the user; `go_on` is asked before each step, and stops the wait with its error.
    pub fn wait(mut self, client: &str, go_on: impl Fn() -> Outcome) -> Outcome<Tokens> {
        let form = [
            ("client_id", client),
            ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"),
            ("device_code", &self.device),
        ];
        while Instant::now() < self.until {
            std::thread::sleep(self.pause);
            go_on()?;
            // A lost connection for a moment must not end the sign-in.
            let Ok(answer) = post(TOKEN, &form) else { continue };
            if answer["error"] == "slow_down" {
                self.pause += SLOWER;
            }
            if let Some(tokens) = tokens(&answer, None)? {
                return Ok(tokens);
            }
        }
        Err("the sign-in code has expired".into())
    }
}

pub fn renew(refresh: &str, scope: &str, client: &str) -> Outcome<Tokens> {
    let scope = lasting(scope);
    let form = [("client_id", client), ("grant_type", "refresh_token"), ("scope", &scope), ("refresh_token", refresh)];
    tokens(&post(TOKEN, &form)?, Some(refresh))?.ok_or_else(|| "the Microsoft account did not answer".into())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_answer_is_a_wait_a_token_or_a_refusal() {
        assert!(tokens(&json!({ "error": "authorization_pending" }), None).unwrap().is_none());
        assert!(tokens(&json!({ "error": "expired_token" }), None).is_err());
        let first = tokens(&json!({ "access_token": "a", "refresh_token": "r" }), None).unwrap().unwrap();
        assert_eq!((first.access.as_str(), first.saved()), ("a", json!({ "refreshToken": "r" })));
        let later = tokens(&json!({ "access_token": "b" }), Some("r")).unwrap().unwrap();
        assert_eq!(later.saved(), json!({ "refreshToken": "r" }));
    }
}
