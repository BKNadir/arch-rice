//! What the user chose, in `~/.config/my-phone/settings.json`.

use std::path::PathBuf;
use std::sync::{Mutex, PoisonError};

use serde_json::{Map, Value, json};

use crate::Outcome;

/// Every choice, on or off, with what it is at first.
const CHOICES: &[(&str, bool)] = &[("clipboard", true), ("banners", true)];

pub struct Settings {
    path: PathBuf,
    values: Mutex<Map<String, Value>>,
}

impl Settings {
    pub fn load() -> Outcome<Self> {
        let config = std::env::var_os("XDG_CONFIG_HOME")
            .map(PathBuf::from)
            .or_else(|| Some(PathBuf::from(std::env::var_os("HOME")?).join(".config")))
            .ok_or("HOME is not set")?;
        Ok(Self::at(config.join("my-phone/settings.json")))
    }

    fn at(path: PathBuf) -> Self {
        let saved: Value = std::fs::read(&path).ok().and_then(|text| serde_json::from_slice(&text).ok()).unwrap_or_default();
        let choice = |(name, first): &(&str, bool)| ((*name).to_owned(), json!(saved[*name].as_bool().unwrap_or(*first)));
        Self { path, values: Mutex::new(CHOICES.iter().map(choice).collect()) }
    }

    pub fn is_on(&self, name: &str) -> bool {
        self.values.lock().unwrap_or_else(PoisonError::into_inner).get(name) == Some(&json!(true))
    }

    pub fn json(&self) -> Value {
        json!(*self.values.lock().unwrap_or_else(PoisonError::into_inner))
    }

    pub fn set(&self, name: &str, on: bool) -> Outcome {
        let mut values = self.values.lock().unwrap_or_else(PoisonError::into_inner);
        *values.get_mut(name).ok_or("unknown setting")? = json!(on);
        std::fs::create_dir_all(self.path.parent().ok_or("the settings have no folder")?)?;
        std::fs::write(&self.path, format!("{:#}\n", json!(*values)))?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_choice_is_kept() {
        let path = std::env::temp_dir().join(format!("my-phone-settings-{}", std::process::id()));
        let settings = Settings::at(path.clone());
        assert!(settings.is_on("clipboard"));
        settings.set("clipboard", false).unwrap();
        assert!(!Settings::at(path.clone()).is_on("clipboard"));
        assert!(settings.set("unknown", true).is_err());
        std::fs::remove_file(path).unwrap();
    }
}
