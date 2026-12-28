use super::{
    mapping::{Config, Engine, Output},
    *,
};
use crate::client::Interface;

pub const OPTION: &str = "custom-keyboard-mapping-v1";

#[derive(Default)]
pub struct Runtime {
    config: String,
    mode: String,
    engine: Option<Engine>,
    originals: HashMap<String, Event>,
    altgr: bool,
    passthrough: HashMap<String, Event>,
}

fn source(key: Key, scan: u32) -> String {
    match key {
        Key::ControlLeft => "ctrl_left".into(),
        Key::ControlRight => "ctrl_right".into(),
        Key::MetaLeft => "win_left".into(),
        Key::MetaRight => "win_right".into(),
        Key::Alt => "alt_left".into(),
        Key::AltGr => "alt_right".into(),
        Key::ShiftLeft => "shift_left".into(),
        Key::ShiftRight => "shift_right".into(),
        Key::Home => "home".into(),
        Key::End => "end".into(),
        Key::PageUp => "page_up".into(),
        Key::PageDown => "page_down".into(),
        Key::Insert => "insert".into(),
        Key::Delete => "delete".into(),
        Key::Backspace => "backspace".into(),
        Key::Tab => "tab".into(),
        Key::LeftArrow => "left".into(),
        Key::RightArrow => "right".into(),
        Key::UpArrow => "up".into(),
        Key::DownArrow => "down".into(),
        Key::F4 => "f4".into(),
        Key::KeyF => "f".into(),
        Key::KeyY => "y".into(),
        Key::KeyC => "c".into(),
        Key::KeyV => "v".into(),
        _ => format!("scan_{scan}"),
    }
}

fn original_target(key: Key, scan: u32) -> Option<String> {
    Some(match key {
        Key::ControlLeft => "ctrl_left".into(),
        Key::ControlRight => "ctrl_right".into(),
        Key::MetaLeft => "command_left".into(),
        Key::MetaRight => "command_right".into(),
        Key::Alt => "option_left".into(),
        Key::AltGr => "option_right".into(),
        Key::ShiftLeft => "shift_left".into(),
        Key::ShiftRight => "shift_right".into(),
        Key::Home => "home".into(),
        Key::End => "end".into(),
        Key::Insert => "insert".into(),
        Key::Delete => "delete".into(),
        Key::Backspace => "backspace".into(),
        _ => {
            let code = if hbb_common::config::LocalConfig::get_kb_layout_type() == "ISO" {
                rdev::win_scancode_to_macos_iso_code(scan)?
            } else {
                rdev::win_scancode_to_macos_code(scan)?
            };
            format!("raw_{code}")
        }
    })
}

fn target_code(key: &str) -> Option<u32> {
    Some(match key {
        "ctrl_left" => 59,
        "ctrl_right" => 62,
        "command_left" => 55,
        "command_right" => 54,
        "option_left" => 58,
        "option_right" => 61,
        "shift_left" => 56,
        "shift_right" => 60,
        "home" => 115,
        "end" => 119,
        "page_up" => 116,
        "page_down" => 121,
        "insert" => 114,
        "delete" => 117,
        "backspace" => 51,
        "left" => 123,
        "right" => 124,
        "up" => 126,
        "down" => 125,
        "tab" => 48,
        "f4" => 118,
        "f" => 3,
        "q" => 12,
        "w" => 13,
        "y" => 16,
        "z" => 6,
        "c" => 8,
        "v" => 9,
        _ => key.strip_prefix("raw_")?.parse().ok()?,
    })
}

fn target_modifier(key: &str) -> Option<ControlKey> {
    Some(match key {
        "ctrl_left" => ControlKey::Control,
        "ctrl_right" => ControlKey::RControl,
        "command_left" => ControlKey::Meta,
        "command_right" => ControlKey::RWin,
        "option_left" => ControlKey::Alt,
        "option_right" => ControlKey::RAlt,
        "shift_left" => ControlKey::Shift,
        "shift_right" => ControlKey::RShift,
        _ => return None,
    })
}

