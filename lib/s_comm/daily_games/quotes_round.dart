// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:material_ui/material_ui.dart';

/// Today's quote, and the people who may have said it.
class QuotesRound extends StatelessWidget {
  final GameJson round;

  /// Takes the number of an option, from 1. Null while the site is busy.
  final void Function(int option)? onGuess;

  const QuotesRound(this.round, {super.key, required this.onGuess});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final attempts = (round['attempts'] as List).cast<int>();
    final options = (round['options'] as List).cast<String>();
    final completed = round['completed'] == true;
    final answer = round['correct_option'] as int?;
    final left = (round['max_attempts'] as int) - attempts.length;
    final onGuess = this.onGuess;
    return ListView(
      children: [
        Card(
          margin: EdgeInsets.zero,
          color: colors.surfaceContainerHigh,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              '“${round['quote']}”',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(
            !completed
                ? 'Who said it? $left ${left == 1 ? 'try' : 'tries'} left'
                : round['won'] == true
                ? 'You got it, for ${round['score']} points. '
                      'A new quote comes tomorrow.'
                : 'It was ${options[answer! - 1]}. '
                      'A new quote comes tomorrow.',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
        ),
        for (final (i, name) in options.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _Option(
              name,
              right: answer == i + 1,
              wrong: attempts.contains(i + 1) && answer != i + 1,
              onTap: completed || onGuess == null || attempts.contains(i + 1)
                  ? null
                  : () => onGuess(i + 1),
            ),
          ),
      ],
    );
  }
}

class _Option extends StatelessWidget {
  final String name;
  final bool right;
  final bool wrong;
  final VoidCallback? onTap;

  const _Option(
    this.name, {
    required this.right,
    required this.wrong,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ink = right
        ? colors.onPrimaryContainer
        : wrong
        ? colors.onSurfaceVariant
        : colors.onSurface;
    return Material(
      color: right ? colors.primaryContainer : colors.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        onTap: onTap,
        title: Text(
          name,
          style: TextStyle(
            color: ink,
            decoration: wrong ? TextDecoration.lineThrough : null,
          ),
        ),
        trailing: right
            ? Icon(Icons.check, color: ink, semanticLabel: 'Right')
            : wrong
            ? Icon(Icons.close, color: ink, semanticLabel: 'Wrong')
            : null,
      ),
    );
  }
}
