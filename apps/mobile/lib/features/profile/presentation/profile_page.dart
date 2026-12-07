// Flutter 3.50 Material migration; raw_lib's widgets use Flutter Material.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/ui/glass.dart';
import 'package:sayin/features/auth/domain/auth_repository.dart';
import 'package:sayin/features/auth/presentation/auth_store.dart';
import 'package:sayin/features/media/domain/media.dart';
import 'package:sayin/features/profile/domain/profile_repository.dart';
import 'package:sayin/features/profile/presentation/privacy_settings_store.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _name = TextEditingController();
  final _picker = ImagePicker();
  UserProfile? _profile;
  Uint8List? _picked;
  String? _pickedMime;
  Uint8List? _remoteAvatar;
  String? _avatarMediaId;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_profile != null || !_loading) return;
    unawaited(_load());
  }

  Future<void> _load() async {
    final scope = RawScopeProvider.of(context);
    final repository = scope.read<ProfileRepository>();
    final media = scope.read<MediaGateway>();
    try {
      final profile = await repository.fetch();
      if (!mounted) return;
      _name.text = profile.displayName ?? '';
      _avatarMediaId = profile.avatarMediaId;
      setState(() => _profile = profile);
      final avatarId = profile.avatarMediaId;
      if (avatarId != null && avatarId.isNotEmpty) {
        final bytes = await media.download(avatarId);
        if (mounted) setState(() => _remoteAvatar = bytes);
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickAvatar() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 512,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) {
        throw const RawLibException(
          code: 'VALIDATION_FAILED',
          message: 'Choose a profile photo smaller than 5 MB',
        );
      }
      setState(() {
        _picked = bytes;
        _pickedMime =
            file.mimeType ?? lookupMimeType(file.path) ?? 'image/jpeg';
      });
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _save() async {
    final scope = RawScopeProvider.of(context);
    final repository = scope.read<ProfileRepository>();
    final media = scope.read<MediaGateway>();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      var avatarId = _avatarMediaId;
      final picked = _picked;
      if (picked != null) {
        avatarId = await media.uploadAvatar(
          bytes: picked,
          mimeType: _pickedMime ?? 'image/jpeg',
        );
      }
      final updated = await repository.update(
        displayName: _name.text.trim().isEmpty ? null : _name.text.trim(),
        avatarMediaId: avatarId,
      );
      final auth = scope.read<AuthStore>();
      final current = auth.account.value;
      if (current != null) {
        auth.account.value = Account(
          id: current.id,
          email: current.email,
          username: current.username,
          displayName: updated.displayName,
          avatarMediaId: updated.avatarMediaId,
        );
      }
      if (!mounted) return;
      setState(() {
        _profile = updated;
        _avatarMediaId = updated.avatarMediaId;
        _picked = null;
        _remoteAvatar = picked;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Profile updated.')));
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = RawScopeProvider.of(context).read<AuthStore>();
    final theme = Theme.of(context);
    final account = auth.account.value;
    final avatar = _picked ?? _remoteAvatar;

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const Text('Profile & settings')),
      body: GlassBackdrop(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 120),
                children: <Widget>[
                  Center(
                    child: Stack(
                      alignment: Alignment.bottomRight,
                      children: <Widget>[
                        CircleAvatar(
                          radius: 52,
                          backgroundColor: theme.colorScheme.secondaryContainer,
                          backgroundImage: avatar == null
                              ? null
                              : MemoryImage(avatar),
                          child: avatar == null
                              ? Icon(
                                  Icons.person_outline_rounded,
                                  size: 44,
                                  color: theme.colorScheme.onSecondaryContainer,
                                )
                              : null,
                        ),
                        IconButton.filled(
                          tooltip: 'Change profile photo',
                          onPressed: _saving
                              ? null
                              : () => unawaited(_pickAvatar()),
                          icon: const Icon(
                            Icons.photo_camera_outlined,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _name,
                    maxLength: 80,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      labelText: 'Display name',
                      helperText: 'Shown to your accepted contacts.',
                    ),
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.alternate_email_rounded),
                    title: Text(account?.username ?? ''),
                    subtitle: const Text('Username'),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.mail_outline_rounded),
                    title: Text(account?.email ?? ''),
                    subtitle: const Text('Email'),
                  ),
                  const SizedBox(height: 8),
                  Text('Privacy', style: theme.textTheme.titleMedium),
                  RawBuilder(
                    builder: (context) {
                      final privacy = RawScopeProvider.of(context)
                          .read<PrivacySettingsStore>();
                      final value = privacy.settings.value;
                      return Column(
                        children: <Widget>[
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            value: value.readReceipts,
                            onChanged: (next) =>
                                unawaited(privacy.setReadReceipts(next)),
                            secondary: const Icon(Icons.done_all_rounded),
                            title: const Text('Read receipts'),
                            subtitle: const Text(
                              'Let contacts know when you have read '
                              'their messages.',
                            ),
                          ),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            value: value.shareLastSeen,
                            onChanged: (next) =>
                                unawaited(privacy.setShareLastSeen(next)),
                            secondary: const Icon(Icons.visibility_outlined),
                            title: const Text('Last seen & online'),
                            subtitle: const Text(
                              'Share when you are online. Turning this off '
                              'also hides your last seen time.',
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Your profile photo is visible to your accepted contacts. '
                    'Chat photos and videos remain end-to-end encrypted.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: 16),
                    Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _saving ? null : () => unawaited(_save()),
                    child: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save profile'),
                  ),
                ],
              ),
      ),
    );
  }
}
