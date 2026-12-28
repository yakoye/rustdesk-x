import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/widgets/toolbar.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/remote_toolbar.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/macos_headless_display.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _Binding extends Fake implements RustdeskImpl {
  final requests = <bool>[];
  @override
  int versionToNumber({required String v, dynamic hint}) =>
      v.split('.').fold(0, (value, part) => value * 100 + int.parse(part));
  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
  @override
  Future<void> sessionToggleVirtualDisplay(
      {required UuidValue sessionId,
      required int index,
      required bool on,
      dynamic hint}) async {
    expect(index, 0);
    requests.add(on);
  }
}

class _Input extends Fake implements InputModel {
  @override
  void refreshMousePos() {}
}

class _Session extends Fake implements FFI {
  @override
  final id = 'headless-widget-test';
  @override
  final sessionId = UuidValue('00000000-0000-4000-8000-000000000031');
  @override
  final inputModel = _Input();
  @override
  late final ffiModel = FfiModel(WeakReference(this));
}

void main() {
  late _Binding binding;
  late _Session session;
  setUp(() {
    binding = _Binding();
    platformFFI.setBindingForTesting(binding);
    session = _Session();
    session.ffiModel.pi.platform = kPeerPlatformMacOS;
    session.ffiModel.pi.version = '1.5.1';
  });
  tearDown(() => session.ffiModel.dispose());

  Future<void> showMenu(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MenuBar(children: [
      SubmenuButton(
          menuChildren:
              getVirtualDisplayMenuChildren(session, session.id, null),
          child: const Text('Display')),
    ]))));
    await tester.tap(find.text('Display'));
    await tester.pumpAndSettle();
  }

  test('old Mac peers do not offer a virtual display they cannot create', () {
    expect(showVirtualDisplayMenu(session), isFalse);
    expect(getVirtualDisplayMenuChildren(session, session.id, null), isEmpty);
  });

  testWidgets('headless menu sends enable and acknowledged state sends disable',
      (tester) async {
    session.ffiModel.pi.platformAdditions[macOSHeadlessDisplayKey] = {
      'available': true,
      'headless': true,
    };
    await showMenu(tester);
    expect(tester.widget<CkbMenuButton>(find.byType(CkbMenuButton)).value,
        isFalse);
    await tester.tap(find.text('Virtual display'));
    await tester.pumpAndSettle();
    expect(binding.requests, [true]);

    session.ffiModel.pi.platformAdditions[macOSHeadlessDisplayKey] = {
      'available': true,
      'headless': false,
      'active': true,
      'enabled': true,
    };
    await tester.pumpWidget(const SizedBox());
    await showMenu(tester);
    expect(
        tester.widget<CkbMenuButton>(find.byType(CkbMenuButton)).value, isTrue);
    await tester.tap(find.text('Virtual display'));
    await tester.pumpAndSettle();
    expect(binding.requests, [true, false]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('other screens and view-only sessions disable creation',
      (tester) async {
    session.ffiModel.pi.platformAdditions[macOSHeadlessDisplayKey] = {
      'available': true,
      'headless': false,
    };
    await showMenu(tester);
    expect(tester.widget<CkbMenuButton>(find.byType(CkbMenuButton)).onChanged,
        isNull);
    session.ffiModel.pi.platformAdditions[macOSHeadlessDisplayKey] = {
      'available': true,
      'headless': true,
    };
    session.ffiModel.setViewOnly(session.id, true);
    await tester.pumpWidget(const SizedBox());
    await showMenu(tester);
    expect(tester.widget<CkbMenuButton>(find.byType(CkbMenuButton)).onChanged,
        isNull);
    expect(binding.requests, isEmpty);
  });
}
