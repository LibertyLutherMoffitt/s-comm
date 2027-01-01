// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// s-comm's own settings, kept out of upstream's AppSettings enum so that
/// FluffyChat updates don't conflict with them. Stored in the same
/// SharedPreferences under `top.ws42.scomm.*` keys.
class SCommSetting<T> {
  final String key;
  final T defaultValue;

  const SCommSetting(this.key, this.defaultValue);

  T get value {
    final Object? stored;
    try {
      stored = AppSettings.store.get(key);
    } catch (_) {
      // Settings not loaded yet (early startup, some tests).
      return defaultValue;
    }
    if (stored is T) return stored;
    if (defaultValue is List<String> && stored is List) {
      return stored.cast<String>() as T;
    }
    return defaultValue;
  }

  Future<void> setItem(T newValue) async {
    final store = AppSettings.store;
    switch (newValue) {
      case final bool v:
        await store.setBool(key, v);
      case final int v:
        await store.setInt(key, v);
      case final double v:
        await store.setDouble(key, v);
      case final String v:
        await store.setString(key, v);
      case final List<String> v:
        await store.setStringList(key, v);
      default:
        await store.remove(key);
    }
    _notify();
  }

  Future<void> reset() async {
    await AppSettings.store.remove(key);
    _notify();
  }

  void _notify() {
    SCommSettings.changes.value++;
    if (key.contains('.theme.')) SCommSettings.lookChanges.value++;
  }
}

abstract class SCommSettings {
  /// Bumped on every change, so the app can rebuild its theme.
  static final ValueNotifier<int> changes = ValueNotifier(0);

  /// Bumped when a look setting changes, so the app rebuilds its theme.
  static final ValueNotifier<int> lookChanges = ValueNotifier(0);

  static const _p = 'top.ws42.scomm';

  // Notifications
  static const lockScreenContent = SCommSetting<bool>(
    '$_p.notifications.lock_screen_content',
    false,
  );

  /// JSON, read and written by NotificationHook.
  static const notificationHooks = SCommSetting<String>(
    '$_p.notifications.hooks',
    '',
  );

  /// The scripts allowed to run on this device. Never synced: the homeserver
  /// can change synced settings, and with them which hooks there are.
  static const allowedHooks = SCommSetting<List<String>>(
    '$_p.notifications.allowed_hooks',
    <String>[],
  );

  // Chat
  static const gameCards = SCommSetting<bool>('$_p.chat.game_cards', true);

  /// Confetti and the like over the chat (SCommEffects).
  static const messageEffects = SCommSetting<bool>('$_p.chat.effects', true);

  /// How a message with formatting will look, above the message field.
  static const composerPreview = SCommSetting<bool>('$_p.chat.preview', true);

  /// Whether code you write in `<s-comm code>` is sent as a live message
  /// (lib/s_comm/live_messages/). They are shown either way.
  static const sendLiveMessages = SCommSetting<bool>(
    '$_p.chat.send_live_messages',
    false,
  );

  /// The shared file in a chat's menu, a test (lib/s_comm/code_editor/).
  /// Switched on under About > Advanced configurations.
  static const sharedCode = SCommSetting<bool>('$_p.code.enabled', false);

  // Feed (lib/s_comm/feed/)
  static const feed = SCommSetting<bool>('$_p.feed.enabled', false);

  /// Load articles' pictures, from their own sites.
  static const feedPictures = SCommSetting<bool>('$_p.feed.pictures', false);

  // Daily games (lib/s_comm/daily_games/)
  static const wordle = SCommSetting<bool>('$_p.daily_games.wordle', false);
  static const quotes = SCommSetting<bool>('$_p.daily_games.quotes', false);

  /// The page with all of your games (lib/s_comm/games_page/).
  static const gamesPage = SCommSetting<bool>('$_p.games.page', false);

  /// Your games on Android's Home screen (home_widgets.dart). Not synced: it's
  /// per phone.
  static const homeWidgets = SCommSetting<bool>('$_p.games.widgets', false);

  /// Messages that start with `<card>` (lib/s_comm/cards/).
  static const cards = SCommSetting<bool>('$_p.chat.cards', true);

