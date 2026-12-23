// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';

import 'package:fluffychat/s_comm/spell/word_list.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final words = SCommWordList.decode(
    File('assets/s-comm/spell/en.fc.gz').readAsBytesSync(),
  );

  test('the English list knows its words', () {
    expect(words.length, greaterThan(100000));
    for (final w in ['hello', 'world', "don't", 'running', 'zebra', 'a']) {
      expect(words.contains(w), true, reason: w);
    }
    for (final w in ['helo', 'wrold', 'recieve', 'zzzq']) {
      expect(words.contains(w), false, reason: w);
    }
  });

  test('suggestions come closest first, swaps count as one', () {
    List<String> near(String w) {
      final out = words.near(w, 3)
        ..sort((a, b) {
          final d = a.$1.compareTo(b.$1);
          return d != 0 ? d : a.$2.length.compareTo(b.$2.length);
        });
      return [for (final (_, s) in out) s];
    }

    final watch = Stopwatch()..start();
    expect(near('recieve').take(3), contains('receive'));
    expect(words.near('teh', 1), contains((1, 'the')));
    expect(near('wrold').take(5), contains('world'));
    // ignore: avoid_print
    print('three lookups: ${watch.elapsedMilliseconds} ms');
  });
}
