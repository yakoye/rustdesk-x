import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/widgets/edit_direct_peer.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Binding extends Fake implements RustdeskImpl {
  final requests = <Map<String, dynamic>>[];
  final reloads = <String>[];

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;

  @override
  Future<String> mainGetPeerOption({
    required String id,
    required String key,
    dynamic hint,
  }) async =>
      '';

  @override
  Future<String> mainEditDirectPeer(
      {required String request, dynamic hint}) async {
    final edit = jsonDecode(request) as Map<String, dynamic>;
    requests.add(edit);
    return edit['replace'] == true ? 'ok' : 'exists';
  }

  @override
  Future<void> mainLoadRecentPeers({dynamic hint}) async =>
      reloads.add('recent');

  @override
  Future<void> mainLoadFavPeers({dynamic hint}) async =>
      reloads.add('favorites');
}

void main() {
  testWidgets(
      'address and username edits confirm a conflict and reload both lists',
      (tester) async {
    final binding = _Binding();
    platformFFI.setBindingForTesting(binding);
    final peer = Peer.fromJson({
      'id': '192.0.2.20',
      'alias': 'Example LAN',
      'username': 'root',
      'hostname': 'example-host',
      'platform': 'Mac OS',
    });
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
      builder: (context) => TextButton(
        onPressed: () => editDirectPeer(context, peer),
        child: const Text('Open editor'),
      ),
    ))));
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    expect(find.text('192.0.2.20'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '192.0.2.21');
    await tester.enterText(find.byType(TextField).last, 'sample-user');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(binding.requests.single['replace'], isFalse);
    expect(binding.reloads, isEmpty);
    expect(
        find.text('This address already has a device. Replace its settings?'),
        findsOneWidget);
    await tester.tap(find.text('Overwrite'));
    await tester.pumpAndSettle();
    expect(binding.requests.last, {
      'old_address': '192.0.2.20',
      'address': '192.0.2.21',
      'username': 'sample-user',
      'replace': true,
    });
    expect(binding.reloads, ['recent', 'favorites']);
    expect(find.text('Edit connection details'), findsNothing);
  });
}
