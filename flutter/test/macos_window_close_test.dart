import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/desktop/pages/server_page.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/main.dart' as app;
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:flutter_test/flutter_test.dart';

class _Binding extends Fake implements RustdeskImpl {
  @override
  bool isIncomingOnly({dynamic hint}) => false;
  @override
  bool isOutgoingOnly({dynamic hint}) => false;
  @override
  bool isDisableAb({dynamic hint}) => false;
  @override
  bool isDisableAccount({dynamic hint}) => false;
  @override
  bool isDisableGroupPanel({dynamic hint}) => false;
  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
  @override
  String getLocalFlutterOption({required String k, dynamic hint}) => '';
  @override
  String mainGetLocalOption({required String key, dynamic hint}) => '';
  @override
  Future<void> setLocalFlutterOption(
      {required String k, required String v, dynamic hint}) async {}
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <String>[];
  setUp(() {
    isTest = true;
    platformFFI.setBindingForTesting(_Binding());
    stateGlobal.showTabBar.value = false;
    app.kWindowId = 7;
    app.kWindowType = null;
    calls.clear();
    for (final name in ['window_manager', 'mixin.one/flutter_multi_window']) {
      binding.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (call) async {
        calls.add(call.method);
        if (call.method.startsWith('is')) return false;
        if (call.method == 'getPosition') return {'x': 0.0, 'y': 0.0};
        if (call.method == 'getSize') return {'width': 800.0, 'height': 600.0};
        if (call.method == 'getBounds') {
          return {'x': 0.0, 'y': 0.0, 'width': 800.0, 'height': 600.0};
        }
        return null;
      });
    }
  });

  Future<dynamic> showTab(WidgetTester tester, DesktopTabController tabs,
      {Future<bool> Function()? onClose}) async {
    tabs.state.value.tabs.add(TabInfo(
        key: 'connected-peer', label: 'Peer', page: const Text('Connected')));
    await tester.pumpWidget(MaterialApp(
        home: DesktopTab(controller: tabs, onWindowCloseButton: onClose)));
    await tester.pump(const Duration(milliseconds: 600));
    return tester.state(find.byType(DesktopTab));
  }

  testWidgets('Mac main red close hides and keeps the app active',
      (tester) async {
    await rustDeskWinManager.registerActiveWindow(kMainWindowId);
    final tabs = DesktopTabController(tabType: DesktopTabType.main);
    final dynamic state = await showTab(tester, tabs);
    state.onWindowClose();
    await tester.pumpAndSettle();
    expect(calls, contains('hide'));
    expect(rustDeskWinManager.getActiveWindows(), contains(kMainWindowId));
    expect(find.text('Connected'), findsOneWidget);
    expect(calls, isNot(contains('close')));
    await tester.pumpWidget(const SizedBox());
  }, skip: !Platform.isMacOS);

  testWidgets('Mac session close keeps its page; explicit tab close removes it',
      (tester) async {
    var disconnects = 0;
    final tabs = DesktopTabController(
        tabType: DesktopTabType.remoteScreen,
        onRemoved: (_, __) => disconnects++);
    final dynamic state = await showTab(tester, tabs, onClose: () async {
      tabs.clear();
      return true;
    });
    state.onWindowClose();
    await tester.pumpAndSettle();
    expect(calls, contains('hide'));
    expect(calls, isNot(contains('invokeMethod')));
    expect(find.text('Connected'), findsOneWidget);
    expect(disconnects, 0);
    tabs.closeBy('connected-peer');
    await tester.pumpAndSettle();
    expect(find.text('Connected'), findsNothing);
    expect(disconnects, 1);
    await tester.pumpWidget(const SizedBox());
  }, skip: !Platform.isMacOS);

  testWidgets(
      'Mac control popup close minimizes without closing its connections',
      (tester) async {
    desktopType = DesktopType.cm;
    await initGlobalFFI();
    final dynamic page = const DesktopServerPage().createState();
    final tabs = gFFI.serverModel.tabController;
    final dynamic tab = await showTab(tester, tabs);
    page.onWindowClose();
    tab.onWindowClose();
    await tester.pumpAndSettle();
    expect(calls, contains('minimize'));
    expect(calls, isNot(contains('hide')));
    expect(calls, isNot(contains('close')));
    expect(gFFI.closed, isFalse);
    expect(find.text('Connected'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  }, skip: !Platform.isMacOS);
}
