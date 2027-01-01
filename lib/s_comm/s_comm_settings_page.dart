// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/s_comm/cards/card_view.dart';
import 'package:fluffychat/s_comm/daily_games/daily_game.dart';
import 'package:fluffychat/s_comm/desktop_tray.dart';
import 'package:fluffychat/s_comm/events/events_page.dart';
import 'package:fluffychat/s_comm/feed/feed_entry.dart';
import 'package:fluffychat/s_comm/games_page/home_widgets.dart';
import 'package:fluffychat/s_comm/go_secure/settings.dart';
import 'package:fluffychat/s_comm/keys/keyboard_settings.dart';
import 'package:fluffychat/s_comm/live_messages/live_settings.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/look/look_settings.dart';
import 'package:fluffychat/s_comm/nearby/nearby_settings.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/screen_share_quality.dart';
import 'package:fluffychat/s_comm/spell/spell_keys.dart';
import 'package:fluffychat/s_comm/translation/translation_settings.dart';
import 'package:fluffychat/s_comm/updater.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Settings > s-comm: everything s-comm adds to FluffyChat's settings, in
/// sections that open with a tap.
class SCommSettingsPage extends StatelessWidget {
  static const route = '/rooms/settings/s-comm';

  const SCommSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text('s-comm', style: SCommLook.exactText),
        automaticallyImplyLeading: !FluffyThemes.isColumnMode(context),
        centerTitle: FluffyThemes.isColumnMode(context),
      ),
      body: ListTileTheme(
        iconColor: theme.colorScheme.onSurface,
        child: MaxWidthBody(
          child: Column(
            children: [
              // The way back out of the runes stays in Latin letters.
              _Section(
                icon: Icons.palette_outlined,
                title: 'Look',
                subtitle:
                    'Themes, colours, rune letters, bubbles, profile pictures',
                titleStyle: SCommLook.exactText,
                children: const [SCommLookSettings()],
              ),
              const _Section(
                icon: Icons.forum_outlined,
                title: 'Messages',
                subtitle:
                    'Link previews, effects, formatting, live messages, sending '
                    'files, GIFs, emoji, cards, timestamps, events and '
                    'reminders, spell checking',
                children: [
                  SCommSwitchListTile(
                    setting: SCommSettings.sendLinkPreviews,
                    title: 'Send link previews',
                    subtitle:
                        'When you send a link, s-comm adds its title, '
                        'description and picture to the message, so others '
                        'see a preview without their app visiting the site.',
                  ),
                  SCommSwitchListTile(
                    setting: SCommSettings.messageEffects,
                    title: 'Message effects',
                    subtitle:
                        'Confetti, snow, explosions and raining emoji over '
                        'the chat. Send them with /confetti, /snow, '
                        '/explosion and /rain.',
                  ),
                  SCommSwitchListTile(
                    setting: SCommSettings.composerPreview,
                    title: 'Preview formatting',
                    subtitle:
                        'Shows how a message with formulas, code or other '
                        'formatting will look while you write it.',
                  ),
                  SCommLiveSettings(),
                  SCommSwitchListTile(
                    setting: SCommSettings.fileSendingText,
                    title: 'Show progress text when sending files',
                    subtitle:
                        'Words like "Generating thumbnail" under a file you '
                        'send. Off: just the small spinner.',
                  ),
                  SCommSwitchListTile(
                    setting: SCommSettings.compressPictures,
                    title: 'Compress pictures by default',
                    subtitle:
                        'Shrinks pictures to 1600 px before sending. Off: '
                        'pictures go as they are. You can still switch it in '
                        'the send dialog.',
                  ),
                  SCommSwitchListTile(
                    setting: SCommSettings.photoAlbums,
                    title: 'Photo albums',
                    subtitle:
                        'Shows pictures that were sent together as one grid. '
                        'Off: one below the other.',
                  ),
                  SCommSwitchListTile(
                    setting: SCommSettings.gifSearch,
                    title: 'GIFs',
                    subtitle:
                        'A GIFs tab next to Emojis and Stickers, searching '
                        'Klipy through ws42.top, so Klipy never sees your IP '
                        'address. Your favourite GIFs follow your account.',
                  ),
                  SCommSwitchListTile(
                    setting: SCommSettings.spaceEmotePacks,
                    title: 'Emoji from your main space everywhere',
                    subtitle:
                        'Turns on the emoji packs of the rooms in the space '
                        'with #general, for every chat. A pack you turn off '
                        'in Settings > Emotes stays off.',
                  ),
                  SCommCardsSettings(),
                  SCommSwitchListTile(
                    setting: SCommSettings.timestamps,
                    title: 'Timestamps',
                    subtitle:
                        'Times like "in 3 hours" that keep up, and that '
                        'everyone sees in their own time zone. Insert one from '
                        'S-Comm Extras in the + menu, or type it like on Discord: '
                        '<t:1798914600:R>.',
                  ),
                  SCommEventsSettings(),
                  SCommSpellSettings(),
                ],
              ),
              const _Section(
                icon: Icons.view_list_outlined,
                title: 'Chat list',
                subtitle: 'How the rooms of a space are shown',
                children: [
                  SCommSwitchListTile(
                    setting: SCommSettings.spaceRoomsAsChats,
                    title: 'Show rooms in spaces like chats',
                    subtitle:
                        'Bigger pictures and the latest message for the rooms '
                        "you're in, as in the chat list.",
                  ),
                ],
              ),
              _Section(
                icon: Icons.notifications_outlined,
                title: 'Notifications',
                subtitle: 'Lock screen, tray and your own scripts',
                children: [
                  if (PlatformInfos.isMobile)
                    const SCommSwitchListTile(
                      setting: SCommSettings.lockScreenContent,
                      title: 'Show message text on the lock screen',
                      subtitle:
                          'Otherwise a locked phone only shows that a message '
                          'arrived.',
                    ),
                  const SCommTraySettings(),
                  ListTile(
                    title: const Text('Notification hooks'),
                    subtitle: const Text(
                      'Your own scripts that rewrite or hide notifications',
                    ),
                    trailing: const Icon(Icons.chevron_right_outlined),
                    onTap: () => context.go('$route/hooks'),
                  ),
                ],
              ),
              if (PlatformInfos.isAndroid) const NearbySettings(),
              const _Section(
                icon: Icons.enhanced_encryption_outlined,
                title: 'Go Secure and encryption',
                subtitle: 'Reading sealed messages, people with new keys',
                children: [
                  GoSecureSettings(),
                  SCommSwitchListTile(
                    setting: SCommSettings.verifyBeforeFirstMessage,
                    title: 'Ask before messaging people with new keys',
                    subtitle:
                        'Show who can read your message before your first '
                        "message to people whose encryption keys you haven't "
                        'checked. Off: their keys are trusted on first use.',
                  ),
                ],
              ),
              if (!PlatformInfos.isMobile)
                const _Section(
                  icon: Icons.call_outlined,
                  title: 'Calls',
                  subtitle: 'Screen share quality',
                  children: [SCommScreenShareQualityTile()],
                ),
              const _Section(
                icon: Icons.translate,
                title: 'Translation',
                subtitle: 'Your language and the translation server',
                children: [TranslationSettings()],
              ),
              const _Section(
                icon: Icons.sports_esports_outlined,
                title: 'rhysfuller.com',
                // The Feed and the daily games need a sign-in, which the web
                // version doesn't have.
                subtitle: kIsWeb
                    ? 'Game cards, your games'
                    : 'Game cards, Feed, Wordle, Quotes and your games',
                children: [
                  SCommSwitchListTile(
                    setting: SCommSettings.gameCards,
                    title: 'Game cards',
                    subtitle:
                        'Show the board for rhysfuller.com game links, and '
                        'the games going on at the top of a chat. Your device '
                        'asks the site for them, so the site sees your IP '
                        'address.',
                  ),
                  SCommFeedSettings(),
                  SCommDailySettings(),
                  SCommGamesPageSettings(),
                ],
              ),
              const _Section(
                icon: Icons.keyboard_outlined,
                title: 'Keyboard',
                subtitle: 'Shortcuts, vim mode and macros',
                children: [SCommKeyboardSettings()],
              ),
              // A browser keeps its downloads to itself.
              if (!kIsWeb)
                ListTile(
                  leading: const Icon(Icons.storage_outlined),
                  title: const Text('Storage'),
                  subtitle: const Text(
                    'Which chats take up space on this device',
                  ),
                  trailing: const Icon(Icons.chevron_right_outlined),
                  onTap: () => context.go('$route/storage'),
                ),
              if (SCommUpdater.supported) ...[
                Divider(color: theme.dividerColor),
                const SCommUpdateTile(),
                const SCommUnstableUpdatesTile(),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final TextStyle? titleStyle;
  final List<Widget> children;

  const _Section({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.children,
    this.titleStyle,
  });

  @override
  Widget build(BuildContext context) => ExpansionTile(
    leading: Icon(icon),
    title: Text(title, style: titleStyle),
    subtitle: Text(subtitle, style: titleStyle),
    shape: const Border(),
    childrenPadding: const EdgeInsets.only(bottom: 16),
    children: children,
  );
}
