import 'dart:convert';

const customKeyboardMappingKey = 'custom-keyboard-mapping-v1';
const keyboardMappingMaxBytes = 64 * 1024;
const keyboardMappingSourceModifiers = [
  'ctrl_left',
  'ctrl_right',
  'win_left',
  'win_right',
  'alt_left',
  'alt_right',
  'shift_left',
  'shift_right',
];
const keyboardMappingTargetModifiers = [
  'ctrl_left',
  'ctrl_right',
  'command_left',
  'command_right',
  'option_left',
  'option_right',
  'shift_left',
  'shift_right',
];
const keyboardMappingOriginalModifiers = {
  'ctrl_left': 'ctrl_left',
  'ctrl_right': 'ctrl_right',
  'win_left': 'command_left',
  'win_right': 'command_right',
  'alt_left': 'option_left',
  'alt_right': 'option_right',
  'shift_left': 'shift_left',
  'shift_right': 'shift_right',
};
const keyboardMappingSourceKeys = [
  'home',
  'end',
  'page_up',
  'page_down',
  'insert',
  'delete',
  'backspace'
];
const keyboardMappingTargetKeys = [
  ...keyboardMappingSourceKeys,
  'left',
  'right',
  'up',
  'down',
  'tab',
  'f4',
  'f',
  'q',
  'w',
  'y',
  'z',
  'c',
  'v',
];
const keyboardMappingShortcutSourceKeys = [
  ...keyboardMappingSourceKeys,
  'tab',
  'left',
  'right',
  'up',
  'down',
  'f4',
  'f',
  'y',
  'c',
  'v',
];
const keyboardMappingModifierFamilies = ['ctrl', 'win', 'alt', 'shift'];

class KeyboardMappingShortcut {
  final String source;
  final List<String> modifiers;
  List<String>? target;

  KeyboardMappingShortcut(this.source, this.modifiers, this.target);

  String get identity => '$source:${(modifiers.toList()..sort()).join('+')}';

  Map<String, dynamic> toJson() => {
        'source': source,
        'modifiers': modifiers,
        'target': target,
      };
}

class CustomKeyboardMappingConfig {
  bool enabled;
  final Map<String, String?> modifiers;
  final Map<String, List<String>?> keys;
  final List<KeyboardMappingShortcut> shortcuts;

  CustomKeyboardMappingConfig({
    this.enabled = false,
    Map<String, String?>? modifiers,
    Map<String, List<String>?>? keys,
    List<KeyboardMappingShortcut>? shortcuts,
  })  : modifiers = modifiers ?? {},
        keys = keys ?? {},
        shortcuts = shortcuts ?? [];

  factory CustomKeyboardMappingConfig.windowsToMacOS() {
    final config = CustomKeyboardMappingConfig(enabled: true);
    for (final source in keyboardMappingSourceModifiers) {
      config.modifiers[source] = source
          .replaceFirst('win_', 'option_')
          .replaceFirst('alt_', 'command_');
    }
    config.keys['home'] = ['command_left', 'left'];
    config.keys['end'] = ['command_left', 'right'];
    for (final source in ['home', 'end']) {
      for (final mods in [
        ['shift'],
        ['ctrl'],
        ['ctrl', 'shift'],
      ]) {
        config.shortcuts.add(KeyboardMappingShortcut(source, mods, [
          'command_left',
          if (mods.contains('shift')) 'shift_left',
          if (mods.contains('ctrl'))
            (source == 'home' ? 'up' : 'down')
          else
            (source == 'home' ? 'left' : 'right'),
        ]));
      }
    }
    return config;
  }

  factory CustomKeyboardMappingConfig.jumpDesktop() =>
      CustomKeyboardMappingConfig(
        enabled: true,
        modifiers: {'ctrl_left': 'command_left'},
        shortcuts: [
          KeyboardMappingShortcut('tab', ['ctrl'], ['ctrl_left', 'tab']),
          KeyboardMappingShortcut(
              'tab', ['ctrl', 'shift'], ['ctrl_left', 'shift_left', 'tab']),
          KeyboardMappingShortcut(
              'tab', ['ctrl', 'alt'], ['command_left', 'tab']),
          for (final key in ['left', 'right'])
            KeyboardMappingShortcut(key, ['alt'], ['command_left', key]),
          KeyboardMappingShortcut('f4', ['alt'], ['command_left', 'q']),
          KeyboardMappingShortcut('f4', ['ctrl'], ['command_left', 'w']),
          KeyboardMappingShortcut(
              'y', ['ctrl'], ['shift_left', 'command_left', 'z']),
          KeyboardMappingShortcut(
              'f', ['ctrl', 'win'], ['ctrl_left', 'command_left', 'f']),
          for (final key in ['left', 'right'])
            for (final mods in [
              ['ctrl'],
              ['ctrl', 'alt']
            ])
              KeyboardMappingShortcut(key, mods, ['ctrl_left', key]),
        ],
      );

