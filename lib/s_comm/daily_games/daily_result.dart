// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/daily_games/daily_game.dart';
import 'package:fluffychat/s_comm/formatting/markdown.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/utils/show_scaffold_dialog.dart';
import 'package:fluffychat/widgets/share_scaffold_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// How somebody did in a daily game, without anything that helps the others:
/// Wordle's colours but no letters, and for Quotes only the number of tries.
class DailyResult {
  final DailyGame game;

  /// The day of the round, like 2026-12-28.
  final String date;
  final bool won;
  final int tries;

  /// Wordle's colours for each guess: g, y or x for every letter.
  final List<String> patterns;

  const DailyResult({
    required this.game,
    required this.date,
    required this.won,
    required this.tries,
    this.patterns = const [],
  });

  static const key = 'top.ws42.scomm.daily_result';

  static final _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static final _pattern = RegExp(r'^[gyx]{5}$');

  static int maxTries(DailyGame game) => switch (game) {
    DailyGame.wordle => 6,
    DailyGame.quotes => 3,
  };

  /// The result of a [round] from the site, or null before it's finished.
  static DailyResult? ofRound(DailyGame game, GameJson round) {
    if (round['completed'] != true || round['skipped'] == true) return null;
    final guesses = round[game == DailyGame.wordle ? 'guesses' : 'attempts'];
    return _checked(
      game: game,
      date: round['date'],
      won: round['won'],
      tries: guesses is List ? guesses.length : null,
      patterns: game == DailyGame.wordle && guesses is List
          ? [
              for (final guess in guesses)
                guess is Map ? guess['pattern'] : null,
            ]
          : const [],
    );
  }

  /// The result in a message, or null if there's none that makes sense.
  static DailyResult? of(Event event) {
    final json = event.redacted ? null : event.content[key];
    if (json is! Map) return null;
    final game = DailyGame.values
        .where((game) => game.name == json['game'])
        .firstOrNull;
    if (game == null) return null;
    return _checked(
      game: game,
      date: json['date'],
      won: json['won'],
      tries: json['tries'],
      patterns: json['patterns'],
    );
  }

  static DailyResult? _checked({
    required DailyGame game,
    required Object? date,
    required Object? won,
    required Object? tries,
    required Object? patterns,
  }) {
    if (date is! String ||
        !_date.hasMatch(date) ||
        won is! bool ||
        tries is! int ||
        tries < 1 ||
        tries > maxTries(game)) {
      return null;
    }
    final colours = [
      if (patterns is List)
        for (final pattern in patterns)
          if (pattern is String && _pattern.hasMatch(pattern)) pattern,
    ];
    if (colours.length != (game == DailyGame.wordle ? tries : 0)) return null;
    return DailyResult(
      game: game,
      date: date,
      won: won,
      tries: tries,
      patterns: colours,
    );
  }

  bool sameRound(DailyResult other) => game == other.game && date == other.date;

  /// Like "4/6", or "X/6" when it wasn't solved.
  String get score => '${won ? tries : 'X'}/${maxTries(game)}';

  /// What other apps show.
  String get text => [
    '${game.title} $date $score',
    if (game == DailyGame.wordle)
      for (final pattern in patterns)
        pattern.replaceAll('g', '🟩').replaceAll('y', '🟨').replaceAll('x', '⬛')
    else
      '${'🟥' * (won ? tries - 1 : tries)}${won ? '🟩' : ''}',
  ].join('\n');

  Map<String, Object?> get content => {
    'msgtype': MessageTypes.Text,
    'body': text,
    'format': 'org.matrix.custom.html',
    'formatted_body': sCommPlainHtml(text),
    'm.mentions': <String, Object?>{},
    key: {
      'game': game.name,
      'date': date,
      'won': won,
      'tries': tries,
      'patterns': patterns,
    },
  };

  /// Sends it, as sealed text without the card if a Go Secure bubble is on.
  Future<void> send(Room room) async {
    final sealed = await GoSecure.of(
      room.client,
    ).seal(room, text, mentions: false, thread: null);
    await room.sendEvent(sealed ?? content);
  }
}

/// A result on its way to a chat.
class DailyResultShareItem extends ShareItem {
  final DailyResult result;

  DailyResultShareItem(this.result);
}

/// Sends the result of a finished round to a chat.
class DailyResultButton extends StatelessWidget {
  final DailyResult result;

  const DailyResultButton(this.result, {super.key});

  @override
  Widget build(BuildContext context) => FilledButton.tonalIcon(
    icon: const Icon(Icons.leaderboard_outlined),
    label: const Text('Compare in a chat'),
    onPressed: () => showScaffoldDialog<void>(
      context: context,
      builder: (context) =>
          ShareScaffoldDialog(items: [DailyResultShareItem(result)]),
    ),
  );
}
