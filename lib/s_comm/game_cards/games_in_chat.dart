// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:matrix/matrix.dart';

/// The games linked in one chat, remembered on this device so they're still
/// known once their messages have scrolled away. They stay out of account
/// data, which the homeserver's admins can read.
class GamesInChat {
  final RoomId roomId;

  /// Messages already looked at.
  final _seen = <EventId>{};

  GamesInChat(this.roomId);

  static const _key = 'top.ws42.scomm.games.in_chats';

  /// Of these, the newest per chat are followed.
  static const _follow = 5;
  static const _keep = 20;
  static const _keepChats = 100;

  /// Older links are most likely to games nobody finished.
  static const _maxAge = Duration(days: 30);

  static Map<String, Object?> _all() {
    try {
      final stored = AppSettings.store.getString(_key);
      if (stored != null) return jsonDecode(stored) as Map<String, Object?>;
    } catch (e, s) {
      Logs().w('Unable to read the games in chats', e, s);
    }
    return {};
  }

  /// Each game's `kind/id`, oldest first, and whether it's over (or hidden).
  Map<String, Object?> _games(Map<String, Object?> all) =>
      switch (all['$roomId']) {
        final Map<String, Object?> games => {...games},
        _ => {},
      };

  void _save(Map<String, Object?> all, Map<String, Object?> games) {
    while (games.length > _keep) {
      games.remove(games.keys.first);
    }
    // The chat goes last, as the one used most recently.
    all
      ..remove('$roomId')
      ..['$roomId'] = games;
    while (all.length > _keepChats) {
      all.remove(all.keys.first);
    }
    AppSettings.store.setString(_key, jsonEncode(all));
  }

  static String _name(GameLink link) => '${link.kind.name}/${link.id}';

  /// The newest games that go on, as far as is known, newest first.
  List<GameLink> get going => [
    for (final MapEntry(:key, value: over) in _games(_all()).entries)
      if (over == false)
        if (key.split('/') case [final kind, final id])
          if (GameKind.values.asNameMap()[kind] case final kind?)
            GameLink(kind, id),
  ].reversed.take(_follow).toList();

  /// The games that go on in all chats, and the chat each is in.
  static Map<GameLink, String> get allGoing => {
    for (final MapEntry(key: room, value: games) in _all().entries)
      if (games is Map<String, Object?>)
        for (final MapEntry(:key, value: over) in games.entries)
          if (over == false) ?GameLink.named(key): room,
  };

  /// Remembers the games linked in [events], which come newest first. Returns
  /// whether there were new ones.
  bool look(List<Event> events) {
    final found = <GameLink>[];
    for (final event in events.reversed) {
      // One that can't be read yet may be later.
      if (event.type != EventTypes.Message || event.redacted) continue;
      if (!_seen.add(event.eventId)) continue;
      if (DateTime.now().difference(event.originServerTs) > _maxAge) continue;
      found.addAll(
        GameLink.findAll(event.body).where((link) => link.state != null),
      );
    }
    if (found.isEmpty) return false;
    final all = _all();
    final games = _games(all);
    final before = games.length;
    for (final link in found) {
      games.putIfAbsent(_name(link), () => false);
    }
    if (games.length == before) return false;
    _save(all, games);
    return true;
  }

  /// Stops following a game: it's over, gone, or hidden.
  void over(GameLink link) {
    final all = _all();
    final games = _games(all);
    if (games[_name(link)] != false) return;
    games[_name(link)] = true;
    _save(all, games);
  }
}
