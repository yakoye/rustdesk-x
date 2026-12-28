import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/custom_keyboard_mapping.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/custom_keyboard_mapping.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _Binding extends Fake implements RustdeskImpl {
  String inputSource = 'Input source 1';
  String device = '';
  String global = '';
  final deviceWrites = <String>[];
  final globalWrites = <String>[];
  final translations = <String, String>{};

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      translations[name] ?? name;

  @override
  String mainGetInputSource({dynamic hint}) => inputSource;

  @override
  Future<String?> sessionGetFlutterOption(
      {required UuidValue sessionId, required String k, dynamic hint}) async {
    expect(k, customKeyboardMappingKey);
    return device;
  }

  @override
  Future<void> sessionSetFlutterOption(
      {required UuidValue sessionId,
      required String k,
      required String v,
      dynamic hint}) async {
    expect(k, customKeyboardMappingKey);
    deviceWrites.add(v);
    device = v;
  }

  @override
  String getLocalFlutterOption({required String k, dynamic hint}) {
    expect(k, customKeyboardMappingKey);
    return global;
  }

  @override
  Future<void> setLocalFlutterOption(
      {required String k, required String v, dynamic hint}) async {
    expect(k, customKeyboardMappingKey);
    globalWrites.add(v);
    global = v;
  }
}

class _Session extends Fake implements FFI {
  @override
  final id = 'mapping-widget-test';
  @override
  final sessionId = UuidValue('00000000-0000-4000-8000-000000000030');
  @override
  final dialogManager = OverlayDialogManager();
  @override
  late final ffiModel = FfiModel(WeakReference(this));
}

