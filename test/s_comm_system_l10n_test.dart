// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/system_l10n.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a language without a translation gets another', (tester) async {
    final platform = tester.platformDispatcher;
    addTearDown(platform.clearLocalesTestValue);

    Future<String> language(List<Locale> locales) async {
      platform.localesTestValue = locales;
      final l10n = await tester.runAsync(sCommSystemL10n);
      return l10n!.localeName;
    }

    expect(await language(const [Locale('de', 'AT')]), 'de');
    expect(await language(const [Locale('is')]), 'en');
    expect(await language(const [Locale('is'), Locale('da')]), 'da');
    // Linux without a language set.
    expect(await language(const [Locale('C')]), 'en');
    expect(await language(const []), 'en');
  });
}
