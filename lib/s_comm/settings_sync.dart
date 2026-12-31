// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/widgets/theme_builder.dart';
import 'package:flutter/foundation.dart';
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
/// - Which notification hooks may run: the hooks are shared, but anyone who
///   can change account data could add one, so each device asks first.
/// - Lock screen message text: a phone and a desktop are seen by different
///   people, so each device keeps its own (off by default).
/// - How Go Secure messages are revealed: on a phone on the train and a
///   desktop at home, different people look over your shoulder.
/// - Translation: the server, and whether it may see text from encrypted
///   rooms. Each device signs in to it separately.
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
    SCommSettings.gameCards,
    SCommSettings.messageEffects,
    SCommSettings.composerPreview,
    SCommSettings.sendLiveMessages,
    SCommSettings.feed,
    SCommSettings.feedPictures,
    SCommSettings.wordle,
    SCommSettings.quotes,
    SCommSettings.gamesPage,
    SCommSettings.cards,
    SCommSettings.timestamps,
    SCommSettings.events,
    SCommSettings.vimMode,
    SCommSettings.vimMacros,
    SCommSettings.notificationHooks,
    SCommSettings.goSecureStyle,
    SCommSettings.goSecureAnimations,
    SCommSettings.themePreset,
    SCommSettings.backgroundColor,
    SCommSettings.accentColor,
    SCommSettings.amoled,
    SCommSettings.whiteText,
    SCommSettings.bubbleShape,
    SCommSettings.messageLayout,
    SCommSettings.showAvatars,
    SCommSettings.avatarShape,
    SCommSettings.avatarScale,
    SCommSettings.avatarOutline,
    SCommSettings.font,
    SCommSettings.runes,
    SCommSettings.namesBeside,
    SCommSettings.fullWidthChat,
    SCommSettings.reactionSize,
    SCommSettings.reactionAvatars,
    SCommSettings.verifyBeforeFirstMessage,
    SCommSettings.fileSendingText,
    SCommSettings.compressPictures,
    SCommSettings.spellCheck,
    SCommSettings.sendLinkPreviews,
    SCommSettings.spellWords,
    // Synced so that two devices don't keep turning the packs on and off.
    SCommSettings.spaceEmotePacks,
    SCommSettings.gifSearch,
    SCommSettings.photoAlbums,
    SCommSettings.spaceRoomsAsChats,
  ])
    s.key: s.defaultValue,
};

final _running = <Client>{};

/// The account whose settings this device shares.
const _ownerKey = 'top.ws42.scomm.settings_sync_owner';

/// Keeps the shared settings in step with the account, from now until the
/// client signs out. The first round after signing in lets what's on the
/// account win and uploads only what it doesn't have yet. After that, a
/// change on either side is copied to the other on the next sync, which is
/// right away for a change from another device and within half a minute for
/// one made here (an s-comm setting goes up straight away). What was last
/// agreed on is stored, so a change made just before closing the app, or
/// offline, still goes up on the next start.
///
/// All accounts on a device use the same settings, so only one of them is
/// kept in step: the first to sign in, until it signs out. With more, one
/// account's settings would end up on the other's devices.
void startSettingsSync(
  BuildContext context,
  Client client,
  List<Client> clients,
) {
  final store = AppSettings.store;
  final owner = store.getString(_ownerKey);
  final synced = settingsSyncClient(client, clients, owner);
  if (!synced.isLogged() || !_running.add(synced)) return;
  final sync = _SettingsSync(synced, ThemeController.of(context));
  if (owner != synced.userID) {
    store.setString(_ownerKey, synced.userID!);
    // Taking over from another account: what is on this device isn't a
    // change made to this one, so its own settings win again.
    if (owner != null) store.remove(sync._baseKey);
  }
  sync.start();
}

/// The account to keep in step: the [owner] while it is signed in, or else
/// the [active] one.
@visibleForTesting
Client settingsSyncClient(Client active, List<Client> clients, String? owner) =>
    clients
        .where((c) => owner != null && c.isLogged() && c.userID == owner)
        .firstOrNull ??
    active;

class _SettingsSync {
  final Client client;
  final ThemeController theme;

  /// What this device and the account last agreed on, or null before the
  /// first round after signing in.
  Map<String, String>? _base;
  StreamSubscription<SyncUpdate>? _sub;
  bool _busy = false;
  bool _again = false;
  bool _synced = false;

  _SettingsSync(this.client, this.theme);

  void start() {
    // No timer: every sync is a chance to compare, and a pending timer
    // would outlive the widget tests.
    _base = _loadBase();
    _sub = client.onSync.stream.listen((_) {
      _synced = true;
      _round();
    });
    SCommSettings.changes.addListener(_round);
    _round();
  }

  void _stop() {
    _sub?.cancel();
    SCommSettings.changes.removeListener(_round);
    _running.remove(client);
  }

  Future<void> _round() async {
    if (_busy) {
      _again = true;
      return;
    }
    if (!client.isLogged()) return _stop();
    if (client.prevBatch == null) return;
    // Until the first sync the account data is from the last run, so don't
    // upload over what other devices changed since.
    if (_base != null && !_synced) return;
    _busy = true;
    try {
      do {
        _again = false;
        await _merge();
      } while (_again && client.isLogged());
    } catch (e, s) {
      Logs().w('s-comm settings sync failed', e, s);
    } finally {
      _busy = false;
    }
  }