  /// Times in the reader's own time zone (lib/s_comm/formatting/timestamps.dart).
  static const timestamps = SCommSetting<bool>('$_p.chat.timestamps', true);

  /// Events in chats, and reminders (lib/s_comm/events/).
  static const events = SCommSetting<bool>('$_p.events.enabled', true);

  /// Chat over Bluetooth (lib/s_comm/nearby/). Not synced: it's this device's
  /// radio and battery.
  static const nearby = SCommSetting<bool>('$_p.nearby.enabled', false);

  // Calls
  /// Screen shares' bitrate in Mbps (lib/s_comm/screen_share_quality.dart).
  /// Not synced: it depends on each device's connection.
  static const screenShareMbps = SCommSetting<int>(
    '$_p.call.screen_share_mbps',
    12,
  );

  // Emoji
  static const recentEmojis = SCommSetting<List<String>>(
    '$_p.emoji.recent',
    <String>[],
  );

  // Desktop
  static const vimMode = SCommSetting<bool>('$_p.vim.enabled', false);
  static const vimMacros = SCommSetting<String>('$_p.vim.macros', '');

  // Go Secure
  static const goSecureReveal = SCommSetting<String>(
    '$_p.go_secure.reveal',
    'hold',
  );
  static const goSecureStyle = SCommSetting<String>(
    '$_p.go_secure.style',
    'machine',
  );
  static const goSecureAnimations = SCommSetting<bool>(
    '$_p.go_secure.animations',
    true,
  );

  // Translation. The target is a TranslationLanguage code. The server speaks
  // LibreTranslate's API; empty for none. The default one wants a sign-in,
  // which doesn't work on the web yet (see S-COMM.md).
  static const translationTargetLanguage = SCommSetting<String>(
    '$_p.translation.target_language',
    'en',
  );
  static const translationServer = SCommSetting<String>(
    '$_p.translation.server',
    kIsWeb ? '' : 'https://rhysfuller.com/translate',
  );
  static const translationServerFirst = SCommSetting<bool>(
    '$_p.translation.server_first',
    false,
  );
  static const translationServerInEncryptedRooms = SCommSetting<bool>(
    '$_p.translation.server_in_encrypted_rooms',
    false,
  );

  // Look
  // The defaults are the s-comm look (SCommLook.defaultPresetId), drawn
  // from the app icon.
  static const themePreset = SCommSetting<String>('$_p.theme.preset', 's-comm');
  static const backgroundColor = SCommSetting<int>(
    '$_p.theme.background',
    0xFF120A16,
  );
  static const accentColor = SCommSetting<int>('$_p.theme.accent', 0xFFD01D38);
  static const amoled = SCommSetting<bool>('$_p.theme.amoled', false);
  static const whiteText = SCommSetting<bool>('$_p.theme.white_text', false);
  static const bubbleShape = SCommSetting<String>(
    '$_p.theme.bubble_shape',
    'round',
  );
  static const messageLayout = SCommSetting<String>(
    '$_p.theme.message_layout',
    'split',
  );
  static const showAvatars = SCommSetting<bool>('$_p.theme.avatars', true);
  static const avatarShape = SCommSetting<String>(
    '$_p.theme.avatar_shape',
    'hexagon',
  );
  static const avatarScale = SCommSetting<double>(
    '$_p.theme.avatar_scale',
    1.0,
  );
  static const avatarOutline = SCommSetting<String>(
    '$_p.theme.avatar_outline',
    'thin',
  );
  static const font = SCommSetting<String>('$_p.theme.font', 'system');

  /// Runes turned on by hand, which stay with every preset. Read it through
  /// SCommLook.runes, as a preset or a shared theme can bring runes too.
  static const runes = SCommSetting<bool>('$_p.theme.runes', false);

  /// With profile pictures off: each sender's name in a column to the left
  /// of their messages, like Discord's compact mode.
  static const namesBeside = SCommSetting<bool>(
    '$_p.theme.names_beside',
    false,
  );

  /// Messages and the message field across the whole width of the chat,
  /// instead of FluffyChat's limit.
  static const fullWidthChat = SCommSetting<bool>(
    '$_p.theme.full_width',
    false,
  );

