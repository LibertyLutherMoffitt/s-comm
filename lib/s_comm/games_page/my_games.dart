// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_people.dart';
import 'package:fluffychat/s_comm/game_cards/game_seats.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/game_cards/game_state.dart';
import 'package:fluffychat/s_comm/game_cards/games_in_chat.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

/// One of your games that goes on.
class MyGame {
  final GameLink link;
  final GameSnapshot game;
  final int you;

  /// The chat it was linked in, if this device knows one.
  final Room? room;

  const MyGame({
    required this.link,
    required this.game,
    required this.you,
    this.room,
  });

  bool get yourTurn => game.turn == you;

  String get status => yourTurn ? 'Your turn' : game.status;

  /// The other players' names.
  String get against => [
    for (final (i, player) in game.players.indexed)
      if (i != you) player.name,
  ].join(', ');
}

/// All your rhysfuller.com games that go on, from every chat, and from your
/// account on the site where the game has those.
class MyGames extends ChangeNotifier {
  MyGames._();

  static final instance = MyGames._();

  /// Games that are over, or that you took off the list. There's no need to
  /// ask for them again.
  static const _doneKey = 'top.ws42.scomm.games.done';
  static const _keepDone = 500;

  /// The most games to ask the site about at once.
  static const _most = 30;

  /// Those waiting for you first.
  List<MyGame> games = const [];

  /// Whether the site was asked since s-comm started.
  bool loaded = false;

  /// Some couldn't be loaded, so the list may lack games.
  bool incomplete = false;

  /// Set when the games with accounts need a sign-in.
  SiteSignInNeeded? signIn;

  int get waiting => games.where((game) => game.yourTurn).length;

  static List<String> get _done =>
      AppSettings.store.getStringList(_doneKey) ?? const [];

  static void _setDone(Iterable<GameLink> links) {
    final done = {..._done, for (final link in links) link.name}.toList();
    AppSettings.store.setStringList(
      _doneKey,
      done.sublist(done.length > _keepDone ? done.length - _keepDone : 0),
    );
  }

  /// Takes a game off the list on this device.
  void hide(GameLink link) {
    _setDone([link]);
    games = games.where((game) => game.link != link).toList();
    notifyListeners();
  }

  Future<void>? _refreshing;

  /// Asks the site again. The chats of [clients] give the players their
  /// Matrix names.
  Future<void> refresh(List<Client> clients) =>
      _refreshing ??= _refresh(clients).whenComplete(() => _refreshing = null);

  Future<void> _refresh(List<Client> clients) async {
    var failed = false;
    SiteSignInNeeded? signIn;
    final inChats = GamesInChat.allGoing;
    final found = <GameLink>{...GameSeats.games, ...inChats.keys};

    final signedIn = await SiteAccount.isSignedIn();
    if (!signedIn) signIn = const SiteSignInNeeded(possible: true);
    await Future.wait([
      for (final kind in GameKind.values)
        if (signedIn && kind.needsAccount && kind.playsInApp)
          _mine(kind).then(
            found.addAll,
            onError: (Object e, StackTrace s) {
              Logs().w('Unable to list your games', e, s);
              if (e is SiteSignInNeeded) {
                signIn = e;
              } else {
                failed = true;
              }
            },
          ),
    ]);

    final done = _done.toSet();
    final over = <GameLink>[];
    final results = await Future.wait([
      for (final link
          in found
              .where((link) => link.state != null && !done.contains(link.name))
              .take(_most))
        _ask(link, clients, inChats[link], over).catchError((
          Object e,
          StackTrace s,
        ) {
          Logs().w('Unable to load one of your games', e, s);
          // The site says so in JSON when it's really gone.
          if (e is GameApiException && e.status == 404 && e.json != null) {
            over.add(link);
          } else {
            failed = true;
          }
          // What it knew is better than nothing.
          return games.firstWhereOrNull((game) => game.link == link);
        }),
    ]);
    if (over.isNotEmpty) _setDone(over);
    final all = results.nonNulls.toList();
    games = [
      ...all.where((game) => game.yourTurn),
      ...all.where((game) => !game.yourTurn),
    ];
    this.signIn = signIn;
    incomplete = failed;
    loaded = true;
    notifyListeners();
  }

  /// The games of [kind] your account is in and that go on.
  static Future<List<GameLink>> _mine(GameKind kind) async => [
    for (final game in await SiteAccount.getList(GameLink.mine(kind)))
      if (game['game_id'] case final int id)
        // Acquire has the winner's name, or none, and the others a side.
        if (const {'', 'N', null}.contains(game['winner']) &&
            game['phase'] != 'end')
          GameLink(kind, '$id'),
  ];

  /// How a game stands, or null if it isn't yours or is over.
  static Future<MyGame?> _ask(
    GameLink link,
    List<Client> clients,
    String? roomId,
    List<GameLink> over,
  ) async {
    final state = await GameState.load(link);
    final game = link.kind.parse!(state.json);
    if (game.finished) {
      over.add(link);
      return null;
    }
    final you = state.you;
    if (you == null) return null;
    final room = roomId == null
        ? null
        : clients
              .map((client) => client.getRoomById(RoomId(roomId)))
              .nonNulls
              .firstOrNull;
    return MyGame(
      link: link,
      game: game.named(GamePeople.namesOf(link, state.json, room)),
      you: you,
      room: room,
    );
  }

  @visibleForTesting
  void clear() {
    games = const [];
    loaded = false;
    incomplete = false;
    signIn = null;
  }
}
