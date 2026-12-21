// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/widgets/theme_builder.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Account data that carries the shared settings, so every s-comm a person
/// signs in to looks and behaves the same.
const sCommSettingsSyncType = 'top.ws42.scomm.settings';

const _themeModeKey = 'theme_mode';
const _primaryColorKey = 'primary_color';

/// The settings that follow the account, each listed with a value of its
/// type. Account data is readable by the homeserver's admins, so nothing
/// secret goes here. Chat wallpaper, emote packs and quick reactions are
/// already in account data upstream.
///
/// Kept on each device on purpose:
/// - Push: the UnifiedPush endpoint and gateway, which hold device tokens.
/// - Security: who room keys are shared with, so one stolen session can't
///   loosen it for every device; error report choices and crash hashes.
/// - Sign-in: homeserver, OIDC and client records.
/// - Lock screen message text: a phone and a desktop are seen by different
///   people, so each device keeps its own (off by default).
/// - Habits that depend on the device: Enter to send, double tap to react,
///   recent emojis, the emoji language, microphone and call volume
///   settings, update checks, and which panels and filters are open.
/// - Branding links set by config.json or MDM.
final Map<String, Object> sCommSyncedSettings = {
  // Look
  _themeModeKey: '',
  _primaryColorKey: 0,
  for (final s in <AppSettings>[
    AppSettings.colorSchemeSeedInt,
    AppSettings.fontSizeFactor,
    AppSettings.messagePreviewMaxLines,
    // Chat
    AppSettings.renderHtml,
    AppSettings.hideRedactedEvents,
    AppSettings.hideUnknownEvents,
    AppSettings.autoplayImages,
    AppSettings.showThumbnailsInTimeline,
    AppSettings.swipeRightToLeftToReply,
    AppSettings.doubleTapReaction,
    AppSettings.hideRoomsInSpaces,
    AppSettings.webNotificationSound,
    // What other people see of you
    AppSettings.sendTypingNotifications,
    AppSettings.sendPublicReadReceipts,
  ])
    s.key: s.defaultValue as Object,
  for (final s in <SCommSetting<Object>>[
    SCommSettings.favoriteEmojis,
    SCommSettings.vimMode,
    SCommSettings.vimMacros,
    SCommSettings.themePreset,
    SCommSettings.backgroundColor,
    SCommSettings.accentColor,
    SCommSettings.amoled,
    SCommSettings.bubbleShape,
    SCommSettings.messageLayout,
    SCommSettings.showAvatars,
    SCommSettings.avatarShape,
    SCommSettings.avatarScale,
    SCommSettings.avatarOutline,
    SCommSettings.useSystemFont,
  ])
    s.key: s.defaultValue,
};

final _running = <Client>{};

/// Keeps the shared settings in step with the account, from now until the
/// client signs out. The first round lets what's on the account win and
/// uploads only what it doesn't have yet. After that, a change on either
/// side is copied to the other on the next sync, which is right away for a
/// change from another device and within half a minute for one made here
/// (an s-comm setting goes up straight away).
void startSettingsSync(BuildContext context, Client client) {
  if (!client.isLogged() || !_running.add(client)) return;
  _SettingsSync(client, ThemeController.of(context)).start();
}

class _SettingsSync {
  final Client client;
  final ThemeController theme;
  Map<String, String>? _base;
  StreamSubscription<SyncUpdate>? _sub;
  bool _busy = false;

  _SettingsSync(this.client, this.theme);

  void start() {
    // No timer: every sync is a chance to compare, and a pending timer
    // would outlive the widget tests.
    _sub = client.onSync.stream.listen((_) => _round());
    SCommSettings.changes.addListener(_round);
    _round();
  }

  void _stop() {
    _sub?.cancel();
    SCommSettings.changes.removeListener(_round);
    _running.remove(client);
  }

  Future<void> _round() async {
    if (_busy) return;
    if (!client.isLogged()) return _stop();
    if (client.prevBatch == null) return;
    _busy = true;
    try {
      await _merge();
    } catch (e, s) {
      Logs().w('s-comm settings sync failed', e, s);
    } finally {
      _busy = false;
    }
  }

  Future<void> _merge() async {
    final local = _readLocal();
    final remote = _readRemote();
    final base = _base;
    final merged = <String, String>{};
    final toApply = <String, String?>{};

    for (final key in sCommSyncedSettings.keys) {
      final l = local[key];
      final r = remote[key];
      final String? value;
      if (base == null) {
        // First round: the account wins, this device fills the gaps.
        value = r ?? l;
      } else if (r != base[key]) {
        value = r;
      } else {
        value = l;
      }
      if (value != null) merged[key] = value;
      if (value != l) toApply[key] = value;
    }

    if (!_sameMap(merged, remote)) {
      await client.setAccountData(client.userID!, sCommSettingsSyncType, {
        'settings': {
          for (final e in merged.entries) e.key: jsonDecode(e.value),
        },
      });
    }
    _base = merged;
    if (toApply.isNotEmpty) await _apply(toApply);
  }

  Map<String, String> _readLocal() {
    final store = AppSettings.store;
    return {
      for (final key in sCommSyncedSettings.keys)
        if (store.get(key) != null) key: jsonEncode(store.get(key)),
    };
  }

  Map<String, String> _readRemote() {
    final settings = client.accountData[sCommSettingsSyncType]?.content
        .tryGetMap<String, Object?>('settings');
    if (settings == null) return {};
    return {
      for (final e in settings.entries)
        if (e.value != null &&
            sCommSyncedSettings.containsKey(e.key) &&
            _fits(e.value, sCommSyncedSettings[e.key]!))
          e.key: jsonEncode(_cast(e.value, sCommSyncedSettings[e.key]!)),
    };
  }

  Future<void> _apply(Map<String, String?> changes) async {
    final store = AppSettings.store;
    for (final MapEntry(:key, :value) in changes.entries) {
      final example = sCommSyncedSettings[key]!;
      final v = value == null ? null : _cast(jsonDecode(value), example);
      if (key == _themeModeKey) {
        final mode = ThemeMode.values.where((m) => m.name == v).firstOrNull;
        if (mode != null) await theme.setThemeMode(mode);
        continue;
      }
      if (key == _primaryColorKey) {
        await theme.setPrimaryColor(v is int ? Color(v) : null);
        continue;
      }
      switch (v) {
        case null:
          await store.remove(key);
        case final bool b:
          await store.setBool(key, b);
        case final int i:
          await store.setInt(key, i);
        case final double d:
          await store.setDouble(key, d);
        case final String s:
          await store.setString(key, s);
        case final List<String> l:
          await store.setStringList(key, l);
      }
    }
    SCommSettings.changes.value++;
    SCommSettings.lookChanges.value++;
  }
}

bool _fits(Object? value, Object example) => switch (example) {
  bool() => value is bool,
  num() => value is num,
  String() => value is String,
  List() => value is List && value.every((e) => e is String),
  _ => false,
};

/// Web encodes 1.0 as 1, so numbers take the type the setting expects.
Object? _cast(Object? value, Object example) => switch (example) {
  double() when value is num => value.toDouble(),
  int() when value is num => value.toInt(),
  List() when value is List => value.cast<String>().toList(),
  _ => value,
};

bool _sameMap(Map<String, String> a, Map<String, String> b) =>
    a.length == b.length && a.entries.every((e) => b[e.key] == e.value);