  /// Reactions show the count and the pictures of who reacted, like
  /// "✅ 2 (Alice)(Bob)": up to 5, or 4 and "+N".
  static const reactionAvatars = SCommSetting<bool>(
    '$_p.look.reaction_avatars',
    false,
  );

  /// How big emoji reactions are drawn under messages (ReactionSize).
  static const reactionSize = SCommSetting<String>(
    '$_p.theme.reaction_size',
    'normal',
  );

  /// Words like "Generating thumbnail" or "Uploading" under a file you
  /// send, and the "do not exit" note. Off: the small spinner says enough.
  static const fileSendingText = SCommSetting<bool>(
    '$_p.chat.file_sending_text',
    false,
  );

  /// Whether the send dialog's Compress switch starts on. Off sends
  /// pictures as they are, like Element.
  static const compressPictures = SCommSetting<bool>(
    '$_p.chat.compress_pictures',
    false,
  );

  /// Desktop: closing the window leaves s-comm running in the tray, so
  /// notifications keep coming (SCommTray). Not synced: it's per computer.
  static const runInBackground = SCommSetting<bool>(
    '$_p.desktop.run_in_background',
    true,
  );

  /// Also update to unstable builds (pre-releases of big changes), not only to
  /// releases (SCommUpdater). Not synced: it's per device.
  static const unstableUpdates = SCommSetting<bool>(
    '$_p.updates.unstable',
    false,
  );

  /// Spell checking in the message field (web and desktop), like iamb's.
  static const spellCheck = SCommSetting<bool>('$_p.spell.enabled', true);

  /// Words you added (iamb's `za`).
  static const spellWords = SCommSetting<List<String>>(
    '$_p.spell.words',
    <String>[],
  );

  /// Link previews made when you send a link, for everyone to see
  /// (SCommLinkPreviews).
  static const sendLinkPreviews = SCommSetting<bool>(
    '$_p.chat.send_link_previews',
    true,
  );

  // Emoji packs of the rooms in your main space (the one with
  // #general:ws42.top), turned on for every chat. See space_emote_packs.dart.
  static const spaceEmotePacks = SCommSetting<bool>(
    '$_p.chat.space_emote_packs',
    true,
  );

  /// Pictures sent together as one grid (photo_album.dart).
  static const photoAlbums = SCommSetting<bool>('$_p.chat.albums', true);

  // The GIF tab in the emoji picker, and the server it searches through
  // (gifs/gif_search.dart). The server keeps the Klipy key and asks Klipy
  // in its own name, so Klipy never sees who searched.
  static const gifSearch = SCommSetting<bool>('$_p.chat.gif_search', true);
  static const gifServer = SCommSetting<String>(
    '$_p.chat.gif_server',
    'https://ws42.top/_scomm/gifs',
  );

  // A space's rooms drawn like the chat list: bigger pictures and the last
  // message, instead of the compact tree.
  static const spaceRoomsAsChats = SCommSetting<bool>(
    '$_p.chat_list.space_rooms_as_chats',
    false,
  );

  /// Whether a dialog asks before your first message to people whose
  /// encryption keys you haven't checked. Off: everyone on ws42.top shares
  /// one homeserver, so it mostly just gets in the way.
  static const verifyBeforeFirstMessage = SCommSetting<bool>(
    '$_p.encryption.verify_before_first_message',
    false,
  );
}

/// A switch for an s-comm setting.
class SCommSwitchListTile extends StatelessWidget {
  final SCommSetting<bool> setting;
  final String title;
  final String? subtitle;

  const SCommSwitchListTile({
    super.key,
    required this.setting,
    required this.title,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    // Something else can change it too, like picking a look.
    return ValueListenableBuilder(
      valueListenable: SCommSettings.changes,
      builder: (context, _, _) => SwitchListTile.adaptive(
        value: setting.value,
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle),
        onChanged: setting.setItem,
      ),
    );
  }
}

extension SCommFileProgressText on Widget {
  /// The words under a file being sent ("Uploading"), shown only with
  /// [SCommSettings.fileSendingText]; the spinner beside them stays.
  Widget sCommFileProgressText(Event event) =>
      event.fileSendingStatus == null || SCommSettings.fileSendingText.value
      ? this
      : const SizedBox.shrink();
}
