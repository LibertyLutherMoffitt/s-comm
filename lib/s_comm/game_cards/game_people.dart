// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:matrix/matrix.dart';

/// Finds the people of a chat among the players of a game.
///
/// Players have the names of their rhysfuller.com accounts. The site gives a
/// hash of the Matrix name each has linked, so it doesn't tell strangers'
/// names. Comparing it with the members here tells the site nothing either.
abstract class GamePeople {
  /// The Matrix names of the players who are in [room], by the names they have
  /// in the game.
  static Map<String, String> namesOf(GameLink link, GameJson json, Room? room) {
    final hashes = json['matrix_hashes'];
    if (room == null || hashes is! GameJson || hashes.isEmpty) return const {};
    final wanted = hashes.values.toSet();
    final byHash = <String, String>{};
    final locals = <String, List<User>>{};
    void check(String name, User user) {
      final hash = _hash(link, name);
      if (wanted.contains(hash)) byHash[hash] ??= user.calcDisplayname();
    }

    final members = room.getParticipants();
    for (final user in members) {
      final id = user.id.toLowerCase().substring(1);
      check(id, user);
      locals.putIfAbsent(id.split(':').first, () => []).add(user);
    }
    // Some have linked only the first part. That says who it is unless two
    // people here share it.
    for (final MapEntry(key: name, value: users) in locals.entries) {
      if (users.length == 1) check(name, users.single);
    }
    return {
      for (final MapEntry(key: player, value: hash) in hashes.entries)
        player: ?byHash[hash],
    };
  }

  static String _hash(GameLink link, String name) => sha256
      .convert(utf8.encode('${link.kind.name}/${link.id}/$name'))
      .toString();
}
