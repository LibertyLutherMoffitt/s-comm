// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/spell/word_list.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Spell checking for the message field on the web and desktop, where the
/// system's own spell checker doesn't reach Flutter's text fields. Works
/// like the user's iamb: Hunspell's English dictionary; capitalised words,
/// words with digits and one-letter words count as right; `za` adds your
/// own words.
///
/// Phones keep their keyboard's spell checker.
abstract class SCommSpell {
  /// Bumped when the dictionary has loaded or a word was added, so the
  /// message field redraws its underlines.
  static final ValueNotifier<int> changes = ValueNotifier(0);

  static SCommWordList? _words;
  static Future<void>? _loading;

  static bool get supported => !PlatformInfos.isMobile;

  static bool get enabled => supported && SCommSettings.spellCheck.value;

  /// The dictionary, or null while it loads.
  static SCommWordList? get _list {
    final words = _words;
    if (words == null && enabled) unawaited(_load());
    return words;
  }

  static Future<void> _load() => _loading ??= () async {
    try {
      final bytes = (await rootBundle.load(
        'assets/s-comm/spell/en.fc.gz',
      )).buffer.asUint8List();
      _words = await compute(SCommWordList.decode, bytes);
      changes.value++;
    } catch (e, s) {
      Logs().w('s-comm: no spell checking', e, s);
    }
  }();

  /// Starts loading the dictionary, so the first underline needn't wait.
  static void warmUp() {
    if (enabled) unawaited(_load());
  }

  static Set<String> get _personal => SCommSettings.spellWords.value.toSet();

  static bool _skip(String word) =>
      word.characters.length < 2 ||
      word.contains(RegExp(r'[0-9]')) ||
      word[0] != word[0].toLowerCase();

  /// Whether [word] is spelled right. Unknown while the dictionary loads,
  /// which counts as right.
  static bool check(String word) {
    if (_skip(word)) return true;
    final list = _list;
    if (list == null) return true;
    final lower = word.toLowerCase();
    if (list.contains(lower) || _personal.contains(lower)) return true;
    // Curly apostrophes as typed on some keyboards.
    final straight = lower.replaceAll('’', "'");
    return straight != lower && list.contains(straight);
  }

  /// Up to nine replacements for [word], closest first, as iamb gives.
  static List<String> suggest(String word) {
    final list = _list;
    if (list == null) return const [];
    final lower = word.toLowerCase();
    final near =
        [
          ...list.near(lower, 3),
          for (final w in _personal)
            if ((w.length - lower.length).abs() <= 3) (_distance(lower, w), w),
        ].where((e) => e.$1 <= 3 && e.$2 != lower).toList()..sort((a, b) {
          // Fewest edits, then the same length as typed, then the same
          // first letter (a typo rarely hits the first one), then shorter.
          final d = a.$1.compareTo(b.$1);
          if (d != 0) return d;
          final l = (a.$2.length - lower.length).abs().compareTo(
            (b.$2.length - lower.length).abs(),
          );
          if (l != 0) return l;
          final f = (a.$2[0] == lower[0] ? 0 : 1).compareTo(
            b.$2[0] == lower[0] ? 0 : 1,
          );
          if (f != 0) return f;
          final n = a.$2.length.compareTo(b.$2.length);
          return n != 0 ? n : a.$2.compareTo(b.$2);
        });
    final seen = <String>{};
    final out = <String>[];
    for (final (_, w) in near) {
      if (seen.add(w)) out.add(_matchCase(word, w));
      if (out.length == 9) break;
    }
    return out;
  }

