import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/models/custom_keyboard_mapping.dart';

void main() {
  test(
      'built-in presets have distinct modifier targets and Windows navigation rules',
      () {
    final configs = [
      CustomKeyboardMappingConfig(),
      CustomKeyboardMappingConfig.windowsToMacOS(),
      CustomKeyboardMappingConfig.windowsHabits()
    ];
    final expected = [
      [
        'ctrl_left',
        'ctrl_right',
        'command_left',
        'command_right',
        'option_left',
        'option_right',
        'shift_left',
        'shift_right'
      ],
      [
        'ctrl_left',
        'ctrl_right',
        'option_left',
        'option_right',
        'command_left',
        'command_right',
        'shift_left',
        'shift_right'
      ],
      [
        'command_left',
        'command_right',
        'option_left',
        'option_right',
        'ctrl_left',
        'ctrl_right',
        'shift_left',
        'shift_right'
      ],
    ];
    for (var i = 0; i < configs.length; i++) {
      expect(
          keyboardMappingSourceModifiers
              .map(configs[i].modifierTarget)
              .toList(),
          expected[i]);
    }
    expect(configs.map((config) => config.preset).toSet(),
        {'default', 'mac', 'habits'});
    final fixture = CustomKeyboardMappingConfig.parse(
        File('test/fixtures/windows_habits_keyboard_mapping.json')
            .readAsStringSync());
    expect(fixture.preset, 'habits');
    expect(configs[2].shortcuts.length, 30);
    for (final rule in fixture.shortcuts) {
      expect(configs[2].shortcut(rule.source, rule.modifiers)!.target,
          rule.target);
    }
    final edited = configs[2].copy();
    edited.keys['page_up'] = ['command_left', 'up'];
    edited.keys['page_down'] = ['command_left', 'down'];
    expect(edited.copy().keys['page_up'], ['command_left', 'up']);
    expect(edited.copy().preset, 'custom');
    for (final config in configs.skip(1)) {
      expect(config.keys['home'], ['command_left', 'left']);
      expect(config.keys['end'], ['command_left', 'right']);
    }
  });
  test(
      'saved preset is recognized from rules regardless of enabled or row order',
      () {
    expect(CustomKeyboardMappingConfig().copy().preset, 'default');
    final mac = CustomKeyboardMappingConfig.windowsToMacOS()..enabled = false;
    expect(mac.copy().preset, 'mac');
    final fixture = CustomKeyboardMappingConfig.parse(
        File('test/fixtures/jump_desktop_windows_macos_keyboard_mapping.json')
            .readAsStringSync());
    final jump = CustomKeyboardMappingConfig.jumpDesktop();
    expect(jump.preset, 'custom');
    expect(fixture.preset, 'custom');
    expect(jump.shortcuts.length, 13);
    expect(jump.modifiers, fixture.modifiers);
    for (final rule in fixture.shortcuts) {
      expect(jump.shortcut(rule.source, rule.modifiers)!.target, rule.target);
    }
    fixture.shortcuts.setAll(0, fixture.shortcuts.reversed.toList());
    fixture.enabled = false;
    expect(fixture.copy().preset, 'custom');
    fixture.modifiers['ctrl_right'] = 'command_right';
    expect(fixture.copy().preset, 'custom');
  });
  test('Windows to macOS preset matches shared Rust and Dart fixture', () {
    final fixture = CustomKeyboardMappingConfig.parse(
        File('test/fixtures/windows_macos_keyboard_mapping.json')
            .readAsStringSync());
    Map<String, dynamic> semantic(CustomKeyboardMappingConfig config) => {
          'enabled': config.enabled,
          'modifiers': config.modifiers,
          'keys': config.keys,
          'shortcuts': {
            for (final rule in config.shortcuts) rule.identity: rule.target
          },
        };
    expect(semantic(CustomKeyboardMappingConfig.windowsToMacOS()),
        semantic(fixture));
  });

  test('disabled default and Windows to macOS preset roundtrip', () {
    expect(CustomKeyboardMappingConfig().enabled, isFalse);
    final config = CustomKeyboardMappingConfig.windowsToMacOS();
    expect(config.enabled, isTrue);
    expect(config.modifiers.length, 8);
    expect(config.modifiers['ctrl_left'], 'ctrl_left');
    expect(config.modifiers['win_right'], 'option_right');
    expect(config.modifiers['alt_left'], 'command_left');
    expect(config.keys['home'], ['command_left', 'left']);
    expect(config.keys['end'], ['command_left', 'right']);
    expect(config.keys.containsKey('delete'), isFalse);
    expect(config.shortcuts.length, 6);
    expect(config.shortcut('home', ['ctrl'])!.target, ['command_left', 'up']);
    expect(config.shortcut('end', ['shift', 'ctrl'])!.target,
        ['command_left', 'shift_left', 'down']);
    expect(config.warnings, isEmpty);
    expect(
        CustomKeyboardMappingConfig.parse(config.encode(pretty: true)).toJson(),
        config.toJson());
    final copy = config.copy()..modifiers['ctrl_left'] = null;
    expect(config.modifiers['ctrl_left'], 'ctrl_left');
    expect(copy.modifiers['ctrl_left'], isNull);
  });

  test(
      'strict import rejects unknown fields versions types keys and duplicate rules',
      () {
    final base = CustomKeyboardMappingConfig.windowsToMacOS().toJson();
    Map<String, dynamic> fresh() => jsonDecode(jsonEncode(base));
    final malformed = <dynamic>[
      null,
      [],
      'bad',
      1,
      fresh()..remove('enabled'),
      fresh()..['version'] = 2,
      fresh()..['version'] = 1.0,
      fresh()..['enabled'] = 1,
      fresh()..['password'] = 'do not import',
      fresh()..['keys'] = 'bad',
      fresh()
        ..['modifiers'] = [
          {'source': 'ctrl_left'}
        ],
      fresh()
        ..['keys'] = [
          {'source': 'home'}
        ],
      fresh()
        ..['shortcuts'] = [
          {
            'source': 'home',
            'modifiers': ['ctrl']
          }
        ],
      fresh()
        ..['modifiers'] = [
          {'source': 'unknown', 'target': null}
        ],
      fresh()
        ..['modifiers'] = [
          {'source': 'ctrl_left', 'target': 'unknown'}
        ],
      fresh()
        ..['keys'] = [
          {
            'source': 'home',
            'target': ['unknown']
          }
        ],
      fresh()
        ..['keys'] = [
          {'source': 'home', 'target': []}
        ],
      fresh()
        ..['keys'] = [
          {
            'source': 'home',
            'target': ['left', 'right']
          }
        ],
      fresh()
        ..['keys'] = [
          {
            'source': 'home',
            'target': ['command_left', 'command_left', 'left']
          }
        ],
      fresh()
        ..['keys'] = [
          {
            'source': 'home',
            'target': ['left'],
            'extra': false
          }
        ],
      fresh()
        ..['shortcuts'] = [
          {'source': 'home', 'modifiers': [], 'target': null}
        ],
      fresh()
        ..['shortcuts'] = [
          {
            'source': 'home',
            'modifiers': ['ctrl', 'ctrl'],
            'target': null
          }
        ],
      fresh()
        ..['shortcuts'] = [
          {
            'source': 'home',
            'modifiers': ['unknown'],
            'target': null
          }
        ],
      fresh()
        ..['keys'] = [
          {'source': 'home', 'target': null},
          {
            'source': 'home',
            'target': ['left']
          },
        ],
      fresh()
        ..['modifiers'] = [
          {'source': 'ctrl_left', 'target': null},
          {'source': 'ctrl_left', 'target': 'ctrl_right'},
        ],
      fresh()
        ..['shortcuts'] = [
          {
            'source': 'home',
            'modifiers': ['ctrl', 'shift'],
            'target': null
          },
          {
            'source': 'home',
            'modifiers': ['shift', 'ctrl'],
            'target': ['left']
          },
        ],
    ];
    for (final config in malformed) {
      expect(() => CustomKeyboardMappingConfig.parse(jsonEncode(config)),
          throwsFormatException,
          reason: '$config');
    }
    expect(() => CustomKeyboardMappingConfig.parse('{'), throwsFormatException);
    expect(
        () => CustomKeyboardMappingConfig.parse(
            ' ' * (keyboardMappingMaxBytes + 1)),
        throwsFormatException);
    expect(
        () => CustomKeyboardMappingConfig.parse(
            '中' * (keyboardMappingMaxBytes ~/ 3 + 1)),
        throwsFormatException);
  });

  test(
      'shared modifier targets warn and disabled keys remain explicit on export',
      () {
    final implicit =
        CustomKeyboardMappingConfig(modifiers: {'ctrl_left': 'ctrl_right'});
    expect(implicit.warnings, ['Shared modifier target: ctrl_right']);
    implicit.modifiers['ctrl_right'] = null;
    expect(implicit.warnings, isEmpty);
    final config = CustomKeyboardMappingConfig.windowsToMacOS();
    config.modifiers['ctrl_right'] = 'ctrl_left';
    config.keys['delete'] = null;
    expect(config.warnings, ['Shared modifier target: ctrl_left']);
    final restored = CustomKeyboardMappingConfig.parse(config.encode());
    expect(restored.keys.containsKey('delete'), isTrue);
    expect(restored.keys['delete'], isNull);
    expect(restored.keys.containsKey('insert'), isFalse);
    expect(restored.toJson().keys.toSet(),
        {'version', 'enabled', 'modifiers', 'keys', 'shortcuts'});
  });

  test(
      'device override including disabled wins global and corrupt config is safe',
      () {
    final global = CustomKeyboardMappingConfig.windowsToMacOS().encode();
    final disabled = CustomKeyboardMappingConfig().encode();
    expect(resolveCustomKeyboardMapping(global: global).enabled, isTrue);
    expect(resolveCustomKeyboardMapping(device: '', global: global).enabled,
        isTrue);
    expect(
        resolveCustomKeyboardMapping(device: disabled, global: global).enabled,
        isFalse);
    expect(resolveCustomKeyboardMapping(device: '{', global: global).enabled,
        isFalse);
    expect(resolveCustomKeyboardMapping(global: '{').enabled, isFalse);
    expect(resolveCustomKeyboardMapping().enabled, isFalse);
  });
}