  factory CustomKeyboardMappingConfig.windowsHabits() {
    final config = CustomKeyboardMappingConfig.windowsToMacOS();
    for (final side in ['left', 'right']) {
      config.modifiers['ctrl_$side'] = 'command_$side';
      config.modifiers['alt_$side'] = 'ctrl_$side';
    }
    config.shortcuts.addAll([
      KeyboardMappingShortcut('tab', ['ctrl'], ['ctrl_left', 'tab']),
      KeyboardMappingShortcut(
          'tab', ['ctrl', 'shift'], ['ctrl_left', 'shift_left', 'tab']),
      KeyboardMappingShortcut('tab', ['alt'], ['command_left', 'tab']),
      KeyboardMappingShortcut(
          'tab', ['alt', 'shift'], ['command_left', 'shift_left', 'tab']),
      KeyboardMappingShortcut('tab', ['ctrl', 'alt'], ['command_left', 'tab']),
      KeyboardMappingShortcut('f4', ['alt'], ['command_left', 'q']),
      KeyboardMappingShortcut('f4', ['ctrl'], ['command_left', 'w']),
      KeyboardMappingShortcut(
          'y', ['ctrl'], ['command_left', 'shift_left', 'z']),
      for (final arrow in ['left', 'right', 'up', 'down'])
        for (final shift in [false, true])
          KeyboardMappingShortcut(arrow, ['ctrl', if (shift) 'shift'],
              ['option_left', if (shift) 'shift_left', arrow]),
      KeyboardMappingShortcut(
          'backspace', ['ctrl'], ['option_left', 'backspace']),
      KeyboardMappingShortcut('delete', ['ctrl'], ['option_left', 'delete']),
      KeyboardMappingShortcut('insert', ['ctrl'], ['command_left', 'c']),
      KeyboardMappingShortcut('insert', ['shift'], ['command_left', 'v']),
      KeyboardMappingShortcut(
          'page_up', ['ctrl'], ['ctrl_left', 'shift_left', 'tab']),
      KeyboardMappingShortcut('page_down', ['ctrl'], ['ctrl_left', 'tab']),
      for (final arrow in ['left', 'right'])
        KeyboardMappingShortcut(arrow, ['alt'], ['command_left', arrow]),
    ]);
    return config;
  }

  String? modifierTarget(String source) => modifiers.containsKey(source)
      ? modifiers[source]
      : keyboardMappingOriginalModifiers[source];

  String get preset {
    if (modifiers.isEmpty && keys.isEmpty && shortcuts.isEmpty) {
      return 'default';
    }
    if (_rulesSignature ==
        CustomKeyboardMappingConfig.windowsToMacOS()._rulesSignature) {
      return 'mac';
    }
    if (_rulesSignature ==
        CustomKeyboardMappingConfig.windowsHabits()._rulesSignature) {
      return 'habits';
    }
    return 'custom';
  }

  String get _rulesSignature {
    List<String>? sorted(List<String>? value) =>
        value == null ? null : (value.toList()..sort());
    final rules = <List<Object?>>[
      for (final rule in modifiers.entries) ['modifier', rule.key, rule.value],
      for (final rule in keys.entries) ['key', rule.key, sorted(rule.value)],
      for (final rule in shortcuts)
        ['shortcut', rule.identity, sorted(rule.target)],
    ];
    rules.sort((a, b) => '${a[0]}:${a[1]}'.compareTo('${b[0]}:${b[1]}'));
    return jsonEncode(rules);
  }

