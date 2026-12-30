// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/chat_list/navi_rail_item.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// One of s-comm's own pages in the rail with the spaces. A second tap closes
/// it.
class SCommRailItem extends StatelessWidget {
  final String path;
  final String title;
  final IconData icon;

  /// Whether something waits for you there.
  final bool light;

  const SCommRailItem({
    super.key,
    required this.path,
    required this.title,
    required this.icon,
    this.light = false,
  });

  @override
  Widget build(BuildContext context) => NaviRailItem(
    // The rail marks the list beside it, and that stays as it was.
    isSelected: false,
    onTap: () => context.go(
      GoRouter.of(context).state.uri.path == path ? '/rooms' : path,
    ),
    icon: Padding(
      padding: const EdgeInsets.all(12),
      child: Badge(
        isLabelVisible: light,
        smallSize: 10,
        backgroundColor: Theme.of(context).colorScheme.error,
        child: Icon(icon),
      ),
    ),
    toolTip: title,
  );
}
