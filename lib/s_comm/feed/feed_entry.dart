// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/chat_list/navi_rail_item.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Whether to offer the Feed. The web version can't sign in to
/// rhysfuller.com, so it never does.
bool get sCommFeedOn => !kIsWeb && SCommSettings.feed.value;

/// The Feed in the rail with the spaces, or nothing while it's off.
class SCommFeedRailItem extends StatelessWidget {
  const SCommFeedRailItem({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: SCommSettings.changes,
    builder: (context, _, _) => sCommFeedOn
        ? NaviRailItem(
            // The rail marks the list beside it, and that stays as it was.
            isSelected: false,
            onTap: () => context.go(
              GoRouter.of(context).state.uri.path == '/rooms/feed'
                  ? '/rooms'
                  : '/rooms/feed',
            ),
            icon: const Padding(
              padding: EdgeInsets.all(12),
              child: Icon(Icons.rss_feed_outlined),
            ),
            toolTip: 'Feed',
          )
        : const SizedBox.shrink(),
  );
}

/// Turns the Feed on, in the chat settings.
class SCommFeedSettings extends StatelessWidget {
  const SCommFeedSettings({super.key});

  @override
  Widget build(BuildContext context) => kIsWeb
      ? const SizedBox.shrink()
      : ValueListenableBuilder(
          valueListenable: SCommSettings.changes,
          builder: (context, _, _) => Column(
            children: [
              const SCommSwitchListTile(
                setting: SCommSettings.feed,
                title: 'Feed',
                subtitle:
                    'Read your rhysfuller.com Feed in s-comm. Open it from '
                    'the menu behind your profile picture, or beside your '
                    'spaces.',
              ),
              if (SCommSettings.feed.value)
                const SCommSwitchListTile(
                  setting: SCommSettings.feedPictures,
                  title: 'Pictures in the Feed',
                  subtitle:
                      "They come from each article's own site, so those sites "
                      'see your IP address.',
                ),
            ],
          ),
        );
}
