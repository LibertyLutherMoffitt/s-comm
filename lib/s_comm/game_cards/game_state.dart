// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_seats.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';

/// How a game stands, and what you have to do with it.
class GameState {
  final GameJson json;

  /// Which player you are, if that's known.
  final int? you;

  /// Known to be a game between other people.
  final bool notYours;

  const GameState(this.json, {this.you, this.notYours = false});

  /// The games your account isn't in, so they aren't asked for twice each
  /// time. Only for the account they were found with.
  static final _others = <GameLink>{};
  static int? _othersOf;

  /// Asks as you where the game has accounts and you're signed in, and else
  /// as anyone with the link.
  static Future<GameState> load(GameLink link) async {
    if (_othersOf != SiteAccount.changes) {
      _othersOf = SiteAccount.changes;
      _others.clear();
    }
    if (link.kind.needsAccount &&
        link.kind.playsInApp &&
        !_others.contains(link) &&
        await SiteAccount.isSignedIn()) {
      try {
        final json = await SiteAccount.get(link.action('state'));
        return GameState(json, you: seatIn(link.kind, json));
      } on SiteSignInNeeded {
        // Anyone can look.
      } on GameApiException catch (e) {
        if (e.status != 403) rethrow;
        _others.add(link);
      }
    }
    return GameState(
      await GameApi.get(link.state!),
      you: GameSeats.of(link)?.index,
      notYours: _others.contains(link),
    );
  }

  /// Your place in what the site answers to your account.
  static int? seatIn(GameKind kind, GameJson json) {
    final players = kind == GameKind.acquire
        ? json['turn_order'] as List
        : [json['player1'], json['player2']];
    final you = players.indexOf(json['me']);
    return you < 0 ? null : you;
  }
}
