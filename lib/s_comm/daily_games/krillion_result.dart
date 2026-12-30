// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:matrix/matrix.dart';

/// A Krillion result that somebody pasted. Krillion (krillion.io) asks seven
/// questions a day, each worth up to 100 points for a rare answer, and a
/// point dives 10 metres.
///
/// It looks like this:
///
///     Krillion #164 🦐
///     440
///
///     🏮🏮🏮🏮🫧🦑🐟
///
/// Krillion can change that, so this looks for what it needs instead of the
/// exact form, and what it doesn't know stays in [note].
class KrillionResult {
  /// The number of the day's game, as in "Krillion #138".
  final int game;
  final int points;

  /// One emoji for each question, as they were sent, or none.
  final List<String> emojis;

  /// The lines that say something else, to be shown as well.
  final String note;

  const KrillionResult({
    required this.game,
    required this.points,
    required this.emojis,
    required this.note,
  });

  static const questions = 7;
  static const maxPoints = 700;
  static const maxMetres = maxPoints * 10;

  /// What an answer with each emoji is worth, worked out from shared results.
  /// There are others that we haven't seen: 15 points, and no answer.
  static const worth = {'🌟': 100, '🏮': 85, '🦑': 60, '🐟': 30, '🫧': 10};

  int get metres => points * 10;

  /// The points after each question, or none if an emoji is unknown or they
  /// don't add up to the score.
  List<int> get stops {
    final stops = <int>[];
    var sum = 0;
    for (final emoji in emojis) {
      final points = worth[emoji];
      if (points == null) return const [];
      stops.add(sum += points);
    }
    return sum == points ? stops : const [];
  }

  static final _header = RegExp(
    r'\bkrillion\b[^\d\n#]{0,12}#\s?(\d{1,5})\b',
    caseSensitive: false,
  );
  static final _link = RegExp(
    r'(?:https?://\S+|\b(?:www\.)?krillion\.io\S*)',
    caseSensitive: false,
  );
  static final _depth = RegExp(
    r'(?<![\d.,#])(\d{1,2}[,.\s]\d{3}|\d{1,4})\s*'
    r'(?:/\s*7[,.\s]?000\b(?:\s*m\b)?|(?:m|met(?:er|re)s?)\b)',
    caseSensitive: false,
  );
  static final _points = RegExp(
    r'(?<![\d.,#])(\d{1,3})\s*(?:/\s*700\b|(?:pts?|points?)\b)',
    caseSensitive: false,
  );
  static final _bareNumber = RegExp(r'\d+');
  // The analyzer's check doesn't know \p{...} here (see big_emoji.dart).
  static final _emoji = RegExp(
    // ignore: valid_regexps
    r'^\p{Emoji_Presentation}|\uFE0F',
    unicode: true,
  );
  static final _words = RegExp(r'[\p{L}\p{N}]', unicode: true);

  /// The result in a message, or null if there's none.
  static KrillionResult? of(Event event) {
    if (event.redacted ||
        event.type != EventTypes.Message ||
        event.messageType != MessageTypes.Text ||
        // Quick for the messages that have none, which is nearly all.
        !event.body.contains(_header)) {
      return null;
    }
    return parse(event.calcUnlocalizedBody(hideReply: true, hideEdit: true));
  }

  static KrillionResult? parse(String text) {
    // Somebody quoting or writing about it at length isn't sharing a result.
    if (text.length > 1000) return null;
    final header = _header.firstMatch(text);
    if (header == null) return null;

    // Each line, and what's left of it without the parts that are understood.
    final lines = text.split('\n');
    final rest = [
      for (final line in lines)
        line.replaceFirst(_header, ' ').replaceAll(_link, ' '),
    ];
    var emojis = const <String>[];
    for (final (i, line) in rest.indexed) {
      final (found, without) = _splitEmojis(line);
      if (emojis.isEmpty && found.length == questions) emojis = found;
      rest[i] = without;
    }

    int? take(RegExp pattern) {
      for (final (i, line) in rest.indexed) {
        final match = pattern.firstMatch(line);
        if (match == null) continue;
        rest[i] = line.replaceRange(match.start, match.end, ' ');
        return int.parse(match[1]!.replaceAll(RegExp(r'\D'), ''));
      }
      return null;
    }

    final metres = take(_depth);
    var points = take(_points);
    if (points == null && metres != null) points = metres ~/ 10;
    if (points == null && emojis.isNotEmpty) {
      // Beside the emoji, a number by itself can only be the score.
      final numbers = _bareNumber.allMatches(rest.join('\n')).toList();
      if (numbers.length == 1) {
        final number = numbers.single[0]!;
        points = int.tryParse(number);
        final line = rest.indexWhere((line) => line.contains(number));
        rest[line] = rest[line].replaceFirst(number, ' ');
      }
    }
    if (points == null || points > maxPoints) return null;

    return KrillionResult(
      game: int.parse(header[1]!),
      points: points,
      emojis: emojis,
      note: [
        for (final (i, line) in lines.indexed)
          if (rest[i].replaceAll(_label, '').contains(_words)) line.trim(),
      ].join('\n'),
    );
  }

  /// Words that only say what a number is.
  static final _label = RegExp(
    r'\b(?:score|depth|points?|total)\b',
    caseSensitive: false,
  );

  static (List<String>, String) _splitEmojis(String line) {
    final emojis = <String>[];
    final without = StringBuffer();
    for (final character in line.characters) {
      if (_emoji.hasMatch(character)) {
        emojis.add(character);
        without.write(' ');
      } else {
        without.write(character);
      }
    }
    return (emojis, '$without');
  }

  /// Everybody's result in the game of [event], the deepest first, if it's the
  /// newest message about it, or else only its own.
  static List<(Event, KrillionResult)>? inChat(Event event, Timeline timeline) {
    final result = of(event);
    if (result == null) return null;
    // The first one counts for each person, like in the game.
    final everyone = <String, (Event, KrillionResult)>{};
    var newest = true;
    var first = true;
    for (final other in timeline.events) {
      final shown = other.getDisplayEvent(timeline);
      final theirs = of(shown);
      if (theirs == null || theirs.game != result.game) continue;
      if (first) {
        newest =
            shown.eventId == event.eventId || other.eventId == event.eventId;
        first = false;
      }
      everyone[other.senderId] = (shown, theirs);
    }
    if (!newest || everyone.isEmpty) return [(event, result)];
    return everyone.values.toList()
      ..sort((a, b) => b.$2.points.compareTo(a.$2.points));
  }
}
