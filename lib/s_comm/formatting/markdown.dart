// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

// The SDK's own Markdown isn't exported.
// ignore: implementation_imports
import 'package:matrix/src/utils/markdown.dart' as sdk;

// Unicode's noncharacters, which nobody types. They stand for something the
// SDK would misread, until it's done.
const _lessThan = '\uFDD0';
const _blank = '\uFDD1';
const _dollar = '\uFDD2';

final _fence = RegExp(r'^[\s>]*(`{3,}|~{3,})(.*)$');
final _mathsStart = RegExp(r'^ {0,3}\$\$');
final _mathsEnd = RegExp(r'\$\$\s*$');

/// An escaped character or inline code, which stay as they are, or a formula
/// between double dollars.
final _inlineMaths = RegExp(r'\\.|(`+)[^`](?:.*?[^`])?\1(?!`)|\$\$([^$]+)\$\$');

/// A dollar that would start a formula ending right before a digit, like in
/// "$5/$6". That's money.
final _money = RegExp(r'\$(?=[^\s$](?:[^$]*[^\s$])?\$\d)');

/// The SDK's Markdown, without its mistakes: `<` and blank lines in code,
/// line breaks after two spaces or a backslash, and formulas over several
/// lines, with text after them, or that are really prices.
String sCommMarkdown(
  String text, {
  Map<String, Map<String, String>> Function()? getEmotePacks,
  String? Function(String)? getMention,
  bool convertLinebreaks = true,
  bool enableLatex = true,
}) => sdk
    .markdown(
      _prepare(text.replaceAll('<', _lessThan), maths: enableLatex),
      getEmotePacks: getEmotePacks,
      getMention: getMention,
      convertLinebreaks: convertLinebreaks,
      enableLatex: enableLatex,
    )
    .replaceAll('<br /><br/>', '<br/>')
    .replaceAll(_lessThan, '&lt;')
    .replaceAll(_blank, '')
    .replaceAll(_dollar, r'$');

String _prepare(String text, {required bool maths}) {
  final lines = text.split('\n');
  final prepared = <String>[];
  String? fence;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final mark = _fence.firstMatch(line);
    if (fence != null) {
      // The SDK would put a <br/> in place of several blank lines.
      prepared.add(line.isEmpty ? _blank : line);
      if (mark != null &&
          mark[1]!.startsWith(fence) &&
          mark[2]!.trim().isEmpty) {
        fence = null;
      }
      continue;
    }
    if (mark != null && !(mark[1]!.startsWith('`') && mark[2]!.contains('`'))) {
      fence = mark[1];
      prepared.add(line);
      continue;
    }
    if (maths && _mathsStart.hasMatch(line)) {
      final start = line.trimLeft().substring(2);
      final end = start.indexOf(r'$$');
      if (end < 0) {
        final last = lines.indexWhere(_mathsEnd.hasMatch, i + 1);
        if (last > 0) {
          // On one line, as the SDK would drop the line breaks in it.
          final formula = [
            start,
            ...lines.sublist(i + 1, last),
            lines[last].replaceFirst(_mathsEnd, ''),
          ].map((line) => line.trim()).join(' ').trim();
          if (formula.isNotEmpty) {
            prepared.add('\$\$$formula\$\$');
            i = last;
            continue;
          }
        }
        // It never ends, and would take the rest of the message with it.
        prepared.add(line.replaceFirst(r'$$', '$_dollar$_dollar'));
        continue;
      }
      if (start.substring(0, end).trim().isNotEmpty &&
          start.substring(end + 2).trim().isEmpty) {
        prepared.add(line);
        continue;
      }
    }
    // Every line break counts, so two spaces before it mean nothing.
    final trimmed = line.replaceFirst(RegExp(r' {2,}$'), '');
    prepared.add(
      !maths
          ? trimmed
          : trimmed
                .replaceAllMapped(_inlineMaths, (match) {
                  final formula = match[2]?.trim();
                  return formula == null || formula.isEmpty
                      ? match[0]!
                      : '\$$formula\$';
                })
                .replaceAll(_money, _dollar),
    );
  }
  return prepared.join('\n');
}

/// Text without any formatting as HTML, which keeps its line breaks.
String sCommPlainHtml(String text) => const HtmlEscape(
  HtmlEscapeMode.element,
).convert(text).replaceAll(RegExp(r'\r\n?|\n'), '<br>');