  static int _distance(String a, String b) {
    var prev = List<int>.generate(b.length + 1, (j) => j);
    for (var i = 1; i <= a.length; i++) {
      final row = List<int>.filled(b.length + 1, i);
      for (var j = 1; j <= b.length; j++) {
        row[j] = [
          prev[j] + 1,
          row[j - 1] + 1,
          prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1),
        ].reduce((x, y) => x < y ? x : y);
      }
      prev = row;
    }
    return prev[b.length];
  }

  /// Keeps a leading capital the word was typed with.
  static String _matchCase(String typed, String word) =>
      typed.isNotEmpty && typed[0] != typed[0].toLowerCase()
      ? word[0].toUpperCase() + word.substring(1)
      : word;

  /// iamb's `za`: adds [word] to your own words.
  static Future<void> addWord(String word) async {
    final lower = word.toLowerCase();
    final words = SCommSettings.spellWords.value;
    if (words.contains(lower)) return;
    await SCommSettings.spellWords.setItem([...words, lower]..sort());
    changes.value++;
  }

  static final _word = RegExp(r"[\p{L}\p{M}'’]+", unicode: true);

  /// Links, @mentions, #rooms, :shortcodes: and `code`, which are not
  /// words to check.
  static final _notProse = RegExp(
    r'(?:https?://|www\.)\S+|[@#!+]\S+|:[\w+-]+:|`[^`]*`?|\S+@\S+\.\S+',
    unicode: true,
  );

  /// The misspelled words in [text], as ranges.
  static List<TextRange> misspellings(String text) {
    if (!enabled || _list == null) return const [];
    final skip = _notProse
        .allMatches(text)
        .map((m) => TextRange(start: m.start, end: m.end))
        .toList();
    final out = <TextRange>[];
    for (final m in _word.allMatches(text)) {
      var start = m.start;
      var end = m.end;
      // Quotes around a word aren't part of it.
      while (start < end && "'’".contains(text[start])) {
        start++;
      }
      while (end > start && "'’".contains(text[end - 1])) {
        end--;
      }
      if (start >= end) continue;
      if (skip.any((r) => start < r.end && end > r.start)) continue;
      // A word glued to digits or underscores (like a username) isn't one.
      if (start > 0 && RegExp(r'[\w]').hasMatch(text[start - 1])) continue;
      if (end < text.length && RegExp(r'[\w]').hasMatch(text[end])) continue;
      if (!check(text.substring(start, end))) {
        out.add(TextRange(start: start, end: end));
      }
    }
    return out;
  }

  /// The word at or just before [offset] in [text], vim's `iw`, as a
  /// range, or null on a space.
  static TextRange? wordAt(String text, int offset) {
    for (final m in _word.allMatches(text)) {
      if (offset >= m.start && offset < m.end) {
        return TextRange(start: m.start, end: m.end);
      }
      if (offset == m.end && offset == text.length) {
        return TextRange(start: m.start, end: m.end);
      }
    }
    return null;
  }
}

/// The message field's controller: underlines misspelled words with a red
/// wave while spell checking is on.
class SCommSpellController extends TextEditingController {
  SCommSpellController() {
    SCommSpell.changes.addListener(notifyListeners);
    SCommSpell.warmUp();
  }

  @override
  void dispose() {
    SCommSpell.changes.removeListener(notifyListeners);
    super.dispose();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    // Leave text being composed by an input method alone.
    final composing = value.composing;
    if (!SCommSpell.enabled ||
        (withComposing && composing.isValid && !composing.isCollapsed)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final bad = SCommSpell.misspellings(text);
    if (bad.isEmpty) return TextSpan(style: style, text: text);
    final wrong = TextStyle(
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.wavy,
      decorationColor: Theme.of(context).colorScheme.error,
    );
    final children = <TextSpan>[];
    var at = 0;
    for (final r in bad) {
      if (r.start > at) {
        children.add(TextSpan(text: text.substring(at, r.start)));
      }
      children.add(
        TextSpan(text: text.substring(r.start, r.end), style: wrong),
      );
      at = r.end;
    }
    if (at < text.length) children.add(TextSpan(text: text.substring(at)));
    return TextSpan(style: style, children: children);
  }
}
