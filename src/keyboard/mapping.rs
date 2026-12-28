use serde::{Deserialize, Deserializer, Serialize};
use std::collections::BTreeSet;

#[path = "mapping_core.rs"]
pub mod core;
pub use core::{is_source_modifier, is_target_modifier, Engine, Output};

pub const MAX_CONFIG_BYTES: usize = 64 * 1024;
pub const SOURCE_MODIFIERS: [&str; 8] = [
    "ctrl_left",
    "ctrl_right",
    "win_left",
    "win_right",
    "alt_left",
    "alt_right",
    "shift_left",
    "shift_right",
];
pub const SOURCE_KEYS: [&str; 7] = ["home", "end", "page_up", "page_down", "insert", "delete", "backspace"];
const SHORTCUT_SOURCE_KEYS: [&str; 17] = [
    "home", "end", "page_up", "page_down", "insert", "delete", "backspace", "tab", "left", "right", "up", "down", "f4", "f", "y", "c", "v",
];

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct ModifierRule {
    pub source: String,
    #[serde(deserialize_with = "required_option")]
    pub target: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct KeyRule {
    pub source: String,
    #[serde(deserialize_with = "required_option")]
    pub target: Option<Vec<String>>,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct ShortcutRule {
    pub source: String,
    pub modifiers: Vec<String>,
    #[serde(deserialize_with = "required_option")]
    pub target: Option<Vec<String>>,
}

fn required_option<'de, D, T>(deserializer: D) -> Result<Option<T>, D::Error>
where
    D: Deserializer<'de>,
    T: Deserialize<'de>,
{
    Option::deserialize(deserializer)
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct Config {
    pub version: u32,
    pub enabled: bool,
    pub modifiers: Vec<ModifierRule>,
    pub keys: Vec<KeyRule>,
    pub shortcuts: Vec<ShortcutRule>,
}

impl Default for Config {
    fn default() -> Self {
        Self {
            version: 1,
            enabled: false,
            modifiers: Vec::new(),
            keys: Vec::new(),
            shortcuts: Vec::new(),
        }
    }
}

impl Config {
    pub fn parse(json: &str) -> Result<Self, String> {
        if json.len() > MAX_CONFIG_BYTES {
            return Err("Keyboard mapping configuration exceeds 64 KiB".into());
        }
        let config: Self = serde_json::from_str(json).map_err(|error| error.to_string())?;
        config.validate()?;
        Ok(config)
    }

    pub fn windows_to_macos() -> Self {
        let modifiers = [
            ("ctrl_left", "ctrl_left"),
            ("ctrl_right", "ctrl_right"),
            ("win_left", "option_left"),
            ("win_right", "option_right"),
            ("alt_left", "command_left"),
            ("alt_right", "command_right"),
            ("shift_left", "shift_left"),
            ("shift_right", "shift_right"),
        ]
        .iter()
        .map(|(source, target)| ModifierRule {
            source: source.to_string(),
            target: Some(target.to_string()),
        })
        .collect();
        let keys = [
            ("home", vec!["command_left", "left"]),
            ("end", vec!["command_left", "right"]),
        ]
        .iter()
        .map(|(source, target)| KeyRule {
            source: source.to_string(),
            target: Some(target.iter().map(|s| s.to_string()).collect()),
        })
        .collect();
        let shortcuts = [
            ("home", vec!["shift"], "left"),
            ("end", vec!["shift"], "right"),
            ("home", vec!["ctrl"], "up"),
            ("end", vec!["ctrl"], "down"),
            ("home", vec!["ctrl", "shift"], "up"),
            ("end", vec!["ctrl", "shift"], "down"),
        ]
        .iter()
        .map(|(source, modifiers, key)| {
            let mut target = vec!["command_left".to_owned()];
            if modifiers.contains(&"shift") {
                target.push("shift_left".into());
            }
            target.push(key.to_string());
            ShortcutRule {
                source: source.to_string(),
                modifiers: modifiers.iter().map(|s| s.to_string()).collect(),
                target: Some(target),
            }
        })
        .collect();
        Self {
            version: 1,
            enabled: true,
            modifiers,
            keys,
            shortcuts,
        }
    }

    pub fn validate(&self) -> Result<Vec<String>, String> {
        if self.version != 1 {
            return Err("Unsupported keyboard mapping version".into());
        }
        if self.modifiers.len() > 8 || self.keys.len() > SOURCE_KEYS.len() || self.shortcuts.len() > 75 {
            return Err("Too many keyboard mapping rules".into());
        }
        let mut warnings = Vec::new();
        let mut sources = BTreeSet::new();
        let mut targets = BTreeSet::new();
        for rule in &self.modifiers {
            if !is_source_modifier(&rule.source) || !sources.insert(&rule.source) {
                return Err("Invalid or duplicate modifier source".into());
            }
            if let Some(target) = &rule.target {
                if !is_target_modifier(target) {
                    return Err("Invalid modifier target".into());
                }
            }
        }
        for source in SOURCE_MODIFIERS {
            let target = match self.modifiers.iter().find(|rule| rule.source == source) {
                Some(rule) => rule.target.as_deref(),
                None => Some(match source {
                    "win_left" => "command_left",
                    "win_right" => "command_right",
                    "alt_left" => "option_left",
                    "alt_right" => "option_right",
                    _ => source,
                }),
            };
            if let Some(target) = target {
                if !targets.insert(target) {
                    warnings.push(format!("Shared modifier target: {}", target));
                }
            }
        }
        sources.clear();
        for rule in &self.keys {
            if !SOURCE_KEYS.contains(&rule.source.as_str()) || !sources.insert(&rule.source) {
                return Err("Invalid or duplicate navigation source".into());
            }
            validate_target(&rule.target)?;
        }
        let mut chords = BTreeSet::new();
        for rule in &self.shortcuts {
            if !SHORTCUT_SOURCE_KEYS.contains(&rule.source.as_str())
                || rule.modifiers.is_empty()
                || rule.modifiers.len() > 4
            {
                return Err("Invalid shortcut source or modifiers".into());
            }
            let families: BTreeSet<_> = rule.modifiers.iter().map(String::as_str).collect();
            if families.len() != rule.modifiers.len()
                || families
                    .iter()
                    .any(|key| !["ctrl", "win", "alt", "shift"].contains(key))
            {
                return Err("Invalid or duplicate shortcut modifiers".into());
            }
            if !chords.insert((rule.source.as_str(), families)) {
                return Err("Duplicate shortcut".into());
            }
            validate_target(&rule.target)?;
        }
        Ok(warnings)
    }

    pub fn rules(&self) -> core::Rules {
        core::Rules {
            modifiers: self
                .modifiers
                .iter()
                .map(|rule| (rule.source.clone(), rule.target.clone()))
                .collect(),
            keys: self
                .keys
                .iter()
                .map(|rule| (rule.source.clone(), rule.target.clone()))
                .collect(),
            shortcuts: self
                .shortcuts
                .iter()
                .map(|rule| core::Shortcut {
                    source: rule.source.clone(),
                    modifiers: rule.modifiers.clone(),
                    target: rule.target.clone(),
                })
                .collect(),
        }
    }
}

fn validate_target(target: &Option<Vec<String>>) -> Result<(), String> {
    let Some(target) = target else {
        return Ok(());
    };
    if target.is_empty() || target.len() > 9 {
        return Err("A target must contain one supported key and optional modifiers".into());
    }
    let mut seen = BTreeSet::new();
    let mut main_keys = 0;
    for key in target {
        if !seen.insert(key) {
            return Err("Duplicate target key".into());
        }
        if !is_target_modifier(key) {
            if ![
                "home",
                "end",
                "page_up",
                "page_down",
                "insert",
                "delete",
                "backspace",
                "left",
                "right",
                "up",
                "down",
                "tab",
                "f4",
                "f",
                "q",
                "w",
                "y",
                "z",
                "c",
                "v",
            ]
            .contains(&key.as_str())
            {
                return Err("Unsupported target key".into());
            }
            main_keys += 1;
        }
    }
    if main_keys > 1 {
        return Err("A mapping cannot target multiple non-modifier keys".into());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn presets_roundtrip_and_default_is_disabled() {
        assert!(!Config::default().enabled);
        let config = Config::windows_to_macos();
        assert_eq!(config.modifiers.len(), 8);
        assert_eq!(config.shortcuts.len(), 6);
        assert!(config.validate().unwrap().is_empty());
        assert_eq!(
            Config::parse(&serde_json::to_string(&config).unwrap()).unwrap(),
            config
        );
    }

    #[test]
    fn import_rejects_version_fields_keys_and_duplicates() {
        let base = Config::windows_to_macos();
        let mut config = base.clone();
        config.version = 2;
        assert!(config.validate().is_err());
        config = base.clone();
        config.modifiers.push(config.modifiers[0].clone());
        assert!(config.validate().is_err());
        config = base.clone();
        config.keys[0].target = Some(vec!["unknown".into()]);
        assert!(config.validate().is_err());
        config = base.clone();
        config.shortcuts.push(config.shortcuts[0].clone());
        assert!(config.validate().is_err());
        let mut value = serde_json::to_value(base).unwrap();
        value["password"] = "do-not-import".into();
        assert!(Config::parse(&value.to_string()).is_err());
        assert!(Config::parse("{").is_err());
        assert!(Config::parse(&" ".repeat(MAX_CONFIG_BYTES + 1)).is_err());
    }

    #[test]
    fn aliases_warn_and_modifier_order_does_not_hide_duplicate_chords() {
        let mut config = Config::windows_to_macos();
        config.modifiers[1].target = config.modifiers[0].target.clone();
        assert_eq!(config.validate().unwrap().len(), 1);
        let mut duplicate = config.shortcuts[4].clone();
        duplicate.modifiers.reverse();
        config.shortcuts.push(duplicate);
        assert!(config.validate().is_err());
    }

    #[test]
    fn schema_contains_only_mapping_fields_and_targets_are_validated() {
        let mut config = Config::default();
        for target in [
            vec![],
            vec!["left", "right"],
            vec!["command_left", "command_left", "left"],
        ] {
            config.keys = vec![KeyRule {
                source: "home".into(),
                target: Some(target.iter().map(|s| s.to_string()).collect()),
            }];
            assert!(config.validate().is_err());
        }
        config.keys = vec![KeyRule {
            source: "home".into(),
            target: None,
        }];
        assert!(config.validate().is_ok());
        let value = serde_json::to_value(config).unwrap();
        let fields: BTreeSet<_> = value
            .as_object()
            .unwrap()
            .keys()
            .map(String::as_str)
            .collect();
        assert_eq!(
            fields,
            ["version", "enabled", "modifiers", "keys", "shortcuts"]
                .into_iter()
                .collect()
        );
    }

    #[test]
    fn import_requires_target_fields_but_accepts_explicit_null() {
        let base = serde_json::to_value(Config::windows_to_macos()).unwrap();
        for field in ["modifiers", "keys", "shortcuts"] {
            let mut value = base.clone();
            value[field][0].as_object_mut().unwrap().remove("target");
            assert!(
                Config::parse(&value.to_string()).is_err(),
                "missing target in {field}"
            );
            value[field][0]["target"] = serde_json::Value::Null;
            assert!(
                Config::parse(&value.to_string()).is_ok(),
                "explicit null in {field}"
            );
        }
    }

    #[test]
    fn shared_target_warning_includes_original_modifier_fallback() {
        let mut config = Config::default();
        assert!(config.validate().unwrap().is_empty());
        config.modifiers.push(ModifierRule {
            source: "ctrl_left".into(),
            target: Some("ctrl_right".into()),
        });
        assert_eq!(
            config.validate().unwrap(),
            vec!["Shared modifier target: ctrl_right"]
        );
        config.modifiers.push(ModifierRule {
            source: "ctrl_right".into(),
            target: None,
        });
        assert!(config.validate().unwrap().is_empty());
    }

    #[test]
    fn preset_matches_shared_windows_macos_requirement_fixture() {
        let mut expected = Config::parse(include_str!(
            "../../flutter/test/fixtures/windows_macos_keyboard_mapping.json"
        ))
        .unwrap();
        let mut generated = Config::windows_to_macos();
        for config in [&mut expected, &mut generated] {
            config.modifiers.sort_by(|a, b| a.source.cmp(&b.source));
            config.keys.sort_by(|a, b| a.source.cmp(&b.source));
            for rule in &mut config.shortcuts {
                rule.modifiers.sort();
            }
            config
                .shortcuts
                .sort_by(|a, b| (&a.source, &a.modifiers).cmp(&(&b.source, &b.modifiers)));
        }
        assert_eq!(generated, expected);
    }
}
