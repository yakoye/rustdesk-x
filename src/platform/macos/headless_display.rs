use hbb_common::{bail, config::Config, log, ResultType};

const OPTION: &str = "macos-headless-display";
static CONTROL: std::sync::Mutex<()> = std::sync::Mutex::new(());

extern "C" {
    fn MacHeadlessDisplayAvailable() -> bool;
    fn MacHeadlessDisplayNeeded() -> i32;
    fn MacHeadlessDisplayID() -> u32;
    fn MacHeadlessDisplaySetEnabled(enabled: bool) -> i32;
}

pub fn enabled() -> bool {
    Config::get_option(OPTION) == "Y"
}

pub fn set_enabled(on: bool) -> ResultType<()> {
    let _control = CONTROL.lock().unwrap();
    let result = unsafe { MacHeadlessDisplaySetEnabled(on) };
    if result < 0 {
        bail!(
            "{}",
            match result {
                -1 => "macOS virtual display API is unavailable",
                -2 => "A physical or another virtual display is present; keep it unchanged",
                -3 => "Cannot enumerate macOS displays",
                _ => "macOS could not create or configure the virtual display",
            }
        );
    }
    Config::set_option(
        OPTION.to_owned(),
        if on { "Y".to_owned() } else { String::new() },
    );
    Ok(())
}

pub fn ensure_if_enabled() {
    let _control = CONTROL.lock().unwrap();
    if !enabled() {
        return;
    }
    let result = unsafe { MacHeadlessDisplaySetEnabled(true) };
    // Another display is not an error: preserve physical and third-party screens.
    if result < 0 && result != -2 {
        hbb_common::throttled_log!(
            std::time::Duration::from_secs(30),
            warn,
            "Cannot restore RustDesk headless display: {}",
            result
        );
    }
}

pub fn platform_additions() -> serde_json::Map<String, serde_json::Value> {
    let mut result = serde_json::Map::new();
    result.insert(
        "macos_headless_display".into(),
        serde_json::json!({
            "available": unsafe { MacHeadlessDisplayAvailable() },
            "enabled": enabled(),
            "active": unsafe { MacHeadlessDisplayID() } != 0,
            "headless": unsafe { MacHeadlessDisplayNeeded() } == 1,
        }),
    );
    result
}
