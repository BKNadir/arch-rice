//! What this computer tells the phone about itself: its battery and its network. The phone asks at each meeting.

use std::fs;
use std::path::Path;

use crate::proto::Message;

const WIFI: u64 = 1;
const ETHERNET: u64 = 2;

struct Battery {
    percent: u64,
    charging: bool,
}

fn line(path: &Path) -> Option<String> {
    fs::read_to_string(path).ok().map(|text| text.trim().to_owned())
}

/// The computer's own battery, not one of a mouse or a pen.
fn battery(supplies: &Path) -> Option<Battery> {
    fs::read_dir(supplies).ok()?.flatten().map(|entry| entry.path()).find_map(|supply| {
        let own = line(&supply.join("type"))? == "Battery" && line(&supply.join("scope")).is_none_or(|scope| scope != "Device");
        let percent = line(&supply.join("capacity"))?.parse::<u64>().ok()?.min(100);
        let charging = line(&supply.join("status")).is_some_and(|status| status != "Discharging");
        own.then_some(Battery { percent, charging })
    })
}

/// The signal of the first Wi-Fi card in use, in dBm, from the kernel's table.
fn signal(table: &str) -> Option<i32> {
    table.lines().skip(2).find_map(|row| {
        let level: f32 = row.split_whitespace().nth(3)?.parse().ok()?;
        (level < 0.0).then_some(level as i32)
    })
}

/// 0 to 4 bars.
fn bars(signal: i32) -> u64 {
    ((signal + 100) * 4 / 45).clamp(0, 4) as u64
}

fn describe(battery: Option<Battery>, signal: Option<i32>, wired: bool) -> Message {
    let state = match battery {
        Some(battery) => Message::default().number(1, battery.percent).number(2, battery.charging.into()),
        // No battery is -1.
        None => Message::default().number(1, u64::MAX),
    };
    let state = match signal {
        Some(signal) => state.number(11, bars(signal)).number(16, WIFI),
        None if wired => state.number(16, ETHERNET),
        None => state,
    };
    Message::default().number(1, 1).message(2, &state)
}

/// This computer's state, as the answer the phone expects.
pub fn answer() -> Message {
    let signal = fs::read_to_string("/proc/net/wireless").ok().and_then(|table| signal(&table));
    // Being asked at all means there is a network.
    describe(battery(Path::new("/sys/class/power_supply")), signal, true)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_signal_is_read_from_the_table() {
        let table = "Inter-| sta-|\n face | tus |\n  wlo1: 0000   38.  -72.  -256        0      0\n";
        assert_eq!(signal(table), Some(-72));
        assert_eq!(signal("Inter-|\n face |\n"), None);
        assert_eq!([bars(-120), bars(-100), bars(-72), bars(-55), bars(-30)], [0, 0, 2, 4, 4]);
    }

    #[test]
    fn a_state_has_its_known_bytes() {
        let laptop = describe(Some(Battery { percent: 73, charging: true }), Some(-50), true).encode();
        assert_eq!(laptop, [8, 1, 18, 9, 8, 73, 16, 1, 88, 4, 128, 1, 1]);
        let desktop = describe(None, None, true).encode();
        assert_eq!(desktop, [8, 1, 18, 14, 8, 255, 255, 255, 255, 255, 255, 255, 255, 255, 1, 128, 1, 2]);
    }
}
