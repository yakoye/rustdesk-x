use std::collections::{BTreeMap, BTreeSet};

#[derive(Clone, Debug, Default)]
pub struct Rules {
    pub modifiers: BTreeMap<String, Option<String>>,
    pub keys: BTreeMap<String, Option<Vec<String>>>,
    pub shortcuts: Vec<Shortcut>,
}

#[derive(Clone, Debug)]
pub struct Shortcut {
    pub source: String,
    pub modifiers: Vec<String>,
    pub target: Option<Vec<String>>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Output {
    pub source: String,
    pub key: String,
    pub down: bool,
    pub modifiers: Vec<String>,
    pub mapped: bool,
    pub raw_text: bool,
}

#[derive(Clone, Debug)]
struct Binding {
    targets: Vec<String>,
    mapped: bool,
    overrides_modifiers: bool,
    raw_text: bool,
}

#[derive(Clone, Debug)]
struct Owner {
    source: String,
    mapped: bool,
    raw_text: bool,
}

pub struct Engine {
    rules: Rules,
    held: BTreeMap<String, Binding>,
    remote: BTreeMap<String, Owner>,
}

pub fn is_source_modifier(key: &str) -> bool {
    matches!(
        key,
        "ctrl_left"
            | "ctrl_right"
            | "win_left"
            | "win_right"
            | "alt_left"
            | "alt_right"
            | "shift_left"
            | "shift_right"
    )
}

pub fn is_target_modifier(key: &str) -> bool {
    matches!(
        key,
        "ctrl_left"
            | "ctrl_right"
            | "command_left"
            | "command_right"
            | "option_left"
            | "option_right"
            | "shift_left"
            | "shift_right"
    )
}

pub fn modifier_family(key: &str) -> Option<&'static str> {
    match key {
        "ctrl_left" | "ctrl_right" => Some("ctrl"),
        "win_left" | "win_right" => Some("win"),
        "alt_left" | "alt_right" => Some("alt"),
        "shift_left" | "shift_right" => Some("shift"),
        _ => None,
    }
}

impl Engine {
    pub fn new(rules: Rules) -> Self {
        Self {
            rules,
            held: BTreeMap::new(),
            remote: BTreeMap::new(),
        }
    }

    pub fn process(&mut self, source: &str, default_target: &str, down: bool) -> Vec<Output> {
        let raw_text = self.requires_raw_text();
        if down {
            if let Some(binding) = self.held.get(source) {
                let targets = binding.targets.clone();
                let mapped = binding.mapped;
                let raw_text = raw_text || binding.raw_text;
                if raw_text {
                    if let Some(binding) = self.held.get_mut(source) {
                        binding.raw_text = true;
                    }
                    for key in &targets {
                        if let Some(owner) = self.remote.get_mut(key) {
                            owner.raw_text = true;
                        }
                    }
                }
                return targets
                    .into_iter()
                    .filter(|key| !is_target_modifier(key) && self.remote.contains_key(key))
                    .map(|key| Output {
                        source: source.to_owned(),
                        key,
                        down: true,
                        modifiers: self.target_modifiers(),
                        mapped,
                        raw_text,
                    })
                    .collect();
            }
            let mut families: Vec<_> = self
                .held
                .keys()
                .filter_map(|key| modifier_family(key))
                .collect();
            families.sort_unstable();
            families.dedup();
            let shortcut = self.rules.shortcuts.iter().find(|rule| {
                let mut expected: Vec<_> = rule.modifiers.iter().map(String::as_str).collect();
                expected.sort_unstable();
                rule.source == source && expected == families
            });
            let binding = if let Some(rule) = shortcut {
                Binding {
                    targets: rule.target.clone().unwrap_or_default(),
                    mapped: true,
                    overrides_modifiers: rule.target.is_some(),
                    raw_text,
                }
            } else if is_source_modifier(source) {
                if let Some(target) = self.rules.modifiers.get(source) {
                    Binding {
                        targets: target.iter().cloned().collect(),
                        mapped: true,
                        overrides_modifiers: false,
                        raw_text,
                    }
                } else {
                    Binding {
                        targets: vec![default_target.to_owned()],
                        mapped: false,
                        overrides_modifiers: false,
                        raw_text,
                    }
                }
            } else if let Some(target) = self.rules.keys.get(source) {
                Binding {
                    targets: target.clone().unwrap_or_default(),
                    mapped: true,
                    overrides_modifiers: false,
                    raw_text,
                }
            } else {
                Binding {
                    targets: vec![default_target.to_owned()],
                    mapped: false,
                    overrides_modifiers: false,
                    raw_text,
                }
            };
            self.held.insert(source.to_owned(), binding);
        } else if self.held.remove(source).is_none() {
            return Vec::new();
        }
        self.reconcile()
    }

