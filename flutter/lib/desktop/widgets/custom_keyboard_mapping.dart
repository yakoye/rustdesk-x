import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../common.dart';
import '../../consts.dart';
import '../../models/custom_keyboard_mapping.dart';
import '../../models/model.dart';
import '../../models/platform_model.dart';
import '../../models/state_model.dart';

Future<void> showCustomKeyboardMapping(FFI ffi) async {
  await ffi.dialogManager.show<void>((setState, close, context) {
    return CustomAlertDialog(
      title: Text(translate('Custom keyboard mapping')),
      contentBoxConstraints: const BoxConstraints(maxWidth: 760),
      content: _CustomKeyboardMappingDialog(ffi: ffi, close: close),
      onCancel: close,
    );
  });
}

class _CustomKeyboardMappingDialog extends StatefulWidget {
  const _CustomKeyboardMappingDialog({required this.ffi, required this.close});

  final FFI ffi;
  final VoidCallback close;

  @override
  State<_CustomKeyboardMappingDialog> createState() =>
      _CustomKeyboardMappingDialogState();
}

class _CustomKeyboardMappingDialogState
    extends State<_CustomKeyboardMappingDialog> {
  CustomKeyboardMappingConfig _config = CustomKeyboardMappingConfig();
  String _deviceRaw = '';
  String _globalRaw = '';
  String _scope = 'device';
  String _preset = 'custom';
  String _message = '';
  bool _busy = true;

  bool get _supported =>
      isWindows &&
      widget.ffi.ffiModel.pi.platform == kPeerPlatformMacOS &&
      stateGlobal.getInputSource() == 'Input source 1';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _deviceRaw = await bind.sessionGetFlutterOption(
              sessionId: widget.ffi.sessionId, k: customKeyboardMappingKey) ??
          '';
      _globalRaw = bind.getLocalFlutterOption(k: customKeyboardMappingKey);
      if (mounted) setState(_selectScope);
    } catch (error) {
      if (mounted) setState(() => _message = '${translate('Error')}: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _selectScope() {
    final raw = _scope == 'global'
        ? _globalRaw
        : (_deviceRaw.isEmpty ? _globalRaw : _deviceRaw);
    _message = '';
    if (raw.isEmpty) {
      _config = CustomKeyboardMappingConfig();
    } else {
      try {
        _config = CustomKeyboardMappingConfig.parse(raw);
      } on FormatException catch (error) {
        _config = CustomKeyboardMappingConfig();
        _message =
            '${translate('Invalid configuration; original keyboard behavior is active')}: ${error.message}';
      }
    }
    _preset = _config.preset;
  }

  Future<void> _action(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      await operation();
    } on FormatException catch (error) {
      if (mounted) {
        setState(() => _message =
            '${translate('Invalid configuration')}: ${error.message}');
      }
    } catch (error) {
      if (mounted) setState(() => _message = '${translate('Error')}: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() => _action(() async {
        if (_config.enabled && !_supported) {
          throw FormatException(translate(
              'Mapping requires Windows to macOS and Input source 1'));
        }
        if (widget.ffi.ffiModel.viewOnly) {
          throw FormatException(translate('View only'));
        }
        final raw = _config.encode();
        if (_scope == 'global') {
          await bind.setLocalFlutterOption(k: customKeyboardMappingKey, v: raw);
          _globalRaw = raw;
          if (bind.getLocalFlutterOption(k: customKeyboardMappingKey) != raw) {
            throw const FormatException(
                'Global configuration was not persisted');
          }
        } else {
          await bind.sessionSetFlutterOption(
              sessionId: widget.ffi.sessionId,
              k: customKeyboardMappingKey,
              v: raw);
          _deviceRaw = raw;
          if (await bind.sessionGetFlutterOption(
                  sessionId: widget.ffi.sessionId,
                  k: customKeyboardMappingKey) !=
              raw) {
            throw const FormatException(
                'Device configuration was not persisted');
          }
        }
        if (mounted) setState(() => _message = translate('Saved and applied'));
      });

  Future<void> _resetDevice() => _action(() async {
        await bind.sessionSetFlutterOption(
            sessionId: widget.ffi.sessionId,
            k: customKeyboardMappingKey,
            v: '');
        final stored = await bind.sessionGetFlutterOption(
            sessionId: widget.ffi.sessionId, k: customKeyboardMappingKey);
        if (stored != null && stored.isNotEmpty) {
          throw const FormatException('Device override was not reset');
        }
        if (mounted) {
          setState(() {
            _deviceRaw = '';
            _scope = 'device';
            _selectScope();
            _message = translate('Device reset; global default is active');
          });
        }
      });

  Future<void> _import() => _action(() async {
        final result = await FilePicker.platform
            .pickFiles(type: FileType.custom, allowedExtensions: ['json']);
        final path = result?.files.single.path;
        if (path == null) return;
        final file = File(path);
        if (await file.length() > keyboardMappingMaxBytes) {
          throw const FormatException('Keyboard mapping exceeds 64 KiB');
        }
        final config =
            CustomKeyboardMappingConfig.parse(await file.readAsString());
        if (mounted) {
          setState(() {
            _config = config;
            _preset = _config.preset;
            _message = translate('Imported; save to apply');
          });
        }
      });

  Future<void> _export() => _action(() async {
        final raw = _config.encode(pretty: true);
        final path = await FilePicker.platform.saveFile(
            dialogTitle: translate('Export configuration'),
            fileName: 'rustdesk-keyboard-mapping-v1.json',
            type: FileType.custom,
            allowedExtensions: ['json']);
        if (path == null) return;
        await File(path).writeAsString(raw, flush: true);
        if (mounted) {
          setState(() => _message = translate('Configuration exported'));
        }
      });

  void _edit(VoidCallback change) {
    setState(() {
      change();
      _preset = _config.preset;
      _message = '';
    });
  }

  String _label(String key, {bool target = false}) {
    if (target && key == 'ctrl') return 'Control ⌃';
    // Keycap names must not use navigation/action translations such as Home → 主页.
    const keycaps = {
      'home': 'Home',
      'end': 'End',
      'page_up': 'Page Up',
      'page_down': 'Page Down',
      'insert': 'Insert',
      'delete': 'Delete',
      'backspace': 'Backspace',
      'left': '←',
      'right': '→',
      'up': '↑',
      'down': '↓',
      'ctrl': 'Ctrl',
      'win': 'Win',
      'alt': 'Alt',
      'shift': 'Shift',
      'tab': 'Tab',
      'f4': 'F4',
      'f': 'F',
      'q': 'Q',
      'w': 'W',
      'y': 'Y',
      'z': 'Z',
      'c': 'C',
      'v': 'V',
    };
    if (keycaps.containsKey(key)) return keycaps[key]!;
    final modifiers = {
      'ctrl': target ? 'Control ⌃' : 'Ctrl',
      'win': 'Win',
      'alt': 'Alt',
      'shift': 'Shift',
      'command': 'Command ⌘',
      'option': 'Option ⌥',
    };
    final parts = key.split('_');
    if (parts.length == 2 && modifiers.containsKey(parts[0])) {
      final side = parts[1] == 'left' ? 'Left' : 'Right';
      return '${translate(side)} ${modifiers[parts[0]]}';
    }
    return key;
  }

  Widget _row(String label, Widget control) => Padding(
        key: ValueKey('keyboard-mapping-$label'),
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          SizedBox(width: 206, child: Text(label)),
          Expanded(child: control),
        ]),
      );

  Widget _choice(String value, Map<String, String> choices,
          ValueChanged<String?>? onSelected) =>
      SizedBox(
          height: 56,
          child: LayoutBuilder(
              builder: (context, constraints) => DropdownMenu<String>(
                    width: constraints.maxWidth,
                    menuHeight: 320,
                    initialSelection: value,
                    enabled: onSelected != null,
                    requestFocusOnTap: false,
                    enableSearch: false,
                    dropdownMenuEntries: [
                      for (final choice in choices.entries)
                        DropdownMenuEntry(
                            value: choice.key, label: choice.value),
                    ],
                    onSelected: onSelected,
                    inputDecorationTheme: const InputDecorationTheme(
                        isDense: true, border: UnderlineInputBorder()),
                  )));

  Widget _modifier(String source) {
    final value = !_config.modifiers.containsKey(source)
        ? 'original'
        : (_config.modifiers[source] ?? 'disabled');
    return _row(
        _label(source),
        _choice(
            value,
            {
              'original':
                  '${translate('Original key')} → ${_label(keyboardMappingOriginalModifiers[source]!, target: true)}',
              'disabled': translate('Disabled'),
              for (final target in keyboardMappingTargetModifiers)
                target: _label(target, target: true),
            },
            _busy
                ? null
                : (value) {
                    if (value == null) return;
                    _edit(() {
                      if (value == 'original') {
                        _config.modifiers.remove(source);
                      } else {
                        _config.modifiers[source] =
                            value == 'disabled' ? null : value;
                      }
                    });
                  }));
  }

  Future<void> _customTarget(
      List<String>? current, void Function(List<String>) save) async {
    final modifiers = <String>{
      ...?current?.where(keyboardMappingTargetModifiers.contains)
    };
    String main = (current ?? <String>[])
        .firstWhere(keyboardMappingTargetKeys.contains, orElse: () => 'left');
    final result = await widget.ffi.dialogManager.show<List<String>>(
      (setDialogState, close, context) => CustomAlertDialog(
        title: Text(translate('Target key combination')),
        content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
                child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final modifier in keyboardMappingTargetModifiers)
                  CheckboxListTile(
                      dense: true,
                      title: Text(_label(modifier, target: true)),
                      value: modifiers.contains(modifier),
                      onChanged: (on) => setDialogState(() {
                            if (on == true) {
                              modifiers.add(modifier);
                            } else {
                              modifiers.remove(modifier);
                            }
                          })),
                _choice(main, {
                  for (final key in keyboardMappingTargetKeys)
                    key: _label(key, target: true)
                }, (key) {
                  if (key != null) setDialogState(() => main = key);
                }),
              ],
            ))),
        actions: [
          TextButton(
              onPressed: () => close(), child: Text(translate('Cancel'))),
          TextButton(
              onPressed: () => close([...modifiers, main]),
              child: Text(translate('OK'))),
        ],
        onCancel: close,
      ),
    );
    if (result != null && mounted) _edit(() => save(result));
  }

  Widget _target(String label, bool exists, List<String>? target,
      VoidCallback remove, void Function(List<String>?) save) {
    final choices = <String, String>{
      'original': translate('No override'),
      'disabled': translate('Disabled'),
      for (final key in keyboardMappingTargetKeys)
        key: ['home', 'end'].contains(key)
            ? '${_label(key, target: true)} (${translate('Mac native key')})'
            : _label(key, target: true),
      for (final arrow in ['left', 'right', 'up', 'down']) ...{
        'command_left+$arrow':
            'Command + ${_label(arrow)}${arrow == 'left' ? ' (${translate('Line start')})' : arrow == 'right' ? ' (${translate('Line end')})' : ''}',
        'command_left+shift_left+$arrow': 'Command + Shift + ${_label(arrow)}',
      },
    };
    final value = !exists
        ? 'original'
        : target == null
            ? 'disabled'
            : target.join('+');
    if (!choices.containsKey(value)) {
      choices[value] =
          target!.map((key) => _label(key, target: true)).join(' + ');
    }
    return _row(
        label,
        Row(children: [
          Expanded(
              child: _choice(
                  value,
                  choices,
                  _busy
                      ? null
                      : (value) {
                          if (value == null) return;
                          _edit(() {
                            if (value == 'original') {
                              remove();
                            } else {
                              save(value == 'disabled'
                                  ? null
                                  : value.split('+'));
                            }
                          });
                        })),
          IconButton(
              tooltip: translate('Custom combination'),
              onPressed: _busy ? null : () => _customTarget(target, save),
              icon: const Icon(Icons.edit_outlined)),
        ]));
  }

  Widget _shortcut(String source, List<String> mods) {
    final rule = _config.shortcut(source, mods);
    return _target(
        [...mods.map(_label), _label(source)].join(' + '),
        rule != null,
        rule?.target,
        () => _config.shortcuts.remove(rule), (target) {
      if (rule != null) {
        rule.target = target;
      } else {
        _config.shortcuts
            .add(KeyboardMappingShortcut(source, mods.toList(), target));
      }
    });
  }

  Future<void> _addShortcut() async {
    String source = 'page_up';
    final modifiers = <String>{'ctrl'};
    final selection =
        await widget.ffi.dialogManager.show<KeyboardMappingShortcut>(
      (setDialogState, close, context) => CustomAlertDialog(
        title: Text(translate('Add key combination')),
        content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
                child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _choice(source, {
                  for (final key in keyboardMappingShortcutSourceKeys)
                    key: _label(key)
                }, (key) {
                  if (key != null) setDialogState(() => source = key);
                }),
                for (final modifier in keyboardMappingModifierFamilies)
                  CheckboxListTile(
                    title: Text(_label(modifier)),
                    value: modifiers.contains(modifier),
                    onChanged: (on) => setDialogState(() {
                      if (on == true) {
                        modifiers.add(modifier);
                      } else {
                        modifiers.remove(modifier);
                      }
                    }),
                  ),
              ],
            ))),
        actions: [
          TextButton(
              onPressed: () => close(), child: Text(translate('Cancel'))),
          TextButton(
              onPressed: modifiers.isEmpty
                  ? null
                  : () => close(KeyboardMappingShortcut(
                      source, modifiers.toList(), null)),
              child: Text(translate('OK'))),
        ],
        onCancel: close,
      ),
    );
    if (selection == null || !mounted) return;
    final existing = _config.shortcut(selection.source, selection.modifiers);
    final initial = existing?.target ??
        [
          for (final modifier in selection.modifiers)
            if (_config.modifierTarget('${modifier}_left') != null)
              _config.modifierTarget('${modifier}_left')!,
          selection.source,
        ];
    await _customTarget(initial, (target) {
      _config.shortcuts
          .removeWhere((rule) => rule.identity == selection.identity);
      _config.shortcuts.add(KeyboardMappingShortcut(
          selection.source, selection.modifiers, target));
    });
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 720,
      height: (MediaQuery.sizeOf(context).height - 260)
          .clamp(220.0, 640.0)
          .toDouble(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (_busy) const LinearProgressIndicator(),
        Expanded(
            child: ListView(children: [
          if (!_supported)
            Text(
                translate(
                    'Mapping requires Windows to macOS and Input source 1'),
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          Text(translate(
              'Mappings apply only to remote sessions. Windows reserved shortcuts may be intercepted by the system.')),
          const SizedBox(height: 12),
          _row(
              translate('Configuration scope'),
              _choice(
                  _scope,
                  {
                    'device': translate('Current remote device'),
                    'global': translate('Global default'),
                  },
                  _busy
                      ? null
                      : (scope) {
                          if (scope != null) {
                            setState(() {
                              _scope = scope;
                              _selectScope();
                            });
                          }
                        })),
          if (_scope == 'device' && _deviceRaw.isEmpty)
            Text(translate(
                'Inheriting global default. Saving creates a device override.')),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(translate('Enable custom mapping')),
              value: _config.enabled,
              onChanged: _busy
                  ? null
                  : (enabled) => _edit(() => _config.enabled = enabled)),
          _row(
              translate('Preset'),
              _choice(
                  _preset,
                  {
                    'habits': translate('Windows habits (Ctrl+C/V)'),
                    'mac': translate('Mac habits (Alt to Command)'),
                    'default': translate(
                        'Direct keys (Ctrl to Control, Win to Command, Alt to Option)'),
                    'custom': translate('User defined'),
                  },
                  _busy
                      ? null
                      : (preset) {
                          if (preset == null) return;
                          setState(() {
                            _preset = preset;
                            if (preset == 'default') {
                              _config = CustomKeyboardMappingConfig();
                            }
                            if (preset == 'mac') {
                              _config =
                                  CustomKeyboardMappingConfig.windowsToMacOS();
                            }
                            if (preset == 'habits') {
                              _config =
                                  CustomKeyboardMappingConfig.windowsHabits();
                            }
                            _message = '';
                          });
                        })),
          const Divider(),
          Text(translate('Modifiers'),
              style: Theme.of(context).textTheme.titleMedium),
          Text(translate('Windows physical key → macOS target')),
          for (final source in keyboardMappingSourceModifiers)
            _modifier(source),
          for (final warning in _config.warnings)
            Text(
                '${translate('Shared modifier target')}: ${_label(warning.split(': ').last, target: true)}',
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const Divider(),
          Text(translate('Editing and navigation'),
              style: Theme.of(context).textTheme.titleMedium),
          for (final source in keyboardMappingSourceKeys)
            _target(
                _label(source),
                _config.keys.containsKey(source),
                _config.keys[source],
                () => _config.keys.remove(source),
                (target) => _config.keys[source] = target),
          const Divider(),
          Text(translate('Key combinations'),
              style: Theme.of(context).textTheme.titleMedium),
          Text(translate(
              'Combination rules take precedence. No override uses the single-key rules.')),
          OutlinedButton(
              onPressed: _busy ? null : _addShortcut,
              child: Text(translate('Add key combination'))),
          for (final source in ['home', 'end', 'page_up', 'page_down'])
            for (final mods in [
              ['shift'],
              ['ctrl'],
              ['ctrl', 'shift']
            ])
              _shortcut(source, mods),
          for (final rule in _config.shortcuts.where((rule) =>
              !['home', 'end', 'page_up', 'page_down'].contains(rule.source) ||
              !['shift', 'ctrl', 'ctrl+shift']
                  .contains((rule.modifiers.toList()..sort()).join('+'))))
            _shortcut(rule.source, rule.modifiers),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 4, children: [
            OutlinedButton(
                onPressed: _busy
                    ? null
                    : () =>
                        _edit(() => _config = CustomKeyboardMappingConfig()),
                child: Text(translate('Restore original mapping'))),
            OutlinedButton(
                onPressed: _busy || _scope != 'device' ? null : _resetDevice,
                child: Text(translate('Reset current device'))),
            OutlinedButton(
                onPressed: _busy ? null : _import,
                child: Text(translate('Import configuration'))),
            OutlinedButton(
                onPressed: _busy ? null : _export,
                child: Text(translate('Export configuration'))),
          ]),
          const SizedBox(height: 8),
          Text(translate(
              'Home and End presets vary by macOS application. Imported files contain mapping fields only.')),
        ])),
        if (_message.isNotEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 10),
              child: SelectableText(_message)),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(
              onPressed: _busy ? null : widget.close,
              child: Text(translate('Close'))),
          const SizedBox(width: 8),
          ElevatedButton(
              onPressed: _busy ? null : _save,
              child: Text(translate('Save and apply'))),
        ]),
      ]),
    );
  }
}
