// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:io';

import 'package:fluffychat/l10n/l10n_en.dart';
import 'package:fluffychat/s_comm/keyring_guard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('keyring_guard'));
  tearDown(() => temp.deleteSync(recursive: true));

  void write(String name, List<int> bytes) =>
      File('${temp.path}/$name').writeAsBytesSync(bytes);

  test('finds only an encrypted database', () {
    expect(
      SCommKeyringGuard.encryptedDatabase(Directory('${temp.path}/none')),
      null,
    );
    write('plain.sqlite', ascii.encode('SQLite format 3\u0000 and more'));
    write('empty.sqlite', []);
    write('settings.json', List.filled(32, 7));
    expect(SCommKeyringGuard.encryptedDatabase(temp), null);

    write('account.sqlite', List.filled(32, 7));
    expect(
      SCommKeyringGuard.encryptedDatabase(temp)?.path,
      '${temp.path}/account.sqlite',
    );
  });

  testWidgets('the page says what is wrong and tries again', (tester) async {
    var tries = 0;
    await tester.pumpWidget(
      SCommKeyringPage(
        l10n: L10nEn(),
        error: 'no keyring',
        path: '/data/account.sqlite',
        onTryAgain: () => tries++,
      ),
    );
    expect(find.text('no keyring'), findsOneWidget);
    expect(find.textContaining('/data/account.sqlite'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    expect(tries, 1);
  });
}