  Future<void> _merge() async {
    final local = _readLocal();
    final remote = readSyncedSettings(
      client.accountData[sCommSettingsSyncType]?.content
          .tryGetMap<String, Object?>('settings'),
      unreadable: _base ?? local,
    );
    final merged = mergeSyncedSettings(local, remote, _base);

    if (!mapEquals(merged, remote)) {
      final content = <String, Object?>{
        'settings': settingsToUpload(
          merged,
          client.accountData[sCommSettingsSyncType]?.content
              .tryGetMap<String, Object?>('settings'),
        ),
      };
      final before = client.accountData[sCommSettingsSyncType];
      await client.setAccountData(
        client.userID!,
        sCommSettingsSyncType,
        content,
      );
      // The SDK only learns of the upload from a later sync. Until then the
      // old value would look like a change from another device.
      if (identical(client.accountData[sCommSettingsSyncType], before)) {
        client.accountData[sCommSettingsSyncType] = BasicEvent(
          type: sCommSettingsSyncType,
          content: content,
        );
      }
    }
    final toApply = {
      for (final key in sCommSyncedSettings.keys)
        if (merged[key] != local[key]) key: merged[key],
    };
    if (toApply.isNotEmpty) await _apply(toApply);
    if (!mapEquals(merged, _base)) await _saveBase(merged);
  }

  String get _baseKey => 'top.ws42.scomm.settings_sync_base.${client.userID}';

  /// The stored base, if it's from this sign-in: a new one gets a new device
  /// ID, and there the account wins again.
  Map<String, String>? _loadBase() {
    final stored = AppSettings.store.getString(_baseKey);
    if (stored == null) return null;
    try {
      final json = jsonDecode(stored) as Map<String, Object?>;
      if (json['device'] != client.deviceID) return null;
      return (json['settings'] as Map).cast<String, String>();
    } catch (e, s) {
      Logs().w('s-comm settings sync: unreadable base', e, s);
      return null;
    }
  }

  Future<void> _saveBase(Map<String, String> base) async {
    _base = base;
    await AppSettings.store.setString(
      _baseKey,
      jsonEncode({'device': client.deviceID, 'settings': base}),
    );
  }

  Map<String, String> _readLocal() {
    final store = AppSettings.store;
    return {
      for (final key in sCommSyncedSettings.keys)
        if (store.get(key) != null) key: jsonEncode(store.get(key)),
    };
  }

  Future<void> _apply(Map<String, String?> changes) async {
    final store = AppSettings.store;
    for (final MapEntry(:key, :value) in changes.entries) {
      final example = sCommSyncedSettings[key]!;
      final v = value == null ? null : sCommCast(jsonDecode(value), example);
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

/// The settings on the account ([raw]) that this version knows. One it can't
/// read, as a newer s-comm stores it differently, counts as not changed, with
/// its value in [unreadable]: leaving it out would look like a reset.
@visibleForTesting
Map<String, String> readSyncedSettings(
  Map<String, Object?>? raw, {
  required Map<String, String> unreadable,
}) => {
  for (final MapEntry(:key, :value) in (raw ?? const {}).entries)
    if (sCommSyncedSettings[key] case final example?)
      if (sCommFits(value, example))
        key: jsonEncode(sCommCast(value, example))
      else
        key: ?unreadable[key],
};

/// Merges the settings of this device and the account, given the [base] they
/// last agreed on: the side that changed wins, and the account if both did.
@visibleForTesting
Map<String, String> mergeSyncedSettings(
  Map<String, String> local,
  Map<String, String> remote,
  Map<String, String>? base,
) {
  final merged = <String, String>{};
  for (final key in sCommSyncedSettings.keys) {
    final l = local[key];
    final r = remote[key];
    final value = base == null
        // First round: the account wins, this device fills the gaps.
        ? r ?? l
        : r != base[key]
        ? r
        : l;
    if (value != null) merged[key] = value;
  }
  return merged;
}

/// The [merged] settings, plus those on the account ([raw]) that this version
/// doesn't know or can't read: a newer s-comm on another device put them
/// there, and would take their absence for a reset.
@visibleForTesting
Map<String, Object?> settingsToUpload(
  Map<String, String> merged,
  Map<String, Object?>? raw,
) => {
  for (final e in (raw ?? const <String, Object?>{}).entries)
    if (sCommSyncedSettings[e.key] == null ||
        !sCommFits(e.value, sCommSyncedSettings[e.key]!))
      e.key: e.value,
  for (final e in merged.entries) e.key: jsonDecode(e.value),
};

/// Whether [value], from JSON, can be a setting whose default is [example].
/// Never compare their runtimeType: in a browser 1.0 is an int and 1.2 isn't.
bool sCommFits(Object? value, Object example) => switch (example) {
  bool() => value is bool,
  num() => value is num && value.isFinite,
  String() => value is String,
  List() => value is List && value.every((e) => e is String),
  _ => false,
};

/// Web encodes 1.0 as 1, so numbers take the type the setting expects.
Object? sCommCast(Object? value, Object example) => switch (example) {
  double() when value is num => value.toDouble(),
  int() when value is num => value.toInt(),
  List() when value is List => value.cast<String>().toList(),
  _ => value,
};
