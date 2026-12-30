// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/keys/vim_macros.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('splits keys like iamb', () {
    expect(parseKeys('g<Enter>'), ['g', '<Enter>']);
    expect(parseKeys('<C-C>'), ['<C-c>']);
    expect(parseKeys('<c-c>'), ['<C-c>']);
    expect(parseKeys('<Space>p'), ['<Space>', 'p']);
    expect(parseKeys('=x'), ['=', 'x']);
    expect(parseKeys('"+y\$'), ['"', '+', 'y', '\$']);
    expect(parseKeys('react! 🫪'), ['r', 'e', 'a', 'c', 't', '!', ' ', '🫪']);
  });

  test('a count has a limit, however many digits', () {
    expect(parseVimCount('5'), 5);
    expect(parseVimCount('99999999'), 999);
    expect(parseVimCount('9' * 30), 999);
  });

  test('parses the default macros', () {
    final macros = parseVimMacros(defaultVimMacros);
    expect(macros['g<Enter>'], ':reply<Enter>');
    expect(macros['gr'], ':react ');
    expect(macros['=w'], ':react watermelon<Enter>');
    expect(macros['<Space>Y'], '"+y\$');
    expect(macros.length, greaterThan(30));
  });

  test('every default shortcode resolves', () {
    final macros = parseVimMacros(defaultVimMacros);
    for (final rhs in macros.values) {
      final m = RegExp(r'^:react (\S+)<Enter>$').firstMatch(rhs);
      if (m == null) continue;
      expect(emojiShortcodes[m.group(1)], isNotNull, reason: rhs);
    }
  });
}
