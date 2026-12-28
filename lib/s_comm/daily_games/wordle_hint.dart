// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/daily_games/daily_game.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:material_ui/material_ui.dart';

/// The words today's Wordle can still be. Tapping one returns it.
class WordleHint extends StatefulWidget {
  const WordleHint._();

  static Future<String?> show(BuildContext context) => showDialog<String>(
    context: context,
    builder: (_) => const WordleHint._(),
  );

  @override
  State<WordleHint> createState() => _WordleHintState();
}

class _WordleHintState extends State<WordleHint> {
  final Future<GameJson> _hint = DailyGame.wordleHint();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _hint,
    builder: (context, snapshot) {
      final hint = snapshot.data;
      final error = snapshot.error;
      final words = (hint?['words'] as List?)?.cast<String>() ?? const [];
      final total = hint?['total'] as int? ?? 0;
      return AlertDialog(
        title: Text(
          words.isEmpty
              ? 'Hint'
              : total == 1
              ? '1 word fits'
              : '$total words fit',
        ),
        content: error != null
            ? Text(
                error is GameApiException
                    ? error.message
                    : "Couldn't reach rhysfuller.com",
              )
            : hint == null
            ? const SizedBox(
                height: 48,
                child: Center(child: CircularProgressIndicator()),
              )
            : words.isEmpty
            ? Text(
                'It can be any of $total words. After your first guess you '
                'see here which ones still fit.',
              )
            : SizedBox(
                width: 400,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 12,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final word in words)
                            ActionChip(
                              label: Text(word.toUpperCase()),
                              onPressed: () => Navigator.of(context).pop(word),
                            ),
                        ],
                      ),
                      if (total > words.length)
                        Text('These are the first ${words.length}.'),
                    ],
                  ),
                ),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MaterialLocalizations.of(context).closeButtonLabel),
          ),
        ],
      );
    },
  );
}
