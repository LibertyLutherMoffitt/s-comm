// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:io';

import 'package:fluffychat/s_comm/text_direction.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a message is laid out by its first letter', () {
    expect(sCommTextDirection('Lunch where?'), TextDirection.ltr);
    expect(sCommTextDirection('@Alice ping'), TextDirection.ltr);
    expect(sCommTextDirection('3. שלום world!'), TextDirection.rtl);
    expect(sCommTextDirection('مرحبا?'), TextDirection.rtl);
    expect(sCommTextDirection('Привет'), TextDirection.ltr);
    expect(sCommTextDirection('123 👍'), isNull);
  });

  testWidgets('markup is no text', (tester) async {
    late TextDirection direction;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SCommTextDirection(
          html: '<mx-reply>Hi</mx-reply><b>&lt;שלום&gt;</b>',
          child: Builder(
            builder: (context) {
              direction = Directionality.of(context);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    expect(direction, TextDirection.rtl);
  });

  test('no translation has a # for the number, which Flutter leaves as is', () {
    for (final file in Directory('lib/l10n').listSync().whereType<File>()) {
      if (!file.path.endsWith('.arb')) continue;
      final strings = jsonDecode(file.readAsStringSync()) as Map;
      for (final MapEntry(:key, :value) in strings.entries) {
        if (value is! String || !value.contains(', plural,')) continue;
        expect(value, isNot(contains('#')), reason: '${file.path}: $key');
      }
    }
  });
}
