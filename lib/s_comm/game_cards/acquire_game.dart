// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_opponents.dart';
import 'package:fluffychat/s_comm/game_cards/game_people.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/game_cards/live_game.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:matrix/matrix.dart';

/// What placing a tile would do.
enum TileEffect {
  isolated('Joins nothing yet'),
  extend('Extends a chain'),
  found('Founds a chain'),
  merge('Merges chains'),
  unplayable("Can't be played");

  const TileEffect(this.description);

  final String description;
}

class AcquireChain {
  final String name;
  final int size;
  final int price;
  final bool safe;

  /// Shares the bank still has, and the ones you have.
  final int left;
  final int yours;

  const AcquireChain({
    required this.name,
    required this.size,
    required this.price,
    required this.safe,
    required this.left,
    required this.yours,
  });

  int get color => chainColors[name] ?? 0xFF666666;
}

/// Your decision about the shares of a chain that's being taken over.
class AcquireMerger {
  final AcquireChain gone;
  final AcquireChain survivor;

  const AcquireMerger(this.gone, this.survivor);

  /// Two shares of the chain that goes make one of the survivor, while the
  /// bank has any.
  int maxTrade(int sell) {
    final trade = min(gone.yours - sell, survivor.left * 2);
    return trade - trade % 2;
  }
}

/// A game of Acquire as the site shows it to you.
class AcquireState {
  final GameJson _json;
  final GameSnapshot game;

  /// The Matrix names of the players in this chat, by their names here.
  final Map<String, String> names;

  AcquireState(this._json, {this.names = const {}})
    : game = parseAcquire(_json);

  String nameOf(GamePlayer player) => names[player.name] ?? player.name;
  String get status => game.named(names).status;

  String get _me => _json['me'] as String;
  GameJson get _chains => _json['chains'] as GameJson;
  GameJson? get _merger => _json['merger_state'] as GameJson?;

  String get phase => _json['phase'] as String;
  int get you => game.players.indexWhere((player) => player.name == _me);
  bool get yourTurn => game.turn == you;
  List<String> get hand => (_json['my_hand'] as List).cast<String>();
  bool get canEnd =>
      yourTurn &&
      const {'place', 'buy'}.contains(phase) &&
      _json['can_end_game'] == true;

  /// Null when it's hidden, as others' is in a game with Tycoon rules.
  int? moneyOf(String player) =>
      ((_json['players'] as GameJson)[player] as GameJson)['money'] as int?;
  int get money => moneyOf(_me)!;

  AcquireChain chain(String name) {
    final chain = _chains[name] as GameJson?;
    final stocks =
        ((_json['players'] as GameJson)[_me] as GameJson)['stocks'] as GameJson;
    return AcquireChain(
      name: name,
      size: chain?['size'] as int? ?? 0,
      price: chain?['price'] as int? ?? 0,
      safe: chain?['is_safe'] == true,
      left: (_json['bank_stocks'] as GameJson)[name] as int? ?? 0,
      yours: stocks[name] as int? ?? 0,
    );
  }

  /// The chains on the board, the largest first.
  List<AcquireChain> get chains =>
      _chains.keys.map(chain).toList()
        ..sort((a, b) => b.size.compareTo(a.size));

  /// The chains a tile can found.
  List<AcquireChain> get unfounded => [
    for (final name in (_json['all_chains'] as List).cast<String>())
      if (!_chains.containsKey(name)) chain(name),
  ];

  /// The equally large chains you choose the survivor of a merger from.
  List<AcquireChain> get tied => [
    for (final name
        in (_merger?['tied_chains'] as List? ?? const []).cast<String>())
      chain(name),
  ];

  AcquireMerger? get merger {
    final merger = _merger;
    if (phase != 'merger_resolve' || merger == null) return null;
    final gone = (merger['acquirees'] as List).cast<String>();
    final next = merger['current_acquiree_idx'] as int;
    if (next >= gone.length) return null;
    return AcquireMerger(
      chain(gone[next]),
      chain(merger['survivor'] as String),
    );
  }

  static (int column, int row) squareOf(String tile) =>
      (int.parse(tile.substring(1)) - 1, tile.codeUnitAt(0) - 65);

  /// The site decides; this says beforehand which choice a tile brings.
  TileEffect effectOf(String tile) {
    final board = _json['board'] as GameJson;
    final (column, row) = squareOf(tile);
    final near = {
      for (final (x, y) in [
        (column, row - 1),
        (column, row + 1),
        (column - 1, row),
        (column + 1, row),
      ])
        ?board['${String.fromCharCode(65 + y)}${x + 1}'] as String?,
    };
    final lone = near.remove('lone');
    if (near.length > 1) {
      final safe = near.where((name) => chain(name).safe).length;
      return safe > 1 ? TileEffect.unplayable : TileEffect.merge;
    }
    if (near.isNotEmpty) return TileEffect.extend;
    if (!lone) return TileEffect.isolated;
    return _chains.length < 7 ? TileEffect.found : TileEffect.unplayable;
  }

  /// The board with your tiles on it, for you to place.
  GameGrid get grid => game.grids.single.withPlayable({
    for (final tile in hand) squareOf(tile): GameCell(mark: tile, faint: true),
  });
}

/// A game of Acquire being played in the app, as you on rhysfuller.com.
class AcquireSession extends LiveGame {
  final GameLink link;
  final Room? room;

  AcquireSession(this.link, {this.room});

  AcquireState? state;

  /// Set when you have to sign in before anything else.
  SiteSignInNeeded? signIn;

  @override
  Future<GameJson> load() => SiteAccount.get(link.action('state'));

  @override
  void show(GameJson json) {
    signIn = null;
    // Answers to a move don't say who is who.
    final names = json.containsKey('matrix_hashes')
        ? GamePeople.namesOf(link, json, room)
        : state?.names ?? const <String, String>{};
    state = AcquireState(json, names: names);
    if (state!.game.finished) pause();
  }

  @override
  void failed(Object e, StackTrace s, String message) {
    super.failed(e, s, message);
    if (e is! SiteSignInNeeded) return;
    signIn = e;
    problem = null;
    pause();
  }

  Future<void> signOut() async {
    await SiteAccount.signOut();
    state = null;
    await refresh();
  }

  Future<void> _move(String name, GameJson move) =>
      send(() async => show(await SiteAccount.post(link.action(name), move)));

  /// [chain] is the one it founds, if it does.
  Future<void> place(String tile, [String? chain]) =>
      _move('place', {'tile': tile, 'chain_name': ?chain});

  Future<void> discard(String tile) => _move('discard', {'tile': tile});

  Future<void> chooseSurvivor(String chain) =>
      _move('place', {'chain_name': chain});

  Future<void> decideMerger({
    required int sell,
    required int trade,
    required int keep,
  }) => _move('merger', {'sell': sell, 'trade': trade, 'keep': keep});

  /// Also ends your turn.
  Future<void> buy(Map<String, int> shares) =>
      _move('buy', {'purchases': shares});

  Future<void> end() => _move('end_game', const {});

  static Future<GameLink> create(GameOpponents opponents) async {
    final answer = await SiteAccount.post(GameLink.create(GameKind.acquire), {
      'opponents': opponents.named,
      if (opponents.picked.isNotEmpty)
        'opponents_matrix': opponents.picked.toList(),
      'ai_count': opponents.computers,
    });
    return GameLink(GameKind.acquire, '${answer['game_id']}');
  }
}
