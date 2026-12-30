// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/s_comm/formatting/language_words.dart';
import 'package:highlight/highlight.dart' show highlight;

/// [code] as HTML with a span around everything that has a colour in
/// atomOneDarkTheme. Knows our own languages next to the package's.
String sCommHighlight(String code, String language) {
  language = language.toLowerCase();
  if (language == 'domain') return _domainHtml(code);
  final own = _languages[language];
  return own == null
      ? highlight.parse(code, language: language).toHtml()
      : own.toHtml(code);
}

/// Colours for a language, by the first rule that matches. The package's own
/// grammars can't look at what's around a word, which these languages need.
class _Language {
  final List<String> _colors;
  final RegExp _rules;

  /// [rules] have a colour each, and no groups of their own.
  _Language(List<(String, String)> rules)
    : _colors = [for (final (color, _) in rules) color],
      _rules = RegExp(
        [for (final (_, rule) in rules) '($rule)'].join('|'),
        multiLine: true,
      );

  String toHtml(String code) {
    final html = StringBuffer();
    var end = 0;
    for (final match in _rules.allMatches(code)) {
      html.write(_escape(code.substring(end, match.start)));
      end = match.end;
      for (final (i, color) in _colors.indexed) {
        if (match[i + 1] == null) continue;
        html.write('<span class="hljs-$color">${_escape(match[0]!)}</span>');
        break;
      }
    }
    html.write(_escape(code.substring(end)));
    return html.toString();
  }
}

String _escape(String text) =>
    const HtmlEscape(HtmlEscapeMode.element).convert(text);

String _words(String words) => '\\b(?:${words.replaceAll(' ', '|')})\\b';

const _string = r'"(?:\\.|[^"\\\n])*"?';
const _number = r'\b\d[\d_]*(?:\.\d+)?\b';

final _languages = {'crust': _crust, 'weave': _weave};

final _crust = _Language([
  ('comment', r'//.*$'),
  ('string', _string),
  ('number', _number),
  ('title', r'(?<=\brecipe\s+)[A-Za-z_]\w*'),
  (
    'keyword',
    _words(
      'recipe toppings order combo special knead bake serve burnt flip in '
      'delivery with or hold',
    ),
  ),
  ('literal', _words('stuffed thin nobox')),
  ('built_in', '${_words(crustBuiltins)}(?=\\s*\\()'),
]);

final _weave = _Language([
  ('comment', r'#.*$'),
  ('string', _string),
  ('string', r"'(?:\\.|[^'\\\n])'"),
  // What a line defines: its signature, or its name and parameters.
  ('title', r'^[a-z_]\w*(?=\s*::)'),
  (
    'title',
    r'^[a-z_]\w*(?=(?:[^#"\n]|"(?:\\.|[^"\\\n])*")*?(?<!\w)(?:is|=)(?!\w))',
  ),
  ('title', r'(?<=\b(?:weave|channel)\s+)[a-z_]\w*'),
  ('number', _number),
  (
    'keyword',
    _words(
      'remember channel glimpse inplace weave where daes into ward '
      'is as else failing gives through',
    ),
  ),
  ('variable', _words('Source former latter fore that this aft mid _')),
  ('literal', _words('Shadow Light Gentled Stilled Woven Held knot')),
  ('type', r'\b[A-Z]\w*'),
  ('built_in', _words(weaveVerbs)),
  ('keyword', r'->|::|\.\.|[|=]'),
]);

final _domain = _Language([
  ('comment', r'(?:#|\b[Tt]echnically\b).*$'),
  (
    'keyword',
    r'^[ \t]*(?:Reverse Cursed Technique|Inherited Technique|'
        'Maximum Technique|Channeled Energy|Cursed Technique|Domain Expansion|'
        'Cursed Energy|Cursed Object|Innate Domain|Simple Domain|Binding Vow|'
        'Cursed Tool|Incarnate|Shikigami|Channel|Reveal|Part|Consider|Lineage|'
        'Trait|Heirloom|Innate Technique|Hereditary Technique|Order By|Curtain)'
        r'\b(?:[ \t]*:)?',
  ),
  ('attr', r'^[ \t]+[A-Za-z_]\w*(?=:(?!=))'),
  ('string', _string),
  ('number', _number),
  ('variable', r'\b[A-Za-z_]\w*(?=[ \t]*:=|[ \t]+(?:As|Of)\b)'),
  ('literal', _words('Ascending Descending stdin stdout')),
  ('title', '\\b(?:$domainOperations)\\b'),
  ('built_in', '${_words(domainBuiltins)}(?=\\s*\\()'),
  ('type', _words('Int Text Float Bool List Tuple Record Map Set Grid Sparse')),
  (
    'keyword',
    _words('and or not if then else also by from to with into of As Of'),
  ),
  ('keyword', '->|:='),
  // Other words of a statement, and the names of your own operations.
  ('title', r'\b[A-Z][a-z]+\b'),
]);

/// A statement whose body, everything indented under it, is in another
/// language.
final _foreign = RegExp(
  r'^([ \t]*)[A-Z][A-Za-z ]*:[ \t]*(Python|Go|cRust|Weave|rask)\b'
  r'[ \t]*(?::.*)?\n((?:(?:\1[ \t]+\S.*|[ \t]*)(?:\n|$(?![\s\S])))+)',
  multiLine: true,
);

String _domainHtml(String code) {
  final html = StringBuffer();
  var end = 0;
  for (final match in _foreign.allMatches(code)) {
    final body = match.end - match[3]!.length;
    html.write(_domain.toHtml(code.substring(end, body)));
    html.write(sCommHighlight(match[3]!, match[2]!));
    end = match.end;
  }
  html.write(_domain.toHtml(code.substring(end)));
  return html.toString();
}
