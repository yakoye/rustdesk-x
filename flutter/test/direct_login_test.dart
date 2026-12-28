import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _Login extends Fake implements RustdeskImpl {
  final attempts = <(UuidValue, String, bool)>[];

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;

  @override
  Future<bool?> sessionGetRemember(
          {required UuidValue sessionId, dynamic hint}) async =>
      true;

  @override
  Future<void> sessionLogin(
      {required UuidValue sessionId,
      required String osUsername,
      required String osPassword,
      required String password,
      required bool remember,
      dynamic hint}) async {
    expect(osUsername, isEmpty);
    expect(osPassword, isEmpty);
    attempts.add((sessionId, password, remember));
  }
}

void main() {
  testWidgets(
      'direct retry identifies the target and sends exactly one literal password',
      (tester) async {
    final binding = _Login();
    platformFFI.setBindingForTesting(binding);
    final manager = OverlayDialogManager();
    final session = UuidValue('00000000-0000-4000-8000-000000000031');
    await tester.pumpWidget(
        MaterialApp(navigatorKey: globalKey, home: const Scaffold()));
    enterPasswordDialog(session, manager,
        address: '192.0.2.15', rejected: true);
    await tester.pumpAndSettle();
    expect(find.text('192.0.2.15'), findsOneWidget);
    expect(find.text('Wrong Password'), findsOneWidget);
    expect(
        tester.widget<TextField>(find.byType(TextField)).obscureText, isTrue);
    await tester.tap(find.text('OK'));
    expect(binding.attempts, isEmpty);
    const sample = r'  x\\y\z  ';
    await tester.enterText(find.byType(TextField), sample);
    await tester.tap(find.text('OK'));
    await tester.tap(find.text('OK'));
    await tester.pump();
    expect(binding.attempts, [(session, sample, true)]);
    manager.dismissAll();
    await tester.pumpAndSettle();
  });
}