  factory CustomKeyboardMappingConfig.parse(String raw) {
    if (utf8.encode(raw).length > keyboardMappingMaxBytes) {
      throw const FormatException('Keyboard mapping exceeds 64 KiB');
    }
    final value = jsonDecode(raw);
    final json = _fields(
        value, {'version', 'enabled', 'modifiers', 'keys', 'shortcuts'});
    if (json['version'] is! int ||
        json['version'] != 1 ||
        json['enabled'] is! bool) {
      throw const FormatException(
          'Unsupported version or invalid enabled field');
    }
    for (final field in ['modifiers', 'keys', 'shortcuts']) {
      if (json[field] is! List) {
        throw FormatException('Invalid $field list');
      }
    }
    final config = CustomKeyboardMappingConfig(enabled: json['enabled']);
    if ((json['modifiers'] as List).length > 8 ||
        (json['keys'] as List).length > keyboardMappingSourceKeys.length ||
        (json['shortcuts'] as List).length > 75) {
      throw const FormatException('Too many keyboard mapping rules');
    }
    for (final item in json['modifiers']) {
      final rule = _fields(item, {'source', 'target'});
      final source = rule['source'];
      final target = rule['target'];
      if (!keyboardMappingSourceModifiers.contains(source) ||
          config.modifiers.containsKey(source) ||
          (target != null &&
              !keyboardMappingTargetModifiers.contains(target))) {
        throw const FormatException('Invalid or duplicate modifier rule');
      }
      config.modifiers[source] = target;
    }
    for (final item in json['keys']) {
      final rule = _fields(item, {'source', 'target'});
      final source = rule['source'];
      if (!keyboardMappingSourceKeys.contains(source) ||
          config.keys.containsKey(source)) {
        throw const FormatException('Invalid or duplicate navigation rule');
      }
      config.keys[source] = _target(rule['target']);
    }
    final seen = <String>{};
    for (final item in json['shortcuts']) {
      final rule = _fields(item, {'source', 'modifiers', 'target'});
      final source = rule['source'];
      final mods = rule['modifiers'];
      if (!keyboardMappingShortcutSourceKeys.contains(source) ||
          mods is! List ||
          mods.isEmpty ||
          mods.length > 4 ||
          mods.any((mod) => !keyboardMappingModifierFamilies.contains(mod)) ||
          mods.toSet().length != mods.length) {
        throw const FormatException('Invalid shortcut source or modifiers');
      }
      final shortcut = KeyboardMappingShortcut(
          source, List<String>.from(mods), _target(rule['target']));
      if (!seen.add(shortcut.identity)) {
        throw const FormatException('Duplicate shortcut');
      }
      config.shortcuts.add(shortcut);
    }
    return config;
  }

  static Map<String, dynamic> _fields(dynamic value, Set<String> fields) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(fields).isNotEmpty ||
        fields.difference(value.keys.toSet()).isNotEmpty) {
      throw const FormatException('Invalid or unknown keyboard mapping fields');
    }
    return value;
  }

  static List<String>? _target(dynamic value) {
    if (value == null) return null;
    if (value is! List ||
        value.isEmpty ||
        value.length > 9 ||
        value.any((key) =>
            !keyboardMappingTargetModifiers.contains(key) &&
            !keyboardMappingTargetKeys.contains(key)) ||
        value.toSet().length != value.length ||
        value.where((key) => keyboardMappingTargetKeys.contains(key)).length >
            1) {
      throw const FormatException('Invalid target key sequence');
    }
    return List<String>.from(value);
  }

  List<String> get warnings {
    final targets = <String>{};
    return [
      for (final source in keyboardMappingSourceModifiers)
        for (final target in [
          modifiers.containsKey(source)
              ? modifiers[source]
              : source
                  .replaceFirst('win_', 'command_')
                  .replaceFirst('alt_', 'option_')
        ])
          if (target != null && !targets.add(target))
            'Shared modifier target: $target',
    ];
  }

  KeyboardMappingShortcut? shortcut(String source, List<String> modifiers) {
    final id = KeyboardMappingShortcut(source, modifiers, null).identity;
    for (final rule in shortcuts) {
      if (rule.identity == id) return rule;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'version': 1,
        'enabled': enabled,
        'modifiers': [
          for (final rule in modifiers.entries)
            {'source': rule.key, 'target': rule.value},
        ],
        'keys': [
          for (final rule in keys.entries)
            {'source': rule.key, 'target': rule.value},
        ],
        'shortcuts': shortcuts.map((rule) => rule.toJson()).toList(),
      };

  String encode({bool pretty = false}) {
    final raw = pretty
        ? const JsonEncoder.withIndent('  ').convert(toJson())
        : jsonEncode(toJson());
    CustomKeyboardMappingConfig.parse(raw);
    return raw;
  }

  CustomKeyboardMappingConfig copy() =>
      CustomKeyboardMappingConfig.parse(encode());
}

CustomKeyboardMappingConfig resolveCustomKeyboardMapping(
    {String? device, String? global}) {
  final raw = device != null && device.isNotEmpty ? device : global;
  if (raw == null || raw.isEmpty) return CustomKeyboardMappingConfig();
  try {
    return CustomKeyboardMappingConfig.parse(raw);
  } on FormatException {
    return CustomKeyboardMappingConfig();
  }
}
