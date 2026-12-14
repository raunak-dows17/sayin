// Flutter 3.50 Material migration; raw_lib's widgets use Flutter Material.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:sayin/core/security/chat_lock_service.dart';

/// Returns true when the chat may be opened.
///
/// A successful unlock is remembered for the app session per peer so the same
/// chat does not prompt twice when navigating back into it.
Future<bool> ensureChatUnlocked(
  BuildContext context,
  ChatLockService lock, {
  String? peerUserId,
}) async {
  if (peerUserId != null && lock.isUnlocked(peerUserId)) return true;
  if (!await lock.hasPin) return true;
  if (!context.mounted) return false;
  final ok = await verifyChatPin(context, lock, title: 'Unlock chat');
  if (ok && peerUserId != null) lock.markUnlocked(peerUserId);
  return ok;
}

Future<bool> verifyChatPin(
  BuildContext context,
  ChatLockService lock, {
  required String title,
}) async {
  for (var attempt = 0; attempt < 3; attempt++) {
    final pin = await askForChatPin(context, title: title, confirm: false);
    if (pin == null) return false;
    if (await lock.verify(pin)) return true;
    if (!context.mounted) return false;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Wrong PIN')));
  }
  return false;
}

Future<String?> askForChatPin(
  BuildContext context, {
  required String title,
  required bool confirm,
}) {
  final first = TextEditingController();
  final second = TextEditingController();
  String? error;
  return showDialog<String>(
    context: context,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: Text(title),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextField(
                  controller: first,
                  autofocus: true,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  decoration: InputDecoration(
                    labelText: '4–6 digit PIN',
                    errorText: error,
                  ),
                ),
                if (confirm)
                  TextField(
                    controller: second,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    decoration: const InputDecoration(labelText: 'Confirm PIN'),
                  ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final value = first.text.trim();
                  if (value.length < 4) {
                    setState(() => error = 'Use at least 4 digits');
                    return;
                  }
                  if (confirm && value != second.text.trim()) {
                    setState(() => error = 'PINs do not match');
                    return;
                  }
                  Navigator.of(context).pop(value);
                },
                child: Text(confirm ? 'Set PIN' : 'Unlock'),
              ),
            ],
          );
        },
      );
    },
  ).whenComplete(() {
    first.dispose();
    second.dispose();
  });
}
