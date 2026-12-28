import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../common.dart';
import '../../models/peer_model.dart';
import '../../models/platform_model.dart';

bool canEditDirectPeer(String address) {
  if (!(isWindows || isMacOS)) return false;
  if (InternetAddress.tryParse(address) != null) return true;
  final endpoint = Uri.tryParse('tcp://$address');
  return endpoint != null &&
      endpoint.userInfo.isEmpty &&
      endpoint.hasPort &&
      endpoint.path.isEmpty &&
      !endpoint.hasQuery &&
      !endpoint.hasFragment &&
      (InternetAddress.tryParse(endpoint.host) != null ||
          endpoint.host.contains('.'));
}

Future<void> editDirectPeer(BuildContext context, Peer peer) async {
  final username =
      await bind.mainGetPeerOption(id: peer.id, key: 'direct-peer-username');
  if (!context.mounted) return;
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _EditDirectPeerDialog(
      peer: peer,
      username: username,
      close: (saved) => Navigator.of(context).pop(saved),
    ),
  );
  if (saved == true) {
    await bind.mainLoadRecentPeers();
    await bind.mainLoadFavPeers();
  }
}

class _EditDirectPeerDialog extends StatefulWidget {
  const _EditDirectPeerDialog({
    required this.peer,
    required this.username,
    required this.close,
  });

  final Peer peer;
  final String username;
  final ValueChanged<bool> close;

  @override
  State<_EditDirectPeerDialog> createState() => _EditDirectPeerDialogState();
}

class _EditDirectPeerDialogState extends State<_EditDirectPeerDialog> {
  late final _address = TextEditingController(text: widget.peer.id);
  late final _username = TextEditingController(text: widget.username);
  bool _saving = false;
  String _error = '';
  String? _replaceAddress;

  @override
  void dispose() {
    _address.dispose();
    _username.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final address = _address.text.trim();
    setState(() {
      _saving = true;
      _error = '';
    });
    String result;
    try {
      result = await bind.mainEditDirectPeer(
        request: jsonEncode({
          'old_address': widget.peer.id,
          'address': address,
          'username': _username.text.trim(),
          'replace': _replaceAddress == address,
        }),
      );
    } catch (_) {
      result = 'failed';
    }
    if (!mounted) return;
    if (result == 'ok') {
      widget.close(true);
      return;
    }
    setState(() {
      _saving = false;
      _replaceAddress = result == 'exists' ? address : null;
      _error = switch (result) {
        'exists' => 'This address already has a device. Replace its settings?',
        'address' => 'Enter a valid direct address',
        'username' => 'Invalid username',
        'active' => 'Close connections to both addresses before editing',
        'missing' => 'Saved device not found',
        _ => 'Failed to save connection details',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final replace = _replaceAddress != null;
    return CustomAlertDialog(
      title: Text(translate('Edit connection details')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _address,
            autofocus: true,
            enabled: !_saving,
            decoration: InputDecoration(
                labelText: translate('IP address or host:port')),
            onChanged: (_) => setState(() {
              _replaceAddress = null;
              _error = '';
            }),
          ),
          TextField(
            controller: _username,
            enabled: !_saving,
            decoration: InputDecoration(
              labelText: translate('Username'),
              hintText: widget.peer.username,
              helperText: translate('Leave blank to use the remote username'),
            ),
          ),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                translate(_error),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => widget.close(false),
          child: Text(translate('Cancel')),
        ),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          child: Text(translate(replace ? 'Overwrite' : 'Save')),
        ),
      ],
      onSubmit: replace ? null : _save,
      onCancel: () {
        if (!_saving) widget.close(false);
      },
    );
  }
}
