// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/sign_in_storage.dart';
import 'package:fluffychat/s_comm/translation/translation_server_account.dart';

/// Keeps the sign-in on this device, see [SignInStorage].
class DeviceTranslationSessionStore implements TranslationSessionStore {
  const DeviceTranslationSessionStore();

  static const _key = 'top.ws42.scomm.translation.session';

  @override
  Future<String?> read() => SignInStorage.read(_key);

  @override
  Future<void> write(String? value) => SignInStorage.write(_key, value);
}
