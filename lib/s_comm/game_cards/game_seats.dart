// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:matrix/matrix.dart';

/// Your place in a game: which player you are, and the secret that proves it
/// to the site.
class GameSeat {
  final String secret;
  final int index;

  const GameSeat(this.secret, this.index);
}

/// The seats taken from this device. The site has no accounts for these
/// games, only a secret per seat, so a seat can't be played from anywhere
/// else. They stay out of account data, which the homeserver's admins can
/// read.
abstract class GameSeats {
  static const _key = 'top.ws42.scomm.games.seats';
  static const _keep = 200;

  static String _name(GameLink link) => '${link.kind.name}/${link.id}';

  static Map<String, Object?> _all() {
    try {
      final stored = AppSettings.store.getString(_key);
      if (stored != null) return jsonDecode(stored) as Map<String, Object?>;
    } catch (e, s) {
      Logs().w('Unable to read game seats', e, s);
    }
    return {};
  }

  /// The games with a seat, the newest first.
  static List<GameLink> get games =>
      _all().keys.map(GameLink.named).nonNulls.toList().reversed.toList();

  static GameSeat? of(GameLink link) => switch (_all()[_name(link)]) {
    [final String secret, final int index] => GameSeat(secret, index),
    _ => null,
  };

  static Future<void> save(GameLink link, GameSeat seat) async {
    final all = _all()
      ..remove(_name(link))
      ..[_name(link)] = [seat.secret, seat.index];
    while (all.length > _keep) {
      all.remove(all.keys.first);
    }
    await AppSettings.store.setString(_key, jsonEncode(all));
  }
}
