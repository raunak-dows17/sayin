// Flutter 3.50 Material migration; raw_lib's widgets use Flutter Material.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'package:flutter/material.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/features/auth/presentation/auth_store.dart';
import 'package:sayin/features/auth/presentation/login_page.dart';
import 'package:sayin/features/auth/presentation/register_page.dart';
import 'package:sayin/features/chat/presentation/chat_page.dart';
import 'package:sayin/features/chat/presentation/chats_page.dart';
import 'package:sayin/features/chat/presentation/safety_page.dart';
import 'package:sayin/features/contacts/presentation/add_contact_page.dart';
import 'package:sayin/features/contacts/presentation/contacts_page.dart';
import 'package:sayin/features/health/presentation/home_page.dart';
import 'package:sayin/features/profile/presentation/profile_page.dart';
import 'package:sayin/features/security/presentation/security_page.dart';

RawRouter buildAppRouter(RawScope scope) {
  final auth = scope.contains<AuthStore>() ? scope.read<AuthStore>() : null;
  RawRouteGuard? guard;
  if (auth != null) {
    guard = (match) {
      final signedIn = auth.isAuthenticated;
      final public = match.path == '/login' || match.path == '/register';
      if (!signedIn && !public) return '/login';
      if (signedIn && public) return '/';
      return null;
    };
  }

  return RawRouter(
    guard: guard,
    routes: <RawRoute>[
      RawRoute(path: '/', builder: (context, match) => const HomePage()),
      RawRoute(path: '/login', builder: (context, match) => const LoginPage()),
      RawRoute(
        path: '/register',
        builder: (context, match) => const RegisterPage(),
      ),
      RawRoute(
        path: '/contacts',
        builder: (context, match) => const ContactsPage(),
      ),
      RawRoute(
        path: '/contacts/add',
        builder: (context, match) => const AddContactPage(),
      ),
      RawRoute(path: '/chats', builder: (context, match) => const ChatsPage()),
      RawRoute(path: '/chat', builder: (context, match) => const ChatPage()),
      RawRoute(
        path: '/safety',
        builder: (context, match) => const SafetyPage(),
      ),
      RawRoute(
        path: '/security',
        builder: (context, match) => const SecurityPage(),
      ),
      RawRoute(
        path: '/profile',
        builder: (context, match) => const ProfilePage(),
      ),
    ],
    notFoundBuilder: (context) => Scaffold(
      appBar: AppBar(title: const Text('Not found')),
      body: const Center(child: Text('This route does not exist.')),
    ),
  );
}
