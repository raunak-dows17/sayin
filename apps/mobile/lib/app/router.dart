// Flutter 3.50 moves Material to package:material_ui, but raw_lib's RawApp
// still accepts Flutter's ThemeData. Keep the compatible import for now.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'package:flutter/material.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/features/health/presentation/home_page.dart';

RawRouter buildAppRouter() {
  return RawRouter(
    routes: <RawRoute>[
      RawRoute(path: '/', builder: (context, match) => const HomePage()),
    ],
    notFoundBuilder: (context) => Scaffold(
      appBar: AppBar(title: const Text('Not found')),
      body: const Center(child: Text('This route does not exist.')),
    ),
  );
}
