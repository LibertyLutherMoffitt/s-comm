// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/bootstrap/view_model/bootstrap_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every special character counts in a new passphrase', () {
    for (final c in r'''!"#$%&'()*+,-./:;<=>?@[\]^_`{|}~ €§'''.split('')) {
      expect('Abc1${c}x'.contains(sCommSpecialCharacter), isTrue, reason: c);
    }
    for (final text in ['Abc123', 'Übergrößé', 'Привет1']) {
      expect(text.contains(sCommSpecialCharacter), isFalse, reason: text);
    }
  });
}
