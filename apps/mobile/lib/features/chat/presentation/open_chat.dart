// Flutter 3.50 Material migration; raw_lib's widgets use Flutter Material.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/security/chat_lock_gate.dart';
import 'package:sayin/core/security/chat_lock_service.dart';
import 'package:sayin/features/chat/presentation/chat_preferences_store.dart';
import 'package:sayin/features/chat/presentation/chat_store.dart';
import 'package:sayin/features/contacts/domain/contact_repository.dart';

/// The single entry point for opening a conversation.
///
/// Every caller must go through this so a locked chat cannot be opened from
/// the contact list, deep links, or future shortcuts.
Future<void> openChat(BuildContext context, Contact contact) async {
  final scope = RawScopeProvider.of(context);
  final prefs = scope.read<ChatPreferencesStore>();
  final lock = scope.read<ChatLockService>();
  if (prefs.forPeer(contact.id).locked) {
    final unlocked = await ensureChatUnlocked(
      context,
      lock,
      peerUserId: contact.id,
    );
    if (!unlocked || !context.mounted) return;
  }
  try {
    await scope.read<ChatStore>().open(contact);
    if (context.mounted) await RawNav.of(context).push('/chat');
  } on Object catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }
}