fn encode(output: &Output, original: Option<&Event>, mode: &str) -> Vec<KeyEvent> {
    let hotkey = output.modifiers.iter().any(|m| !m.starts_with("shift_"));
    if !output.mapped
        && !output.raw_text
        && !hotkey
        && output.key.starts_with("raw_")
        && !original.is_some_and(is_numpad_key)
    {
        if let Some(original) = original {
            let mut event = original.clone();
            if let EventType::KeyPress(key) | EventType::KeyRelease(key) = event.event_type {
                event.event_type = if output.down {
                    EventType::KeyPress(key)
                } else {
                    EventType::KeyRelease(key)
                };
            }
            let mut seed = KeyEvent::new();
            let mode = get_keyboard_mode_enum(mode);
            seed.mode = mode.into();
            let mut events = match mode {
                KeyboardMode::Legacy => legacy_keyboard_mode(&event, seed),
                KeyboardMode::Translate => translate_keyboard_mode(OS_LOWER_MACOS, &event, seed),
                _ => map_keyboard_mode(OS_LOWER_MACOS, &event, seed),
            };
            for event in &mut events {
                event.modifiers.retain(|m| {
                    matches!(
                        m.enum_value_or_default(),
                        ControlKey::CapsLock | ControlKey::NumLock
                    )
                });
                event.modifiers.extend(
                    output
                        .modifiers
                        .iter()
                        .filter_map(|m| target_modifier(m))
                        .map(hbb_common::protobuf::EnumOrUnknown::new),
                );
                add_lock_modes_modifiers(
                    event,
                    is_numpad_key(original),
                    is_letter_key_4_lock_modes(original),
                );
            }
            return events;
        }
    }
    let Some(code) = target_code(&output.key) else {
        return Vec::new();
    };
    let mut event = KeyEvent::new();
    event.mode = KeyboardMode::Map.into();
    event.down = output.down;
    event.set_chr(code);
    if let Some(original) = original {
        add_lock_modes_modifiers(
            &mut event,
            is_numpad_key(original),
            is_letter_key_4_lock_modes(original),
        );
    }
    vec![event]
}

impl Runtime {
    pub fn release(&mut self) -> Vec<KeyEvent> {
        let outputs = self
            .engine
            .as_mut()
            .map(Engine::release_all)
            .unwrap_or_default();
        let mut events: Vec<_> = outputs
            .iter()
            .flat_map(|o| encode(o, self.originals.get(&o.source), &self.mode))
            .collect();
        for (_, mut original) in self.passthrough.drain() {
            if let EventType::KeyPress(key) = original.event_type {
                original.event_type = EventType::KeyRelease(key);
                events.extend(event_to_key_events(
                    OS_LOWER_MACOS.to_owned(),
                    &original,
                    get_keyboard_mode_enum(&self.mode),
                    None,
                ));
            }
        }
        self.originals.clear();
        self.altgr = false;
        events
    }

    pub fn process(&mut self, raw: String, mode: &str, event: &Event) -> (bool, Vec<KeyEvent>) {
        let mut events = Vec::new();
        if raw != self.config || mode != self.mode {
            events.extend(self.release());
            self.engine = if raw.is_empty() {
                None
            } else {
                match Config::parse(&raw) {
                    Ok(config) if config.enabled => Some(Engine::new(config.rules())),
                    Ok(_) => None,
                    Err(error) => {
                        log::warn!(
                            "Invalid custom keyboard mapping; using original behavior: {error}"
                        );
                        None
                    }
                }
            };
            self.config = raw;
            self.mode = mode.to_owned();
        }
        if self.engine.is_none() {
            return (false, events);
        }
        let (key, down) = match event.event_type {
            EventType::KeyPress(key) => (key, true),
            EventType::KeyRelease(key) => (key, false),
            _ => return (false, events),
        };
        // Windows marks the synthetic Ctrl of AltGr with this non-physical scan code.
        if event.position_code == 0x021D {
            if down {
                events.extend(self.release());
            }
            self.altgr = down;
            return (true, events);
        }
        let scan = event.position_code as u32;
        let source = source(key, scan);
        if self.altgr
            || self
                .passthrough
                .keys()
                .any(|key| mapping::is_source_modifier(key))
            || self.passthrough.contains_key(&source)
        {
            if down {
                self.passthrough.insert(source, event.clone());
            } else {
                self.passthrough.remove(&source);
            }
            events.extend(event_to_key_events(
                OS_LOWER_MACOS.to_owned(),
                event,
                get_keyboard_mode_enum(mode),
                None,
            ));
            return (true, events);
        }
        let Some(target) = original_target(key, scan) else {
            return (false, events);
        };
        if down {
            self.originals.insert(source.clone(), event.clone());
        }
        let Some(engine) = self.engine.as_mut() else {
            return (false, events);
        };
        let outputs = engine.process(&source, &target, down);
        events.extend(
            outputs
                .iter()
                .flat_map(|o| encode(o, self.originals.get(&o.source), mode)),
        );
        if !down {
            self.originals.remove(&source);
        }
        (true, events)
    }
}

