// Flutter 3.50 Material migration; raw_lib's widgets use Flutter Material.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/features/media/domain/media.dart';

class ContactAvatar extends StatefulWidget {
  const ContactAvatar({
    super.key,
    required this.label,
    this.mediaId,
    this.radius = 20,
  });

  final String label;
  final String? mediaId;
  final double radius;

  @override
  State<ContactAvatar> createState() => _ContactAvatarState();
}

class _ContactAvatarState extends State<ContactAvatar> {
  Uint8List? _bytes;
  String? _loadedId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loadIfNeeded();
  }

  @override
  void didUpdateWidget(covariant ContactAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaId != widget.mediaId) {
      // A profile photo change must replace the cached image instead of
      // waiting for the app to restart.
      _bytes = null;
      _loadedId = null;
      _loadIfNeeded();
    }
  }

  void _loadIfNeeded() {
    final id = widget.mediaId;
    if (id == null || id.isEmpty || id == _loadedId) return;
    final scope = RawScopeProvider.of(context);
    if (!scope.contains<MediaGateway>()) return;
    _loadedId = id;
    unawaited(_load(scope.read<MediaGateway>(), id));
  }

  Future<void> _load(MediaGateway media, String id) async {
    try {
      final bytes = await media.download(id);
      if (mounted && _loadedId == id) setState(() => _bytes = bytes);
    } on Object {
      // Fall back to initials when the photo cannot be loaded.
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bytes = _bytes;
    return CircleAvatar(
      radius: widget.radius,
      backgroundColor: theme.colorScheme.secondaryContainer,
      foregroundColor: theme.colorScheme.onSecondaryContainer,
      backgroundImage: bytes == null ? null : MemoryImage(bytes),
      child: bytes != null
          ? null
          : Text(
              widget.label.isEmpty
                  ? '?'
                  : widget.label.characters.first.toUpperCase(),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
    );
  }
}