    pub fn release_all(&mut self) -> Vec<Output> {
        self.held.clear();
        self.reconcile()
    }

    pub fn requires_raw_text(&self) -> bool {
        let physical: BTreeSet<_> = self
            .held
            .keys()
            .filter_map(|key| modifier_family(key))
            .collect();
        let target: BTreeSet<_> = self
            .remote
            .keys()
            .filter_map(|key| match key.as_str() {
                "ctrl_left" | "ctrl_right" => Some("ctrl"),
                "command_left" | "command_right" => Some("win"),
                "option_left" | "option_right" => Some("alt"),
                "shift_left" | "shift_right" => Some("shift"),
                _ => None,
            })
            .collect();
        physical != target || target.iter().any(|family| *family != "shift")
    }

    fn target_modifiers(&self) -> Vec<String> {
        self.remote
            .keys()
            .filter(|key| is_target_modifier(key))
            .cloned()
            .collect()
    }

    fn emit(&mut self, key: &str, owner: Owner, down: bool) -> Output {
        if down {
            self.remote.insert(key.to_owned(), owner.clone());
        } else {
            self.remote.remove(key);
        }
        Output {
            source: owner.source,
            key: key.to_owned(),
            down,
            modifiers: self.target_modifiers(),
            mapped: owner.mapped,
            raw_text: owner.raw_text,
        }
    }