impl<T: InvokeUiSession> Session<T> {
    fn custom_keyboard_config(&self) -> String {
        let device = self.get_flutter_option(OPTION.to_owned());
        if device.is_empty() {
            hbb_common::config::LocalConfig::get_flutter_option(OPTION)
        } else {
            device
        }
    }

    pub fn release_custom_keys(&self) {
        let mut runtime = self.custom_keyboard.lock().unwrap();
        for event in runtime.release() {
            self.send_custom_key(&event);
        }
    }

    fn send_custom_key(&self, event: &KeyEvent) {
        // These events already identify the target keys; applying allow_swap_key again is incorrect.
        let mut message = Message::new();
        message.set_key_event(event.clone());
        self.send(crate::client::Data::Message(message));
    }

    pub fn custom_key_event(&self, mode: &str, event: &Event) -> bool {
        if !super::IS_RDEV_ENABLED.load(Ordering::SeqCst) {
            self.release_custom_keys();
            return false;
        }
        if self.peer_platform() != "Mac OS" {
            self.release_custom_keys();
            return crate::flutter::get_cur_session()
                .filter(|current| {
                    !Arc::ptr_eq(&current.custom_keyboard, &self.custom_keyboard)
                        && current.peer_platform() == "Mac OS"
                })
                .and_then(|current| Config::parse(&current.custom_keyboard_config()).ok())
                .is_some_and(|config| config.enabled);
        }
        let config = self.custom_keyboard_config();
        if !*self.server_keyboard_enabled.read().unwrap()
            || self.get_toggle_option("view-only".to_owned())
        {
            self.release_custom_keys();
            return Config::parse(&config)
                .map(|config| config.enabled)
                .unwrap_or(false);
        }
        let mut runtime = self.custom_keyboard.lock().unwrap();
        let current = crate::flutter::get_cur_session();
        if !current
            .as_ref()
            .is_some_and(|current| Arc::ptr_eq(&current.custom_keyboard, &self.custom_keyboard))
        {
            let previous_enabled = Config::parse(&config).map(|c| c.enabled).unwrap_or(false);
            let current_enabled = current
                .as_ref()
                .filter(|s| s.peer_platform() == "Mac OS")
                .and_then(|s| Config::parse(&s.custom_keyboard_config()).ok())
                .is_some_and(|c| c.enabled);
            for event in runtime.release() {
                self.send_custom_key(&event);
            }
            return previous_enabled || current_enabled;
        }
        let (consumed, events) = runtime.process(config, mode, event);
        for event in events {
            self.send_custom_key(&event);
        }
        consumed
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn preset_audit_modifiers_navigation_and_custom_page_combinations() {
        use std::collections::BTreeSet;
        let mac = include_str!("../../flutter/test/fixtures/windows_macos_keyboard_mapping.json");
        let habits = include_str!("../../flutter/test/fixtures/windows_habits_keyboard_mapping.json");
        let legacy = include_str!("../../flutter/test/fixtures/jump_desktop_windows_macos_keyboard_mapping.json");
        let direct = serde_json::to_string(&Config::default()).unwrap();
        let modifiers = [
            (Key::ControlLeft, 0x1d), (Key::ControlRight, 0xe01d),
            (Key::MetaLeft, 0xe05b), (Key::MetaRight, 0xe05c),
            (Key::Alt, 0x38), (Key::AltGr, 0xe038),
            (Key::ShiftLeft, 0x2a), (Key::ShiftRight, 0x36),
        ];
        let navigation = [
            (Key::Home, 0xe047), (Key::End, 0xe04f),
            (Key::PageUp, 0xe049), (Key::PageDown, 0xe051),
            (Key::Insert, 0xe052), (Key::Delete, 0xe053), (Key::Backspace, 0x0e),
        ];
        fn code(e: &KeyEvent) -> u32 {
            if !e.has_control_key() { return e.chr(); }
            match e.control_key() {
                ControlKey::Control => 59, ControlKey::RControl => 62,
                ControlKey::Meta => 55, ControlKey::RWin => 54,
                ControlKey::Alt => 58, ControlKey::RAlt => 61,
                ControlKey::Shift => 56, ControlKey::RShift => 60,
                ControlKey::Home => 115, ControlKey::End => 119,
                ControlKey::PageUp => 116, ControlKey::PageDown => 121,
                ControlKey::Insert => 114, ControlKey::Delete => 117,
                ControlKey::Backspace => 51,
                key => panic!("Unexpected legacy key: {key:?}"),
            }
        }
        fn send(runtime: &mut Runtime, raw: &str, mode: &str, event: &Event) -> Vec<KeyEvent> {
            let (consumed, events) = runtime.process(raw.to_owned(), mode, event);
            if consumed { events } else {
                assert!(events.is_empty());
                event_to_key_events(OS_LOWER_MACOS.to_owned(), event, get_keyboard_mode_enum(mode), Some(0))
            }
        }
        for mode in ["map", "translate", "legacy"] {
            for (name, raw, expected, line_keys) in [
                ("direct", direct.as_str(), [59,62,55,54,58,61,56,60], false),
                ("mac", mac, [59,62,58,61,55,54,56,60], true),
                ("windows", habits, [55,54,58,61,59,62,56,60], true),
                ("legacy-custom", legacy, [55,62,55,54,58,61,56,60], false),
            ] {
                for (i, &(key, scan)) in modifiers.iter().enumerate() {
                    let mut runtime = Runtime::default();
                    for down in [true, false] {
                        let events = send(&mut runtime, raw, mode, &physical(key, scan, down));
                        assert_eq!(events.iter().map(|e| (code(e), e.down)).collect::<Vec<_>>(),
                            vec![(expected[i], down)], "{name} {mode} {key:?}");
                    }
                    assert!(runtime.release().is_empty());
                    println!("AUDIT {name} {mode} {key:?} -> {} down/up PASS", expected[i]);
                }
                for (i, &(key, scan)) in navigation.iter().enumerate() {
                    let mut runtime = Runtime::default();
                    let expected: BTreeSet<_> = match (i, line_keys) {
                        (0, true) => [55,123].into_iter().collect(),
                        (1, true) => [55,124].into_iter().collect(),
                        _ => [[115,119,116,121,114,117,51][i]].into_iter().collect(),
                    };
                    let down = send(&mut runtime, raw, mode, &physical(key, scan, true));
                    assert!(down.iter().all(|e| e.down));
                    assert_eq!(down.iter().map(code).collect::<BTreeSet<_>>(), expected, "{name} {mode} {key:?}");
                    let up = send(&mut runtime, raw, mode, &physical(key, scan, false));
                    assert!(up.iter().all(|e| !e.down));
                    assert_eq!(up.iter().map(code).collect::<BTreeSet<_>>(), expected);
                    assert!(runtime.release().is_empty());
                    println!("AUDIT {name} {mode} {key:?} -> {expected:?} down/up PASS");
                }
            }
        }
        let mut custom = Config::parse(habits).unwrap();
        custom.keys = ["home","end","page_up","page_down","insert","delete","backspace"]
            .iter().map(|key| mapping::KeyRule { source: key.to_string(), target: Some(vec![key.to_string()]) }).collect();
        custom.shortcuts.push(mapping::ShortcutRule { source: "page_down".into(),
            modifiers: vec!["win".into(),"alt".into()],
            target: Some(vec!["command_left".into(),"shift_left".into(),"down".into()]) });
        let raw = serde_json::to_string(&custom).unwrap();
        assert_eq!(Config::parse(&raw).unwrap().keys.len(), 7);
        let mut runtime = Runtime::default();
        runtime.process(raw.clone(), "map", &physical(Key::MetaLeft, 0xe05b, true));
        runtime.process(raw.clone(), "map", &physical(Key::Alt, 0x38, true));
        let events = runtime.process(raw, "map", &physical(Key::PageDown, 0xe051, true)).1;
        let added = events.iter().filter(|e| e.down).map(code).collect::<BTreeSet<_>>();
        assert_eq!(added, [55,56,125].into_iter().collect());
        assert!(!runtime.release().is_empty());
        assert!(runtime.release().is_empty());
    }

    #[test]
    fn windows_habits_editing_combinations_override_modifier_mapping() {
        use std::collections::BTreeSet;
        let raw = include_str!("../../flutter/test/fixtures/windows_habits_keyboard_mapping.json");
        let ctrl = (Key::ControlLeft, 0x1d);
        let alt = (Key::Alt, 0x38);
        let shift = (Key::ShiftLeft, 0x2a);
        let cases = [
            (vec![ctrl], Key::Tab, 0x0f, vec![59,48]),
            (vec![ctrl,shift], Key::Tab, 0x0f, vec![59,56,48]),
            (vec![alt], Key::Tab, 0x0f, vec![55,48]),
            (vec![alt,shift], Key::Tab, 0x0f, vec![55,56,48]),
            (vec![ctrl,alt], Key::Tab, 0x0f, vec![55,48]),
            (vec![ctrl], Key::Home, 0xe047, vec![55,126]),
            (vec![ctrl,shift], Key::End, 0xe04f, vec![55,56,125]),
            (vec![ctrl], Key::LeftArrow, 0xe04b, vec![58,123]),
            (vec![ctrl,shift], Key::RightArrow, 0xe04d, vec![58,56,124]),
            (vec![ctrl], Key::UpArrow, 0xe048, vec![58,126]),
            (vec![ctrl,shift], Key::DownArrow, 0xe050, vec![58,56,125]),
            (vec![ctrl], Key::Delete, 0xe053, vec![58,117]),
            (vec![ctrl], Key::Backspace, 0x0e, vec![58,51]),
            (vec![ctrl], Key::Insert, 0xe052, vec![55,8]),
            (vec![shift], Key::Insert, 0xe052, vec![55,9]),
            (vec![ctrl], Key::PageUp, 0xe049, vec![59,56,48]),
            (vec![ctrl], Key::PageDown, 0xe051, vec![59,48]),
            (vec![ctrl], Key::KeyY, 0x15, vec![55,56,6]),
        ];
        for mode in ["map","translate","legacy"] {
            for (mods,key,scan,expected) in &cases {
                let mut runtime = Runtime::default();
                let mut pressed = BTreeSet::new();
                let events = mods.iter().flat_map(|&(key,scan)|
                    runtime.process(raw.to_owned(),mode,&physical(key,scan,true)).1).collect::<Vec<_>>();
                for e in events.into_iter().chain(runtime.process(raw.to_owned(),mode,&physical(*key,*scan,true)).1) {
                    if e.down { pressed.insert(e.chr()); } else { pressed.remove(&e.chr()); }
                }
                assert_eq!(pressed, expected.iter().copied().collect(), "{mode} {key:?} {mods:?}");
                for e in runtime.release() { assert!(!e.down); pressed.remove(&e.chr()); }
                assert!(pressed.is_empty());
            }
        }
    }

    #[test]
    fn jump_desktop_complete_conversion_table_encodes_and_releases_in_all_modes() {
        use std::collections::BTreeSet;
        let raw = include_str!("../../flutter/test/fixtures/jump_desktop_windows_macos_keyboard_mapping.json");
        assert_eq!(Config::parse(raw).unwrap().shortcuts.len(), 13);
        let ctrl = (Key::ControlLeft, 0x1d);
        let alt = (Key::Alt, 0x38);
        let win = (Key::MetaLeft, 0xe05b);
        let shift = (Key::ShiftLeft, 0x2a);
        let cases = [
            (vec![ctrl], Key::Tab, 0x0f, vec![59, 48]),
            (vec![ctrl, shift], Key::Tab, 0x0f, vec![59, 56, 48]),
            (vec![ctrl, alt], Key::Tab, 0x0f, vec![55, 48]),
            (vec![alt], Key::LeftArrow, 0xe04b, vec![55, 123]),
            (vec![alt], Key::RightArrow, 0xe04d, vec![55, 124]),
            (vec![alt], Key::F4, 0x3e, vec![55, 12]),
            (vec![ctrl], Key::F4, 0x3e, vec![55, 13]),
            (vec![ctrl], Key::KeyY, 0x15, vec![56, 55, 6]),
            (vec![ctrl, win], Key::KeyF, 0x21, vec![59, 55, 3]),
            (vec![ctrl], Key::LeftArrow, 0xe04b, vec![59, 123]),
            (vec![ctrl], Key::RightArrow, 0xe04d, vec![59, 124]),
            (vec![ctrl, alt], Key::LeftArrow, 0xe04b, vec![59, 123]),
            (vec![ctrl, alt], Key::RightArrow, 0xe04d, vec![59, 124]),
        ];
        for mode in ["map", "translate", "legacy"] {
            for (mods, key, scan, expected) in &cases {
                let mut runtime = Runtime::default();
                let mut pressed = BTreeSet::new();
                let mut apply = |events: Vec<KeyEvent>| {
                    for e in events {
                        assert_eq!(e.mode.enum_value_or_default(), KeyboardMode::Map);
                        if e.down { pressed.insert(e.chr()); } else { pressed.remove(&e.chr()); }
                    }
                    pressed.clone()
                };
                for &(key, scan) in mods {
                    apply(runtime.process(raw.to_owned(), mode, &physical(key, scan, true)).1);
                }
                let active = apply(runtime.process(raw.to_owned(), mode, &physical(*key, *scan, true)).1);
                assert_eq!(active, expected.iter().copied().collect(), "{mode} {key:?} {mods:?}");
                apply(runtime.process(raw.to_owned(), mode, &physical(*key, *scan, false)).1);
                for &(key, scan) in mods.iter().rev() {
                    apply(runtime.process(raw.to_owned(), mode, &physical(key, scan, false)).1);
                }
                assert!(apply(runtime.release()).is_empty());
            }
        }
    }

    #[test]
    fn jump_desktop_left_ctrl_shortcuts_right_ctrl_terminal_and_repeated_app_switch() {
        use std::collections::BTreeSet;
        let raw = include_str!("../../flutter/test/fixtures/jump_desktop_windows_macos_keyboard_mapping.json");
        for (modifier, scan, target) in [(Key::ControlLeft, 0x1d, 55), (Key::ControlRight, 0xe01d, 62)] {
            for (key, scan_key, code) in [(Key::KeyC, 0x2e, 8), (Key::KeyV, 0x2f, 9),
                (Key::KeyX, 0x2d, 7), (Key::KeyA, 0x1e, 0), (Key::KeyZ, 0x2c, 6),
                (Key::KeyS, 0x1f, 1), (Key::KeyP, 0x19, 35)] {
                let mut runtime = Runtime::default();
                let (_, mods) = runtime.process(raw.to_owned(), "map", &physical(modifier, scan, true));
                assert!(mods.iter().any(|e| e.down && e.chr() == target));
                let (_, keys) = runtime.process(raw.to_owned(), "map", &physical(key, scan_key, true));
                assert!(keys.iter().any(|e| e.down && e.chr() == code));
                assert!(!runtime.release().is_empty());
                assert!(runtime.release().is_empty());
            }
        }
        let mut runtime = Runtime::default();
        let mut pressed = BTreeSet::new();
        for (key, scan, down) in [(Key::ControlLeft, 0x1d, true), (Key::Alt, 0x38, true),
            (Key::Tab, 0x0f, true), (Key::Tab, 0x0f, false),
            (Key::Tab, 0x0f, true), (Key::Tab, 0x0f, false)] {
            for e in runtime.process(raw.to_owned(), "map", &physical(key, scan, down)).1 {
                if e.down { pressed.insert(e.chr()); } else { pressed.remove(&e.chr()); }
            }
            assert!(pressed.contains(&55));
        }
        for e in runtime.release() { assert!(!e.down); pressed.remove(&e.chr()); }
        assert!(pressed.is_empty());
    }

    fn physical(key: Key, scan: u32, down: bool) -> Event {
        Event {
            time: std::time::SystemTime::now(),
            unicode: None,
            platform_code: 0,
            position_code: scan,
            event_type: if down {
                EventType::KeyPress(key)
            } else {
                EventType::KeyRelease(key)
            },
            usb_hid: 0,
            extra_data: 0,
        }
    }

    #[test]
    fn disabled_and_corrupt_config_leave_original_path_available() {
        let mut runtime = Runtime::default();
        let event = physical(Key::Alt, 0x38, true);
        for config in ["", "broken", r#"{"version":42}"#] {
            let (consumed, events) = runtime.process(config.to_owned(), "map", &event);
            assert!(!consumed);
            assert!(events.is_empty());
        }
    }

    #[test]
    fn config_change_releases_original_target_before_falling_back() {
        let mut runtime = Runtime::default();
        let config = serde_json::to_string(&Config::windows_to_macos()).unwrap();
        let (_, pressed) = runtime.process(config, "translate", &physical(Key::Alt, 0x38, true));
        assert_eq!(pressed[0].chr(), 55);
        assert!(pressed[0].down);
        let (consumed, released) =
            runtime.process(String::new(), "translate", &physical(Key::Alt, 0x38, false));
        assert!(!consumed);
        assert_eq!(released.len(), 1);
        assert_eq!(released[0].chr(), 55);
        assert!(!released[0].down);
        assert!(runtime.release().is_empty());
    }

    #[test]
    fn altgr_releases_right_alt_in_either_windows_release_order() {
        let config = serde_json::to_string(&Config::windows_to_macos()).unwrap();
        for fake_first in [true, false] {
            let mut runtime = Runtime::default();
            let fake_down = physical(Key::ControlLeft, 0x021D, true);
            let alt_down = physical(Key::AltGr, 0xE038, true);
            let fake_up = physical(Key::ControlLeft, 0x021D, false);
            let alt_up = physical(Key::AltGr, 0xE038, false);
            assert!(runtime
                .process(config.clone(), "map", &fake_down)
                .1
                .is_empty());
            let (_, down) = runtime.process(config.clone(), "map", &alt_down);
            assert_eq!(down[0].chr(), 61);
            let (first, second) = if fake_first {
                (&fake_up, &alt_up)
            } else {
                (&alt_up, &fake_up)
            };
            let mut releases = runtime.process(config.clone(), "map", first).1;
            releases.extend(runtime.process(config.clone(), "map", second).1);
            assert!(releases
                .iter()
                .any(|event| !event.down && event.chr() == 61));
            assert!(runtime.release().is_empty());
        }
    }

    #[test]
    fn altgr_transition_releases_mapped_modifiers_and_owns_remaining_shift() {
        let config = serde_json::to_string(&Config::windows_to_macos()).unwrap();
        let mut runtime = Runtime::default();
        runtime.process(config.clone(), "map", &physical(Key::Alt, 0x38, true));
        let (_, released) = runtime.process(
            config.clone(),
            "map",
            &physical(Key::ControlLeft, 0x021D, true),
        );
        assert!(released
            .iter()
            .any(|event| event.chr() == 55 && !event.down));
        runtime.process(config.clone(), "map", &physical(Key::AltGr, 0xE038, true));
        runtime.process(config.clone(), "map", &physical(Key::ShiftLeft, 0x2A, true));
        runtime.process(
            config.clone(),
            "map",
            &physical(Key::ControlLeft, 0x021D, false),
        );
        runtime.process(config.clone(), "map", &physical(Key::AltGr, 0xE038, false));
        let (_, a) = runtime.process(config.clone(), "map", &physical(Key::KeyA, 0x1E, true));
        assert_eq!(a[0].chr(), 0);
        assert!(runtime.passthrough.contains_key("scan_30"));
        runtime.process(config, "map", &physical(Key::ShiftLeft, 0x2A, false));
        let releases = runtime.release();
        assert!(releases.iter().any(|event| event.chr() == 0 && !event.down));
        assert!(runtime.release().is_empty());
    }

    #[test]
    fn mac_modifier_and_navigation_codes_include_zero_keycode() {
        assert_eq!(target_code("command_right"), Some(54));
        assert_eq!(target_code("option_left"), Some(58));
        assert_eq!(target_code("delete"), Some(117));
        assert_eq!(target_code("backspace"), Some(51));
        assert_eq!(target_code("raw_0"), Some(0));
        assert_eq!(target_code("illegal"), None);
    }

    #[test]
    fn mapped_hotkeys_use_keycodes_in_all_modes() {
        let output = Output {
            source: "home".into(),
            key: "up".into(),
            down: true,
            modifiers: vec!["command_left".into()],
            mapped: true,
            raw_text: false,
        };
        for mode in ["map", "translate", "legacy"] {
            let events = encode(&output, None, mode);
            assert_eq!(events[0].chr(), 126);
            assert!(events[0].down);
            assert_eq!(events[0].mode.enum_value_or_default(), KeyboardMode::Map);
        }
    }

    #[test]
    fn legacy_numpad_release_does_not_depend_on_new_sessions_platform() {
        let original = physical(Key::Kp1, 0x4F, true);
        let mut output = Output {
            source: "scan_79".into(),
            key: "raw_83".into(),
            down: true,
            modifiers: Vec::new(),
            mapped: false,
            raw_text: false,
        };
        for down in [true, false] {
            output.down = down;
            let events = encode(&output, Some(&original), "legacy");
            assert_eq!(events[0].chr(), 83);
            assert_eq!(events[0].mode.enum_value_or_default(), KeyboardMode::Map);
            assert_eq!(events[0].down, down);
        }
    }
}
