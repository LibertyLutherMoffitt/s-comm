// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where s-comm keeps its sign-ins: in the system's secure storage where the
/// app uses that (like the Matrix session backup), and in the app's settings
/// elsewhere. That includes a Linux desktop without a keyring (no Secret
/// Service such as GNOME Keyring or KWallet), as a bare NixOS has it.
abstract class SignInStorage {
  static bool get _secure =>
      PlatformInfos.isMobile ||
      (PlatformInfos.isLinux && PlatformInfos.canUseSecureStorage);

  /// Whether flutter_secure_storage_linux failed to reach any keyring at all.
  /// Other errors come from a keyring that is there, and what belongs in it
  /// mustn't end up in the settings because it's locked or you closed its
  /// password prompt.
  static bool _keyringMissing(PlatformException e) =>
      PlatformInfos.isLinux &&
      (e.message?.startsWith('secret_service_get_sync') ?? false);

  static Future<String?> read(String key) async {
    // The settings first: they only have it if the keyring was missing when it
    // was last written, so anything in the keyring is older.
    final preferences = await SharedPreferences.getInstance();
    final value = preferences.getString(key);
    if (value != null || !_secure) return value;
    try {
      return await const FlutterSecureStorage().read(key: key);
    } on PlatformException catch (e) {
      if (!_keyringMissing(e)) rethrow;
      return null;
    }
  }

  /// Writing null deletes it.
  static Future<void> write(String key, String? value) async {
    final preferences = await SharedPreferences.getInstance();
    if (_secure) {
      try {
        await const FlutterSecureStorage().write(key: key, value: value);
        await preferences.remove(key);
        return;
      } on PlatformException catch (e, s) {
        if (!_keyringMissing(e)) rethrow;
        Logs().w('No keyring, so using the app settings for $key', e, s);
      }
    }
    if (value == null) {
      await preferences.remove(key);
    } else {
      await preferences.setString(key, value);
    }
  }
}
