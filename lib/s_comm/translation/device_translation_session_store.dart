// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/translation/translation_server_account.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the sign-in in the system's secure storage where the app uses that
/// (like the Matrix session backup), and in the app's settings elsewhere.
class DeviceTranslationSessionStore implements TranslationSessionStore {
  const DeviceTranslationSessionStore();

  static const _key = 'top.ws42.scomm.translation.session';

  static bool get _secure =>
      PlatformInfos.isMobile ||
      (PlatformInfos.isLinux && PlatformInfos.canUseSecureStorage);

  @override
  Future<String?> read() async => _secure
      ? const FlutterSecureStorage().read(key: _key)
      : (await SharedPreferences.getInstance()).getString(_key);

  @override
  Future<void> write(String? value) async {
    if (_secure) {
      // Writing null deletes it.
      await const FlutterSecureStorage().write(key: _key, value: value);
      return;
    }
    final preferences = await SharedPreferences.getInstance();
    if (value == null) {
      await preferences.remove(_key);
    } else {
      await preferences.setString(_key, value);
    }
  }
}
