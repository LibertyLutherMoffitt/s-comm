// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:fluffychat/s_comm/rail_item.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// rhysfuller.com's games with one round a day, the same for everybody.
enum DailyGame {
  wordle(
    'Wordle',
    Icons.grid_on_outlined,
    SCommSettings.wordle,
    'Guess the word of the day in six tries',
    '/wordle/',
  ),
  quotes(
    'Quotes',
    Icons.format_quote_outlined,
    SCommSettings.quotes,
    'Guess who said the quote of the day in three tries',
    '/watermelon/quotes/play/',
  );

  final String title;
  final IconData icon;
  final SCommSetting<bool> setting;
  final String about;
  final String _page;

  const DailyGame(this.title, this.icon, this.setting, this.about, this._page);

  static final _site = Uri.parse('https://rhysfuller.com/');

  /// Whether to offer it. The web version can't sign in to rhysfuller.com, so
  /// it never does.
  bool get isOn => !kIsWeb && setting.value;

  /// Its address in the app.
  String get route => '/rooms/$name';

  /// Its page on the site.
  Uri get page => _site.resolve(_page);

  Uri get _api => _site.resolve('/api/play/$name/');

  /// Today's round, as you.
  Future<GameJson> load() => SiteAccount.get(_api);

  /// Every word that still fits your guesses, as the site's Wordle solver
  /// would list them.
  static Future<GameJson> wordleHint() =>
      SiteAccount.get(wordle._api.resolve('hint/'));

  /// Guesses in the round of [date], and returns the round again.
  Future<GameJson> guess(String date, Object guess) =>
      SiteAccount.post(_api, {'date': date, 'guess': guess});
}

/// The daily games that are on, in the rail with the spaces.
class SCommDailyRailItems extends StatelessWidget {
  const SCommDailyRailItems({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: SCommSettings.changes,
    builder: (context, _, _) => Column(
      children: [
        for (final game in DailyGame.values)
          if (game.isOn)
            SCommRailItem(path: game.route, title: game.title, icon: game.icon),
      ],
    ),
  );
}

/// Turns the daily games on, in the chat settings.
class SCommDailySettings extends StatelessWidget {
  const SCommDailySettings({super.key});

  @override
  Widget build(BuildContext context) => kIsWeb
      ? const SizedBox.shrink()
      : Column(
          children: [
            for (final game in DailyGame.values)
              SCommSwitchListTile(
                setting: game.setting,
                title: game.title,
                subtitle:
                    '${game.about}, with your rhysfuller.com account. Open it '
                    'from the menu behind your profile picture, or beside '
                    'your spaces.',
              ),
          ],
        );
}
