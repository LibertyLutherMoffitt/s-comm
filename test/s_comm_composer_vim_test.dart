// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/keys/composer_vim.dart';
import 'package:fluffychat/s_comm/keys/vim_macros.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TextEditingController c;

  /// Text with the cursor at `|`, Escape pressed, then [keys] typed.
  ComposerVimResult run(String text, String keys) {
    final at = text.indexOf('|');
    c = TextEditingController(text: text.replaceFirst('|', ''));
    c.selection = TextSelection.collapsed(offset: at);
    SCommComposerVim.enter(c);
    var result = ComposerVimResult.handled;
    for (final k in parseKeys(keys)) {
      result = SCommComposerVim.feed(k);
    }
    return result;
  }

  /// The text with `|` where the cursor (or the start of the selection) is.
  String shown() =>
      c.text.replaceRange(c.selection.start, c.selection.start, '|');

  tearDown(SCommComposerVim.exit);

  test('Escape steps back onto the last character', () {
    run('hello|', '');
    expect(SCommComposerVim.isNormal, isTrue);
    expect(shown(), 'hell|o');
    expect(c.selection.end, 5, reason: 'a block over the o');
  });

  test('letters never land in the text', () {
    run('abc|', 'zqm');
    expect(c.text, 'abc');
  });

  test('a huge count neither fails nor fills the memory', () {
    run('|ab', 'x${'9' * 30}p');
    expect(c.text, 'b${'a' * 999}');
    run('|ab', 'x99999999p');
    expect(c.text, 'b${'a' * 999}');
  });

  test('word motions', () {
    run('|one two.three  four', '');
    SCommComposerVim.feed('0');
    SCommComposerVim.feed('w');
    expect(shown(), 'one |two.three  four');
    SCommComposerVim.feed('w');
    expect(shown(), 'one two|.three  four');
    SCommComposerVim.feed('W');
    expect(shown(), 'one two.three  |four');
    SCommComposerVim.feed('b');
    expect(shown(), 'one two.|three  four');
    SCommComposerVim.feed('e');
    expect(shown(), 'one two.thre|e  four');
    SCommComposerVim.feed(r'$');
    expect(shown(), 'one two.three  fou|r');
    SCommComposerVim.feed('^');
    expect(shown(), '|one two.three  four');
  });

  test('G and gg with a line number', () {
    run('one\ntwo\nthree|', '1G');
    expect(shown(), '|one\ntwo\nthree');
    SCommComposerVim.feed('G');
    expect(shown(), 'one\ntwo\n|three');
    run('one\ntwo\nthree|', '2G');
    expect(shown(), 'one\n|two\nthree');
    run('one\ntwo\nthree|', '2gg');
    expect(shown(), 'one\n|two\nthree');
    run('one\ntwo\nthree|', '9G');
    expect(shown(), 'one\ntwo\n|three');
    run('one\ntwo\nthree\nfour|', 'ggd2G');
    expect(c.text, 'three\nfour');
    run('one\ntwo\nthree|', 'd1G');
    expect(c.text, '');
  });

  test('dw, cw, x, D', () {
    run('|alpha beta gamma', '0dw');
    expect(c.text, 'beta gamma');
    run('|alpha beta gamma', '0wcwBETA');
    expect(SCommComposerVim.isNormal, isFalse);
    expect(c.text, 'alpha  gamma', reason: 'cw stops at the word end');
    run('|abc', '0x');
    expect(c.text, 'bc');
    run('|abc def', '0wD');
    expect(c.text, 'abc ');
  });

  test('text objects', () {
    run('say "hi there" now|', '0fhdi"');
    expect(c.text, 'say "" now');
    run('f(a, (b), c)|', '0fadi(');
    expect(c.text, 'f()');
    run('one two three|', '0wdaw');
    expect(c.text, 'one three');
    run('one two three|', '0wciwX');
    expect(c.text, 'one  three');
  });

  test('find and repeat', () {
    run('a,b,c,d|', '0f,;');
    expect(shown(), 'a,b|,c,d');
    run('a,b,c,d|', '0dt,');
    expect(c.text, ',b,c,d');
  });

  test('lines: dd, yy p, o, J, j k', () {
    run('one\ntwo\nthree|', 'kdd');
    expect(c.text, 'one\nthree');
    run('one\ntwo|', 'yyp');
    expect(c.text, 'one\ntwo\ntwo');
    run('one|', 'o');
    expect(c.text, 'one\n');
    expect(SCommComposerVim.isNormal, isFalse);
    run('one\n  two|', 'kJ');
    expect(c.text, 'one two');
    run('abc\nxy\nlonger|', 'gg2lj');
    expect(shown(), 'abc\nx|y\nlonger');
  });

  test('undo and redo', () {
    run('hello world|', '0dwdw');
    expect(c.text, '');
    SCommComposerVim.enter(c);
    run('hello world|', '0dwdwu');
    expect(c.text, 'world');
    SCommComposerVim.feed('u');
    expect(c.text, 'hello world');
    SCommComposerVim.feed('<C-r>');
    expect(c.text, 'world');
  });

  test('undo takes back a change with what was typed for it', () {
    for (final (keys, changed) in [
      ('ciw', 'one X three'),
      ('cc', 'X'),
      ('o', 'one two three\nX'),
      ('i', 'one Xtwo three'),
    ]) {
      run('one |two three', 'l$keys');
      c.value = c.value.replaced(c.selection, 'X');
      expect(c.text, changed);
      SCommComposerVim.enter(c);
      SCommComposerVim.feed('u');
      expect(c.text, 'one two three', reason: keys);
      SCommComposerVim.feed('<C-r>');
      expect(c.text, changed, reason: keys);
    }
    // Nothing typed: u takes back the change before.
    run('one two|', '0dwi');
    SCommComposerVim.enter(c);
    SCommComposerVim.feed('u');
    expect(c.text, 'one two');
  });

  test('visual mode', () {
    run('abcdef|', '0lvlld');
    expect(c.text, 'aef');
    run('one\ntwo\nthree|', 'kVkd');
    expect(c.text, 'three');
  });

  test('counts, r, ~', () {
    run('aaaa bbbb|', '03x');
    expect(c.text, 'a bbbb');
    run('abc|', '0rZ');
    expect(c.text, 'Zbc');
    run('abc|', '0~~');
    expect(c.text, 'ABc');
  });

  test('k on the first line leaves for the messages, Enter sends', () {
    expect(run('hi|', 'k'), ComposerVimResult.toMessages);
    expect(run('hi|', '<Enter>'), ComposerVimResult.send);
    expect(run('hi|', '<Esc>'), ComposerVimResult.toMessages);
  });

  test('a cleared field goes back to typing', () {
    run('hi|', '');
    c.text = '';
    expect(SCommComposerVim.isNormal, isFalse);
  });

  test('keys like Tab go to the field', () {
    expect(run('hi|', '<Tab>'), ComposerVimResult.ignored);
    expect(LogicalKeyboardKey.tab, isNotNull);
  });

  test('an empty draft or line has nothing to act on', () {
    for (final keys in ['ci"', 'di"', "da'", 'ya`', r'd$', 'D', 'diw']) {
      run('|', keys);
      expect(c.text, '', reason: keys);
    }
    for (final keys in [r'd$', 'D', 'di"', r'y$']) {
      run('a\n|\nb', keys);
      expect(c.text, 'a\n\nb', reason: keys);
    }
    run('a\n|\nb', r'c$');
    expect(c.text, 'a\n\nb');
    expect(SCommComposerVim.isNormal, isFalse);
    run('one\ntwo|', 'dj');
    expect(c.text, 'one\ntwo', reason: 'no line below');
    run('one\ntwo\nthree|', 'ggdj');
    expect(c.text, 'three');
  });

  test('emojis are one character', () {
    for (final emoji in ['😀', '❤️', '👨‍🚒']) {
      run('a${emoji}b|', '0lrx');
      expect(c.text, 'axb');
      run('a$emoji|', 'rx');
      expect(c.text, 'ax', reason: 'Escape lands on the whole emoji');
      run('a${emoji}b|', '02~');
      expect(c.text, 'A${emoji}b');
      run('a${emoji}b|', '0lx');
      expect(c.text, 'ab');
      run('a${emoji}b|', '03rz');
      expect(c.text, 'zzz');
    }
  });

  test('normal mode belongs to one draft', () async {
    run('hi|', '');
    final other = TextEditingController(text: 'other');
    expect(SCommComposerVim.isNormalFor(c), isTrue);
    expect(SCommComposerVim.isNormalFor(other), isFalse);
    SCommComposerVim.detach(other);
    expect(SCommComposerVim.isNormal, isTrue);
    SCommComposerVim.detach(c);
    c.dispose();
    expect(SCommComposerVim.isNormal, isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(SCommComposerVim.label.value, isNull);
  });

  test('V p replaces whole lines', () {
    run('|new\nold text\nend', '0yiwj0Vp');
    expect(c.text, 'new\nnew\nend');
    run('|one\ntwo\nthree', '0yyjVjp');
    expect(c.text, 'one\none');
  });

  test('reports its edits, so the draft is saved', () {
    run('|some text', '');
    String? edited;
    SCommComposerVim.enter(c, onEdited: (text) => edited = text);
    SCommComposerVim.feed('d');
    expect(edited, null);
    SCommComposerVim.feed('d');
    expect(edited, '');
    SCommComposerVim.feed('u');
    expect(edited, 'some text');
  });
}
