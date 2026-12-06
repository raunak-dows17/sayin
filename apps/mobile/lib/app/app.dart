// Flutter 3.50 Material migration; raw_lib still uses Flutter's ThemeData.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/app/di.dart';
import 'package:sayin/app/router.dart';
import 'package:sayin/app/theme.dart';
import 'package:sayin/core/security/secure_store.dart';
import 'package:sayin/features/auth/presentation/auth_store.dart';

/// The app shell. `main` and tests provide the scope.
class SayinApp extends StatelessWidget {
  const SayinApp({required this.scope, super.key});

  final RawScope scope;

  @override
  Widget build(BuildContext context) {
    return RawApp(
      scope: scope,
      router: buildAppRouter(scope),
      title: 'Sayin',
      theme: SayinTheme.light,
      darkTheme: SayinTheme.dark,
      debugShowCheckedModeBanner: false,
    );
  }
}

/// Boots storage, auth restore, and the app shell.
Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  final keyStore = SecureKeyStore();
  final deviceId = await keyStore.ensureDeviceId();
  final platform = switch (defaultTargetPlatform) {
    TargetPlatform.iOS => 'ios',
    TargetPlatform.android => 'android',
    TargetPlatform.macOS => 'macos',
    TargetPlatform.windows => 'windows',
    TargetPlatform.linux => 'linux',
    TargetPlatform.fuchsia => 'android',
  };
  final scope = createAppScope(
    deviceId: deviceId,
    platform: platform,
    keyStore: keyStore,
  );
  await scope.read<AuthStore>().initialize();
  runApp(SayinApp(scope: scope));
}