void main() {
  late _Binding binding;
  late _Session session;

  setUp(() {
    binding = _Binding();
    platformFFI.setBindingForTesting(binding);
    stateGlobal.getInputSource(force: true);
    session = _Session();
    session.ffiModel.pi.platform = kPeerPlatformMacOS;
  });

  tearDown(() {
    session.dialogManager.dismissAll();
    session.ffiModel.dispose();
  });

  Future<void> open(WidgetTester tester, {bool dark = false}) async {
    tester.view.physicalSize = const Size(1280, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      navigatorKey: globalKey,
      theme: dark ? ThemeData.dark() : ThemeData.light(),
      home: const Scaffold(),
    ));
    unawaited(showCustomKeyboardMapping(session));
    await tester.pumpAndSettle();
    expect(find.text('Custom keyboard mapping'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }

  Future<void> choose(
      WidgetTester tester, String currentValue, String label) async {
    final dropdown = find.byWidgetPredicate((widget) =>
        widget is DropdownMenu<String> &&
        widget.initialSelection == currentValue);
    expect(dropdown, findsOneWidget);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(label).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).hitTestable().last);
    await tester.pumpAndSettle();
    expect(dropdown, findsNothing);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Custom keyboard mapping'), findsNothing);
    expect(tester.takeException(), isNull);
  }

  testWidgets(
      'all presets show concrete Mac modifier targets and four unambiguous names',
      (tester) async {
    final configs = [
      CustomKeyboardMappingConfig(),
      CustomKeyboardMappingConfig.windowsToMacOS(),
      CustomKeyboardMappingConfig.windowsHabits(),
      CustomKeyboardMappingConfig.jumpDesktop()
        ..modifiers.addAll({
          'win_left': 'option_left',
          'win_right': 'option_right',
          'alt_left': 'ctrl_left',
          'alt_right': 'ctrl_right'
        })
    ];
    final targets = [
      [
        'Original key → Left Control ⌃',
        'Original key → Right Control ⌃',
        'Original key → Left Command ⌘',
        'Original key → Right Command ⌘',
        'Original key → Left Option ⌥',
        'Original key → Right Option ⌥',
        'Original key → Left Shift',
        'Original key → Right Shift'
      ],
      [
        'Left Control ⌃',
        'Right Control ⌃',
        'Left Option ⌥',
        'Right Option ⌥',
        'Left Command ⌘',
        'Right Command ⌘',
        'Left Shift',
        'Right Shift'
      ],
      [
        'Left Command ⌘',
        'Right Command ⌘',
        'Left Option ⌥',
        'Right Option ⌥',
        'Left Control ⌃',
        'Right Control ⌃',
        'Left Shift',
        'Right Shift'
      ],
      [
        'Left Command ⌘',
        'Original key → Right Control ⌃',
        'Left Option ⌥',
        'Right Option ⌥',
        'Left Control ⌃',
        'Right Control ⌃',
        'Original key → Left Shift',
        'Original key → Right Shift'
      ],
    ];
    final sourceLabels = [
      'Left Ctrl',
      'Right Ctrl',
      'Left Win',
      'Right Win',
      'Left Alt',
      'Right Alt',
      'Left Shift',
      'Right Shift'
    ];
    for (var i = 0; i < configs.length; i++) {
      binding.device = configs[i].encode();
      await open(tester);
      tester
          .state<ScrollableState>(find
              .descendant(
                  of: find.byType(ListView), matching: find.byType(Scrollable))
              .first)
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
      final preset = tester.widget<DropdownMenu<String>>(find.byWidgetPredicate(
          (w) =>
              w is DropdownMenu<String> &&
              w.dropdownMenuEntries.any((e) => e.value == 'custom')));
      expect(preset.dropdownMenuEntries.map((e) => e.value).toSet(),
          {'default', 'mac', 'habits', 'custom'});
      expect(preset.dropdownMenuEntries.map((e) => e.label).toSet().length, 4);
      expect(
          preset.dropdownMenuEntries.any((e) =>
              e.label.contains('Jump') ||
              e.label.contains('Original RustDesk')),
          isFalse);
      for (var n = 0; n < sourceLabels.length; n++) {
        debugPrint('AUDIT UI ${configs[i].preset}: ${sourceLabels[n]}');
        final source = find.descendant(
            of: find.byWidgetPredicate((w) => w is SizedBox && w.width == 206),
            matching: find.text(sourceLabels[n]));
        await tester.scrollUntilVisible(source, 200,
            scrollable: find
                .descendant(
                    of: find.byType(ListView),
                    matching: find.byType(Scrollable))
                .first);
        await tester.pumpAndSettle();
        final row = find.ancestor(of: source, matching: find.byType(Row)).first;
        final menu = find.descendant(
            of: row, matching: find.byType(DropdownMenu<String>));
        expect(
            tester
                .widget<TextField>(
                    find.descendant(of: menu, matching: find.byType(TextField)))
                .controller!
                .text,
            targets[i][n]);
        expect(
            tester
                .widget<DropdownMenu<String>>(menu)
                .dropdownMenuEntries
                .any((e) => e.label.contains('Ctrl')),
            isFalse);
      }
      await close(tester);
    }
  });

  testWidgets(
      'Page Up combination can be added with explicit Mac Control and saved',
      (tester) async {
    binding.device = CustomKeyboardMappingConfig.windowsHabits().encode();
    await open(tester);
    await tester.scrollUntilVisible(find.text('Add key combination'), 250,
        scrollable: find
            .descendant(
                of: find.byType(ListView), matching: find.byType(Scrollable))
            .first);
    await tester.tap(find.text('Add key combination'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Shift'));
    await tester.tap(find.text('OK').last);
    await tester.pumpAndSettle();
    expect(find.text('Target key combination'), findsOneWidget);
    expect(find.widgetWithText(CheckboxListTile, 'Left Control ⌃'),
        findsOneWidget);
    await choose(tester, 'page_up', '↑');
    await tester.tap(find.text('OK').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save and apply'));
    await tester.pumpAndSettle();
    final config = CustomKeyboardMappingConfig.parse(binding.device);
    expect(config.shortcut('page_up', ['ctrl', 'shift'])!.target,
        ['command_left', 'shift_left', 'up']);
    await close(tester);
  }, skip: !Platform.isWindows);

  testWidgets('desktop dialog renders preset and saves device override',
      (tester) async {
    await open(tester, dark: true);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse);
    expect(
        find.text(
            'Inheriting global default. Saving creates a device override.'),
        findsOneWidget);
    await choose(tester, 'default', 'Mac habits (Alt to Command)');
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isTrue);
    await tester.tap(find.text('Save and apply'));
    await tester.pumpAndSettle();
    expect(find.text('Saved and applied'), findsOneWidget);
    expect(binding.deviceWrites, hasLength(1));
    expect(binding.globalWrites, isEmpty);
    final saved = CustomKeyboardMappingConfig.parse(binding.device);
    expect(saved.modifiers['alt_left'], 'command_left');
    expect(saved.modifiers['win_right'], 'option_right');
    expect(saved.shortcut('home', ['ctrl'])!.target, ['command_left', 'up']);
    await close(tester);
  }, skip: !Platform.isWindows);

  testWidgets('all built-in presets survive save and reopen in both scopes',
      (tester) async {
    for (final scope in ['device', 'global']) {
      Future<void> reopen() async {
        await open(tester);
        if (scope == 'global') await choose(tester, 'device', 'Global default');
      }

      await reopen();
      var current = tester
          .widget<DropdownMenu<String>>(find.byWidgetPredicate((w) =>
              w is DropdownMenu<String> &&
              w.dropdownMenuEntries.any((entry) => entry.value == 'custom')))
          .initialSelection!;
      for (final entry in {
        'mac': 'Mac habits (Alt to Command)',
        'default':
            'Direct keys (Ctrl to Control, Win to Command, Alt to Option)',
        'habits': 'Windows habits (Ctrl+C/V)',
      }.entries) {
        await choose(tester, current, entry.value);
        await tester.tap(find.text('Save and apply'));
        await tester.pumpAndSettle();
        expect(find.text('Saved and applied'), findsOneWidget);
        await close(tester);
        await reopen();
        final preset = find.byWidgetPredicate((w) =>
            w is DropdownMenu<String> && w.initialSelection == entry.key);
        expect(preset, findsOneWidget);
        expect(
            tester
                .widget<TextField>(find.descendant(
                    of: preset, matching: find.byType(TextField)))
                .controller!
                .text,
            entry.value);
        expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
            entry.key != 'default');
        current = entry.key;
      }
      await close(tester);
    }
  }, skip: !Platform.isWindows);

  testWidgets(
      'global save and explicit disabled device override remain separate',
      (tester) async {
    binding.global = CustomKeyboardMappingConfig.windowsToMacOS().encode();
    binding.device = CustomKeyboardMappingConfig().encode();
    await open(tester);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse);
    await choose(tester, 'device', 'Global default');
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isTrue);
    await tester.tap(find.byType(SwitchListTile));
    await tester.tap(find.text('Save and apply'));
    await tester.pumpAndSettle();
    expect(binding.globalWrites, hasLength(1));
    expect(CustomKeyboardMappingConfig.parse(binding.global).enabled, isFalse);
    expect(binding.deviceWrites, isEmpty);
    await choose(tester, 'global', 'Current remote device');
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse);
    await close(tester);
  }, skip: !Platform.isWindows);

  testWidgets('unsupported input source prevents saving enabled mapping',
      (tester) async {
    binding.inputSource = 'Input source 2';
    stateGlobal.getInputSource(force: true);
    await open(tester);
    expect(find.text('Mapping requires Windows to macOS and Input source 1'),
        findsOneWidget);
    await choose(tester, 'default', 'Mac habits (Alt to Command)');
    await tester.tap(find.text('Save and apply'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Invalid configuration:'), findsOneWidget);
    expect(binding.deviceWrites, isEmpty);
    expect(binding.globalWrites, isEmpty);
    await close(tester);
  });

  testWidgets('corrupt device configuration visibly falls back and can recover',
      (tester) async {
    binding.device = '{';
    binding.global = CustomKeyboardMappingConfig.windowsToMacOS().encode();
    await open(tester);
    expect(
        find.textContaining(
            'Invalid configuration; original keyboard behavior is active'),
        findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse);
    await tester.tap(find.text('Save and apply'));
    await tester.pumpAndSettle();
    expect(find.text('Saved and applied'), findsOneWidget);
    expect(CustomKeyboardMappingConfig.parse(binding.device).enabled, isFalse);
    expect(binding.deviceWrites, hasLength(1));
    expect(binding.globalWrites, isEmpty);
    await close(tester);
  });

  testWidgets(
      'custom target editor overlays the mapping dialog and saves edits',
      (tester) async {
    binding.device = CustomKeyboardMappingConfig.windowsToMacOS().encode();
    await open(tester);
    final list = find.byType(ListView);
    final homeLabel = find.descendant(
        of: find.byWidgetPredicate(
            (widget) => widget is SizedBox && widget.width == 206),
        matching: find.text('Home'));
    await tester.scrollUntilVisible(homeLabel, 250,
        scrollable:
            find.descendant(of: list, matching: find.byType(Scrollable)).first);
    final homeRow =
        find.ancestor(of: homeLabel, matching: find.byType(Row)).first;
    await tester.tap(find.descendant(
        of: homeRow, matching: find.byTooltip('Custom combination')));
    await tester.pumpAndSettle();
    expect(find.text('Target key combination'), findsOneWidget);
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Left Shift'));
    await choose(tester, 'left', '→');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Target key combination'), findsNothing);
    await tester.tap(find.text('Save and apply'));
    await tester.pumpAndSettle();
    final saved = CustomKeyboardMappingConfig.parse(binding.device);
    expect(saved.keys['home'], ['command_left', 'shift_left', 'right']);
    expect(binding.deviceWrites, hasLength(1));
    expect(find.text('Saved and applied'), findsOneWidget);
    await close(tester);
  }, skip: !Platform.isWindows);

  testWidgets('keycaps stay unambiguous under translated navigation words',
      (tester) async {
    binding.translations.addAll({
      'Home': '主页',
      'Left': '左',
      'Right': '右',
      'Backspace': '退格',
      'Ctrl': '控制',
      'Shift': '换挡'
    });
    binding.device = CustomKeyboardMappingConfig.windowsToMacOS().encode();
    await open(tester);
    final homeLabel = find.descendant(
        of: find.byWidgetPredicate((w) => w is SizedBox && w.width == 206),
        matching: find.text('Home'));
    await tester.scrollUntilVisible(homeLabel, 250,
        scrollable: find
            .descendant(
                of: find.byType(ListView), matching: find.byType(Scrollable))
            .first);
    final menu = tester.widget<DropdownMenu<String>>(find.byWidgetPredicate(
        (w) =>
            w is DropdownMenu<String> &&
            w.initialSelection == 'command_left+left'));
    final labels = {
      for (final entry in menu.dropdownMenuEntries) entry.value: entry.label
    };
    for (final key in ['Home', 'End', 'Insert', 'Delete', 'Backspace']) {
      expect(labels[key.toLowerCase()],
          ['Home', 'End'].contains(key) ? '$key (Mac native key)' : key);
    }
    for (final key in ['Tab', 'F4', 'F', 'Q', 'W', 'Y', 'Z']) {
      expect(labels[key.toLowerCase()],
          ['Home', 'End'].contains(key) ? '$key (Mac native key)' : key);
    }
    expect(labels['left'], '←');
    expect(labels['right'], '→');
    expect(labels['up'], '↑');
    expect(labels['down'], '↓');
    expect(labels['command_left+right'], 'Command + → (Line end)');
    expect(find.text('主页'), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester);
  });
}