    fn reconcile(&mut self) -> Vec<Output> {
        let mut desired = BTreeMap::new();
        let override_modifiers = self
            .held
            .values()
            .any(|binding| binding.overrides_modifiers);
        for (source, binding) in &self.held {
            if override_modifiers && is_source_modifier(source) {
                continue;
            }
            for key in &binding.targets {
                desired.entry(key.clone()).or_insert_with(|| Owner {
                    source: source.clone(),
                    mapped: binding.mapped,
                    raw_text: binding.raw_text,
                });
            }
        }
        let mut removed: Vec<_> = self
            .remote
            .iter()
            .filter(|(key, _)| !desired.contains_key(*key))
            .map(|(key, owner)| (key.clone(), owner.clone()))
            .collect();
        removed.sort_by_key(|(key, _)| is_target_modifier(key));
        let mut added: Vec<_> = desired
            .iter()
            .filter(|(key, _)| !self.remote.contains_key(*key))
            .map(|(key, owner)| (key.clone(), owner.clone()))
            .collect();
        added.sort_by_key(|(key, _)| !is_target_modifier(key));
        let mut events = Vec::new();
        for (key, owner) in removed {
            events.push(self.emit(&key, owner, false));
        }
        for (key, owner) in added {
            events.push(self.emit(&key, owner, true));
        }
        events
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn preset() -> Rules {
        Rules {
            modifiers: [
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
            .map(|(a, b)| (a.to_string(), Some(b.to_string())))
            .collect(),
            ..Rules::default()
        }
    }

    fn pairs(events: Vec<Output>) -> Vec<(String, bool)> {
        events.into_iter().map(|e| (e.key, e.down)).collect()
    }

    #[test]
    fn modifier_preset_and_left_right_release() {
        let rules = preset();
        for (source, target) in &rules.modifiers {
            let mut engine = Engine::new(rules.clone());
            let target = target.as_ref().unwrap();
            assert_eq!(
                pairs(engine.process(source, "unused", true)),
                vec![(target.clone(), true)]
            );
            assert!(engine.process(source, "unused", true).is_empty());
            assert_eq!(
                pairs(engine.process(source, "unused", false)),
                vec![(target.clone(), false)]
            );
            assert!(engine.release_all().is_empty());
        }
    }

    #[test]
    fn shared_modifier_lives_until_last_source_releases() {
        let mut rules = preset();
        rules
            .modifiers
            .insert("alt_right".into(), Some("command_left".into()));
        let mut engine = Engine::new(rules);
        assert_eq!(
            pairs(engine.process("alt_left", "option_left", true)),
            vec![("command_left".into(), true)]
        );
        assert!(engine.process("alt_right", "option_right", true).is_empty());
        assert!(engine.process("alt_left", "option_left", false).is_empty());
        assert_eq!(
            pairs(engine.process("alt_right", "option_right", false)),
            vec![("command_left".into(), false)]
        );
    }

    #[test]
    fn disabled_modifier_and_ordinary_repeat() {
        let mut rules = preset();
        rules.modifiers.insert("alt_left".into(), None);
        let mut engine = Engine::new(rules);
        assert!(engine.process("alt_left", "option_left", true).is_empty());
        assert!(engine.process("alt_left", "option_left", false).is_empty());
        let initial = engine.process("key_a", "raw:0", true);
        let repeat = engine.process("key_a", "raw:0", true);
        assert!(!initial[0].mapped);
        assert_eq!(pairs(initial), pairs(repeat));
        assert_eq!(pairs(engine.release_all()), vec![("raw:0".into(), false)]);
    }

    #[test]
    fn mapped_modifiers_accompany_unmodified_letters() {
        let mut engine = Engine::new(preset());
        engine.process("alt_left", "option_left", true);
        let events = engine.process("key_c", "raw:8", true);
        assert_eq!(events[0].modifiers, vec!["command_left"]);
        assert!(!events[0].mapped);
        let released = engine.release_all();
        assert_eq!(
            pairs(released),
            vec![("raw:8".into(), false), ("command_left".into(), false)]
        );
    }

    #[test]
    fn independent_engines_and_fast_modifier_transitions() {
        let mut a = Engine::new(preset());
        let mut b = Engine::new(preset());
        for _ in 0..100 {
            let mut events = a.process("ctrl_left", "ctrl_left", true);
            events.extend(a.process("alt_right", "option_right", true));
            events.extend(a.release_all());
            let down: BTreeSet<_> = events.iter().filter(|e| e.down).map(|e| &e.key).collect();
            let up: BTreeSet<_> = events.iter().filter(|e| !e.down).map(|e| &e.key).collect();
            assert_eq!(down, up);
            assert!(b.release_all().is_empty());
        }
    }

    #[test]
    fn navigation_targets_repeat_and_release_in_order() {
        let mut rules = preset();
        rules.keys.insert(
            "home".into(),
            Some(vec!["command_left".into(), "left".into()]),
        );
        rules.keys.insert(
            "end".into(),
            Some(vec!["command_left".into(), "right".into()]),
        );
        let mut engine = Engine::new(rules);
        assert_eq!(
            pairs(engine.process("home", "home", true)),
            vec![("command_left".into(), true), ("left".into(), true)]
        );
        assert_eq!(
            pairs(engine.process("home", "home", true)),
            vec![("left".into(), true)]
        );
        assert_eq!(
            pairs(engine.process("home", "home", false)),
            vec![("left".into(), false), ("command_left".into(), false)]
        );
        assert_eq!(
            pairs(engine.process("end", "end", true)),
            vec![("command_left".into(), true), ("right".into(), true)]
        );
        assert_eq!(
            pairs(engine.release_all()),
            vec![("right".into(), false), ("command_left".into(), false)]
        );
    }

    #[test]
    fn editing_keys_original_remapped_and_disabled() {
        let mut rules = preset();
        rules.keys.insert("insert".into(), None);
        rules
            .keys
            .insert("delete".into(), Some(vec!["backspace".into()]));
        let mut engine = Engine::new(rules);
        assert!(engine.process("insert", "insert", true).is_empty());
        assert!(engine.process("insert", "insert", false).is_empty());
        assert_eq!(
            pairs(engine.process("delete", "delete", true)),
            vec![("backspace".into(), true)]
        );
        assert_eq!(
            pairs(engine.process("delete", "delete", false)),
            vec![("backspace".into(), false)]
        );
        let original = engine.process("backspace", "backspace", true);
        assert!(!original[0].mapped);
        assert_eq!(pairs(original), vec![("backspace".into(), true)]);
        assert_eq!(
            pairs(engine.release_all()),
            vec![("backspace".into(), false)]
        );
    }

    fn shortcut_rules() -> Rules {
        let mut rules = preset();
        rules.keys.insert(
            "home".into(),
            Some(vec!["command_left".into(), "left".into()]),
        );
        for (source, families, arrow) in [
            ("home", vec!["shift"], "left"),
            ("end", vec!["shift"], "right"),
            ("home", vec!["ctrl"], "up"),
            ("end", vec!["ctrl"], "down"),
            ("home", vec!["ctrl", "shift"], "up"),
            ("end", vec!["ctrl", "shift"], "down"),
        ] {
            let mut target = vec!["command_left".to_owned()];
            if families.contains(&"shift") {
                target.push("shift_left".into());
            }
            target.push(arrow.into());
            rules.shortcuts.push(Shortcut {
                source: source.into(),
                modifiers: families.iter().map(|s| s.to_string()).collect(),
                target: Some(target),
            });
        }
        rules
    }

    #[test]
    fn all_six_shortcuts_override_single_key_and_physical_modifiers() {
        let rules = shortcut_rules();
        for rule in &rules.shortcuts {
            let mut engine = Engine::new(rules.clone());
            for family in &rule.modifiers {
                let source = format!("{}_left", family);
                engine.process(&source, &source, true);
            }
            let events = engine.process(&rule.source, &rule.source, true);
            let trigger = events
                .iter()
                .find(|e| e.down && !is_target_modifier(&e.key))
                .unwrap();
            let target = rule.target.as_ref().unwrap();
            assert_eq!(trigger.key, *target.last().unwrap());
            assert!(!trigger.modifiers.contains(&"ctrl_left".into()));
            assert!(trigger.modifiers.contains(&"command_left".into()));
            assert_eq!(
                trigger.modifiers.contains(&"shift_left".into()),
                rule.modifiers.contains(&"shift".into())
            );
            engine.release_all();
            assert!(engine.release_all().is_empty());
        }
    }

    #[test]
    fn ctrl_home_restores_only_physically_held_ctrl() {
        let mut engine = Engine::new(shortcut_rules());
        engine.process("ctrl_left", "ctrl_left", true);
        assert_eq!(
            pairs(engine.process("home", "home", true)),
            vec![
                ("ctrl_left".into(), false),
                ("command_left".into(), true),
                ("up".into(), true)
            ]
        );
        assert_eq!(
            pairs(engine.process("home", "home", false)),
            vec![
                ("up".into(), false),
                ("command_left".into(), false),
                ("ctrl_left".into(), true)
            ]
        );
        assert_eq!(
            pairs(engine.process("ctrl_left", "ctrl_left", false)),
            vec![("ctrl_left".into(), false)]
        );

        engine.process("ctrl_right", "ctrl_right", true);
        engine.process("home", "home", true);
        assert!(engine.process("ctrl_right", "ctrl_right", false).is_empty());
        assert_eq!(
            pairs(engine.process("home", "home", false)),
            vec![("up".into(), false), ("command_left".into(), false)]
        );
    }

    #[test]
    fn overlapping_shortcuts_share_targets_and_repeat_keeps_binding() {
        let mut engine = Engine::new(shortcut_rules());
        engine.process("ctrl_left", "ctrl_left", true);
        engine.process("home", "home", true);
        assert_eq!(
            pairs(engine.process("end", "end", true)),
            vec![("down".into(), true)]
        );
        assert_eq!(
            pairs(engine.process("home", "home", false)),
            vec![("up".into(), false)]
        );
        engine.process("ctrl_left", "ctrl_left", false);
        assert_eq!(
            pairs(engine.process("end", "end", true)),
            vec![("down".into(), true)]
        );
        assert_eq!(
            pairs(engine.process("end", "end", false)),
            vec![("down".into(), false), ("command_left".into(), false)]
        );
    }

    #[test]
    fn rapid_chords_and_focus_release_balance_all_targets() {
        let mut engine = Engine::new(shortcut_rules());
        for _ in 0..100 {
            let mut events = engine.process("ctrl_right", "ctrl_right", true);
            events.extend(engine.process("shift_right", "shift_right", true));
            events.extend(engine.process("home", "home", true));
            events.extend(engine.release_all());
            let mut balance = BTreeMap::new();
            for event in events {
                let entry = balance.entry(event.key).or_insert(0);
                if event.down {
                    assert_eq!(*entry, 0);
                    *entry += 1;
                } else {
                    assert_eq!(*entry, 1);
                    *entry -= 1;
                }
            }
            assert!(balance.values().all(|count| *count == 0));
        }
    }

    #[test]
    fn disabled_shift_avoids_host_unicode_and_keeps_raw_key_release() {
        let mut rules = preset();
        rules.modifiers.insert("shift_left".into(), None);
        let mut engine = Engine::new(rules);
        engine.process("shift_left", "shift_left", true);
        assert!(engine.requires_raw_text());
        assert!(engine.process("key_a", "raw_0", true)[0].raw_text);
        engine.process("shift_left", "shift_left", false);
        assert!(!engine.requires_raw_text());
        assert!(engine.process("key_a", "raw_0", true)[0].raw_text);
        assert!(engine.process("key_a", "raw_0", false)[0].raw_text);
    }

    #[test]
    fn equivalent_shift_preserves_text_but_changed_modifiers_and_hotkeys_require_raw() {
        let mut rules = preset();
        rules
            .modifiers
            .insert("shift_left".into(), Some("shift_right".into()));
        rules
            .modifiers
            .insert("ctrl_left".into(), Some("shift_left".into()));
        let mut engine = Engine::new(rules);
        engine.process("shift_left", "shift_left", true);
        assert!(!engine.requires_raw_text());
        assert!(!engine.process("key_a", "raw_0", true)[0].raw_text);
        engine.process("shift_left", "shift_left", false);
        engine.process("ctrl_left", "ctrl_left", true);
        assert!(engine.requires_raw_text());
        assert!(engine.process("key_a", "raw_0", true)[0].raw_text);
        engine.process("ctrl_left", "ctrl_left", false);
        assert!(engine.process("key_a", "raw_0", false)[0].raw_text);

        let mut engine = Engine::new(preset());
        engine.process("ctrl_left", "ctrl_left", true);
        assert!(engine.process("key_a", "raw_0", true)[0].raw_text);
        engine.process("ctrl_left", "ctrl_left", false);
        assert!(engine.process("key_a", "raw_0", false)[0].raw_text);
    }

    #[test]
    fn deterministic_mixed_input_keeps_receiver_key_state_balanced() {
        let mut rules = shortcut_rules();
        rules
            .modifiers
            .insert("alt_right".into(), Some("command_left".into()));
        rules.modifiers.insert("win_right".into(), None);
        rules.keys.insert("insert".into(), None);
        rules
            .keys
            .insert("delete".into(), Some(vec!["backspace".into()]));
        let inputs = [
            ("ctrl_left", "ctrl_left"),
            ("ctrl_right", "ctrl_right"),
            ("win_left", "command_left"),
            ("win_right", "command_right"),
            ("alt_left", "option_left"),
            ("alt_right", "option_right"),
            ("shift_left", "shift_left"),
            ("shift_right", "shift_right"),
            ("home", "home"),
            ("end", "end"),
            ("insert", "insert"),
            ("delete", "delete"),
            ("backspace", "backspace"),
            ("key_a", "raw_0"),
            ("key_c", "raw_8"),
            ("key_v", "raw_9"),
        ];
        let mut engine = Engine::new(rules);
        let mut receiver = BTreeSet::new();
        let mut seed = 0xD3_5C_2026u64;
        for step in 0..=5000 {
            seed = seed
                .wrapping_mul(6364136223846793005)
                .wrapping_add(1442695040888963407);
            let outputs = if step == 5000 || (seed >> 32) % 31 == 0 {
                engine.release_all()
            } else {
                let (source, target) = inputs[((seed >> 16) as usize) % inputs.len()];
                engine.process(source, target, seed & 3 != 0)
            };
            for output in outputs {
                if output.down {
                    let first_down = receiver.insert(output.key.clone());
                    assert!(
                        first_down || !is_target_modifier(&output.key),
                        "duplicate modifier down at step {step}: {output:?}"
                    );
                } else {
                    assert!(
                        receiver.remove(&output.key),
                        "unmatched key up at step {step}: {output:?}"
                    );
                }
                let modifiers: Vec<_> = receiver
                    .iter()
                    .filter(|key| is_target_modifier(key))
                    .cloned()
                    .collect();
                assert_eq!(
                    output.modifiers, modifiers,
                    "target modifier snapshot at step {step}"
                );
            }
        }
        assert!(receiver.is_empty());
        assert!(engine.release_all().is_empty());
    }
}
