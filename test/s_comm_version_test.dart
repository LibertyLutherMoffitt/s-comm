// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/s_comm_version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  SCommVersion v(String s) => SCommVersion.tryParse(s)!;

  test('parses tags and versions', () {
    expect(v('v2.12.0-scomm.3').toString(), '2.12.0-scomm.3');
    expect(v('2.12.0+3582').toString(), '2.12.0');
    expect(SCommVersion.tryParse('Web'), isNull);
    expect(SCommVersion.tryParse('v2.12.0-rc1'), isNull);
  });

  test('compares numerically, then by s-comm release', () {
    expect(v('2.10.0') > v('2.9.5'), isTrue);
    expect(v('2.12.0-scomm.2') > v('2.12.0-scomm.1'), isTrue);
    expect(v('2.12.0-scomm.1') > v('2.12.0'), isTrue);
    expect(v('2.13.0') > v('2.12.0-scomm.9'), isTrue);
    expect(v('v2.12.0-scomm.1') == v('2.12.0-scomm.1'), isTrue);
    expect(v('2.12.0-scomm.1') > v('2.12.0-scomm.1'), isFalse);
  });
}
