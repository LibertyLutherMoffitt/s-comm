// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/s_comm_version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  SCommVersion v(String s) => SCommVersion.tryParse(s)!;

  test('parses tags and versions', () {
    expect(v('v0.1.0').toString(), '0.1.0');
    expect(v('0.1.0+1000100').toString(), '0.1.0');
    expect(SCommVersion.tryParse('Web'), isNull);
    expect(SCommVersion.tryParse('v0.1.0-rc1'), isNull);
    expect(SCommVersion.tryParse('v2.12.0-scomm.1'), isNull);
  });

  test('compares numerically', () {
    expect(v('0.10.0') > v('0.9.5'), isTrue);
    expect(v('0.1.1') > v('0.1.0'), isTrue);
    expect(v('1.0.0') > v('0.99.99'), isTrue);
    expect(v('v0.1.0') == v('0.1.0'), isTrue);
    expect(v('0.1') == v('0.1.0'), isTrue);
    expect(v('0.1').hashCode == v('0.1.0').hashCode, isTrue);
    expect(v('0.1.0') > v('0.1.0'), isFalse);
  });
}
