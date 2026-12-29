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
    expect(SCommVersion.tryParse('v0.2.1-unstable'), isNull);
    expect(SCommVersion.tryParse('preview-pr-25'), isNull);
    expect(v('v0.2.1-unstable.3').toString(), '0.2.1-unstable.3');
    expect(v('v0.2.1-unstable.3').isUnstable, isTrue);
    expect(v('0.2.1-unstable.3+100020103').unstable, 3);
    expect(v('v0.2.1').isUnstable, isFalse);
  });

  test('an unstable build comes before its release', () {
    expect(v('0.2.1-unstable.1') > v('0.2.0'), isTrue);
    expect(v('0.2.1-unstable.10') > v('0.2.1-unstable.9'), isTrue);
    expect(v('0.2.1') > v('0.2.1-unstable.98'), isTrue);
    expect(v('0.2.2-unstable.1') > v('0.2.1'), isTrue);
    expect(v('0.3.0') > v('0.2.1-unstable.4'), isTrue);
    expect(v('0.2.1-unstable.2') == v('0.2.1-unstable.2'), isTrue);
    expect(v('0.2.1-unstable.2') == v('0.2.1'), isFalse);
    expect(
      v('0.2.1-unstable.2').hashCode == v('0.2.1.0-unstable.2').hashCode,
      isTrue,
    );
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
