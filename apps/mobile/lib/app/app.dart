// Flutter 3.50 moves Material to package:material_ui, but raw_lib's RawApp
// still accepts Flutter's ThemeData. Keep the compatible import for now.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'package:flutter/material.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/app/router.dart';
import 'package:sayin/app/theme.dart';

/// The app shell. `main` and tests provide the scope.
class SayinApp extends StatelessWidget {
  const SayinApp({required this.scope, super.key});

  final RawScope scope;

  @override
  Widget build(BuildContext context) {
    return RawApp(
      scope: scope,
      router: buildAppRouter(),
      title: 'Sayin',
      theme: SayinTheme.light,
      darkTheme: SayinTheme.dark,
      debugShowCheckedModeBanner: false,
    );
  }
}
