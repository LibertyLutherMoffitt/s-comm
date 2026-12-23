// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/branding.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  test('swaps the name and website, with or without https', () {
    expect(
      brand('FluffyChat: visit fluffychat.im or https://fluffychat.im now'),
      's-comm: visit ${AppConfig.changelogUrl} or '
      '${AppConfig.changelogUrl} now',
    );
  });

  test('leaves the name and link in an invite alone', () {
    expect(
      brandInvite(
        (name, link) => '$name invited you to FluffyChat: $link',
        'FluffyChat fan',
        'https://matrix.to/#/@a:fluffychat.im',
      ),
      'FluffyChat fan invited you to s-comm: '
      'https://matrix.to/#/@a:fluffychat.im',
    );
  });
}
