// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/settings_sync.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const key = 'theme_mode';

  test('after signing in the account wins, this device fills gaps', () {
    expect(mergeSyncedSettings({key: 'a'}, {key: 'b'}, null), {key: 'b'});
    expect(mergeSyncedSettings({key: 'a'}, {}, null), {key: 'a'});
  });

  test('later the side that changed wins', () {
    const base = {key: 'old'};
    expect(mergeSyncedSettings({key: 'new'}, base, base), {
      key: 'new',
    }, reason: 'changed here, maybe offline or just before closing the app');
    expect(mergeSyncedSettings(base, {key: 'new'}, base), {key: 'new'});
    expect(mergeSyncedSettings({}, base, base), isEmpty, reason: 'reset here');
    expect(mergeSyncedSettings({key: 'here'}, {key: 'there'}, base), {
      key: 'there',
    });
  });

  test('a value this version cannot read is not a reset', () {
    const base = {'primary_color': '1'};
    final remote = readSyncedSettings({
      'primary_color': 'from the future',
      key: 'dark',
      'unknown': true,
    }, unreadable: base);
    expect(remote, {...base, key: '"dark"'});
    expect(mergeSyncedSettings(base, remote, base), remote);
  });

  test('numbers fit whatever type they come in', () {
    // In a browser 1.0 is an int, and 1.2 isn't.
    for (final value in [1, 1.0, 1.2]) {
      expect(sCommFits(value, 1.0), isTrue);
      expect(sCommCast(value, 1.0), value);
    }
    expect(sCommFits('1', 1.0), isFalse);
    expect(sCommFits(null, 1.0), isFalse);
    expect(sCommFits(double.infinity, 1), isFalse);
  });

  test('an upload keeps settings only a newer version knows', () {
    expect(
      settingsToUpload(
        {key: '"dark"'},
        {'from.the.future': 1, key: 'light', 'primary_color': 'unreadable'},
      ),
      {key: 'dark', 'from.the.future': 1, 'primary_color': 'unreadable'},
    );
    expect(settingsToUpload({}, {key: 'light'}), isEmpty, reason: 'reset');
  });
}
