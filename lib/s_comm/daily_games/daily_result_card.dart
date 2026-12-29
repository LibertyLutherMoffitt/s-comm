// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/s_comm/daily_games/daily_game.dart';
import 'package:fluffychat/s_comm/daily_games/daily_result.dart';
import 'package:fluffychat/s_comm/daily_games/wordle_round.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Everyone's results in a round of a daily game, from what they sent to the
/// chat. The newest message about a round has them all, the best first, and
/// the ones before it only their own.
class DailyResultCard extends StatelessWidget {
  final DailyResult result;
  final List<(Event, DailyResult)> all;

  const DailyResultCard({super.key, required this.result, required this.all});

  /// The card for [event], if there's a result in it.
  static Widget? cardFor(Event event, Timeline timeline) {
    final result = DailyResult.of(event);
    if (result == null) return null;
    // The first one counts for each person, like in the game.
    final everyone = <String, (Event, DailyResult)>{};
    Event? newest;
    for (final other in timeline.events) {
      final theirs = DailyResult.of(other);
      if (theirs == null || !theirs.sameRound(result)) continue;
      newest ??= other;
      everyone[other.senderId] = (other, theirs);
    }
    final all = newest?.eventId == event.eventId
        ? (everyone.values.toList()
            ..sort((a, b) => _rank(a.$2).compareTo(_rank(b.$2))))
        : [(event, result)];
    return DailyResultCard(result: result, all: all);
  }

  static int _rank(DailyResult result) => result.won ? result.tries : 99;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final date = DateTime.parse(result.date);
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppConfig.borderRadius / 2),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 300),
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  Icon(result.game.icon, size: 20, color: colors.primary),
                  Flexible(
                    child: Text(
                      '${result.game.title}, '
                      '${MaterialLocalizations.of(context).formatShortMonthDay(date)}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 16,
                runSpacing: 12,
                children: [
                  for (final (event, result) in all)
                    _Person(
                      event.senderFromMemoryOrFallback.calcDisplayname(),
                      result,
                    ),
                ],
              ),
              if (result.game.isOn)
                TextButton(
                  onPressed: () => context.go(result.game.route),
                  child: Text('Open ${result.game.title}'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Person extends StatelessWidget {
  final String name;
  final DailyResult result;

  const _Person(this.name, this.result);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 120),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          Text(
            result.score,
            style: theme.textTheme.titleMedium?.copyWith(
              color: colors.onSurface,
            ),
          ),
          if (result.game == DailyGame.wordle)
            WordleColours(result.patterns)
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 1; i <= result.tries; i++)
                  result.won && i == result.tries
                      ? Icon(
                          Icons.check_circle,
                          size: 16,
                          color: colors.primary,
                        )
                      : Icon(
                          Icons.cancel_outlined,
                          size: 16,
                          color: colors.onSurfaceVariant,
                        ),
              ],
            ),
        ],
      ),
    );
  }
}
