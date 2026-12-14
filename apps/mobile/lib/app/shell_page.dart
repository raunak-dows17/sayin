// Flutter 3.50 Material migration; raw_lib's widgets use Flutter Material.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'package:flutter/material.dart';

import 'package:sayin/core/ui/glass.dart';
import 'package:sayin/features/contacts/presentation/contacts_page.dart';
import 'package:sayin/features/health/presentation/home_page.dart';
import 'package:sayin/features/profile/presentation/profile_page.dart';

class ShellPage extends StatefulWidget {
  const ShellPage({super.key});

  @override
  State<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends State<ShellPage> {
  int _index = 0;
  final Set<int> _visited = <int>{0};

  late final List<Widget> _pages = <Widget>[
    HomePage(onOpenContacts: _openContacts),
    const ContactsPage(),
    const ProfilePage(),
  ];

  void _openContacts() => _select(1);

  void _select(int index) {
    setState(() {
      _index = index;
      _visited.add(index);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      backgroundColor: Colors.transparent,
      body: Stack(
        children: <Widget>[
          for (var index = 0; index < _pages.length; index++)
            if (_visited.contains(index))
              Offstage(
                offstage: _index != index,
                child: TickerMode(
                  enabled: _index == index,
                  child: _pages[index],
                ),
              ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(18, 0, 18, 14),
        child: GlassPanel(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          borderRadius: 30,
          child: Row(
            children: <Widget>[
              _NavItem(
                label: 'Chats',
                icon: Icons.chat_bubble_outline_rounded,
                activeIcon: Icons.chat_bubble_rounded,
                active: _index == 0,
                onTap: () => _select(0),
              ),
              _NavItem(
                label: 'Contacts',
                icon: Icons.people_outline_rounded,
                activeIcon: Icons.people_rounded,
                active: _index == 1,
                onTap: () => _select(1),
              ),
              _NavItem(
                label: 'You',
                icon: Icons.person_outline_rounded,
                activeIcon: Icons.person_rounded,
                active: _index == 2,
                onTap: () => _select(2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.active,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = active
        ? theme.colorScheme.onPrimary
        : theme.colorScheme.onSurfaceVariant;
    return Expanded(
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: active ? theme.colorScheme.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(active ? activeIcon : icon, size: 22, color: color),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: color,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
