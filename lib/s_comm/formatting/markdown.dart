// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/s_comm/formatting/timestamps.dart';
// The SDK's own Markdown isn't exported.
// ignore: implementation_imports
import 'package:matrix/src/utils/markdown.dart' as sdk;

// Unicode's noncharacters, which nobody types. They stand for something the
// SDK would misread, until it's done.
const _lessThan = '\uFDD0';
const _blank = '\uFDD1';
const _dollar = '\uFDD2';

final _fence = RegExp(r'^[\s>]*(`{3,}|~{3,})(.*)$');

/// How a formula on lines of its own starts, and how it then ends. LaTeX
/// itself, and what's copied from chatbots, has the second one.
const _mathsMarks = {r'$$': r'$$', r'\[': r'\]'};

/// A formula in `\( \)`, or in `\[ \]` or double dollars although there's more
/// on its line. Or an escaped character or inline code, which stay as they are.
final _inlineMaths = RegExp(
  r'\\\(([^$]+?)\\\)|\\\[([^$]+?)\\\](?!\()|\$\$([^$]+)\$\$|'
  r'\\.|(`+)[^`](?:.*?[^`])?\4(?!`)',
);

/// A dollar that would start a formula ending right before a digit, like in
/// "$5/$6". That's money.
final _money = RegExp(r'\$(?=[^\s$](?:[^$]*[^\s$])?\$\d)');

/// A spoiler with spaces inside its bars, like `|| this ||`, which the SDK
/// only takes without them. Or an escaped character or inline code, which
/// stay as they are.
final _spacedSpoiler = RegExp(
  r'\\.|(`+)[^`](?:.*?[^`])?\1(?!`)|\|\|[ \t]*([^\s|](?:.*?[^\s|])?)[ \t]*\|\|',
);

/// The SDK's Markdown, without its mistakes: `<` and blank lines in code,
/// line breaks after two spaces or a backslash, and formulas over several
/// lines, with text after them, or that are really prices. It also takes
/// formulas in `\( \)` and `\[ \]`, and spoilers like `|| this ||`.
String sCommMarkdown(
  String text, {
  Map<String, Map<String, String>> Function()? getEmotePacks,
  String? Function(String)? getMention,
  bool convertLinebreaks = true,
  bool enableLatex = true,
}) => SCommTimestamps.mark(
  sdk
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
      .replaceAll(_dollar, r'$'),
);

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
    final open = maths && !line.startsWith('    ')
        ? _mathsMarks.keys.where(line.trimLeft().startsWith).firstOrNull
        : null;
    if (open != null) {
      final close = _mathsMarks[open]!;
      final start = line.trimLeft().substring(2);
      final end = start.indexOf(close);
      if (end < 0) {
        final last = lines.indexWhere(
          (line) => line.trimRight().endsWith(close),
          i + 1,
        );
        if (last > 0) {
          // On one line, as the SDK would drop the line breaks in it.
          final lastLine = lines[last].trimRight();
          final formula = [
            start,
            ...lines.sublist(i + 1, last),
            lastLine.substring(0, lastLine.length - 2),
          ].map((line) => line.trim()).join(' ').trim();
          if (formula.isNotEmpty) {
            prepared.add('\$\$$formula\$\$');
            i = last;
            continue;
          }
        }
        if (open == r'$$') {
          // It never ends, and would take the rest of the message with it.
          prepared.add(line.replaceFirst(open, '$_dollar$_dollar'));
          continue;
        }
      } else {
        final formula = start.substring(0, end).trim();
        if (formula.isNotEmpty && start.substring(end + 2).trim().isEmpty) {
          prepared.add('\$\$$formula\$\$');
          continue;
        }
      }
    }
    // Every line break counts, so two spaces before it mean nothing.
    var trimmed = line.replaceFirst(RegExp(r' {2,}$'), '');
    if (!trimmed.startsWith('    ')) {
      trimmed = trimmed.replaceAllMapped(
        _spacedSpoiler,
        (match) => match[2] == null ? match[0]! : '||${match[2]}||',
      );
    }
    prepared.add(
      !maths
          ? trimmed
          : trimmed
                .replaceAllMapped(_inlineMaths, (match) {
                  final formula = (match[1] ?? match[2] ?? match[3])?.trim();
                  return formula == null || formula.isEmpty
                      ? match[0]!
                      // So that a digit after it doesn't make it money.
                      : '\$$formula\$$_blank';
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
