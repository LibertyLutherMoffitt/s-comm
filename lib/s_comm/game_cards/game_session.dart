// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_seats.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/game_cards/live_game.dart';
import 'package:fluffychat/s_comm/game_cards/quantum_ttt.dart';
import 'package:uuid/uuid.dart';

/// A game being played in the app: follows it on the site and sends moves.
class GameSession extends LiveGame {
  final GameLink link;
  final Random _random;

  GameSession(this.link, {Random? random})
    : _random = random ?? Random.secure(),
      seat = GameSeats.of(link)?.index;

  GameJson? _json;
  GameSnapshot? game;

  /// Which player you are, once you've joined from this device.
  int? seat;

  bool get yourTurn => !busy && seat != null && seat == game?.turn;

  bool get canJoin => !busy && seat == null && (game?.canJoin ?? false);

  bool get canObserve =>
      yourTurn &&
      link.kind == GameKind.qttt &&
      quantumCanObserve(_json?['game_state'] as GameJson?);

  @override
  Future<GameJson> load() => GameApi.get(link.state!);

  @override
  void show(GameJson json) {
    game = link.kind.parse!(json);
    _json = json;
    if (game!.finished) pause();
  }

  /// Kept between tries, so joining again after a lost answer takes the same
  /// seat.
  final _newSecret = const Uuid().v4();

  Future<void> join(String name) => send(() async {
    final index = await _join(
      link,
      name,
      _newSecret,
      game?.players ?? const [],
    );
    seat = index;
    show(await GameApi.get(link.state!));
  });

  static Future<int> _join(
    GameLink link,
    String name,
    String secret,
    List<GamePlayer> players,
  ) async {
    final taken = {for (final player in players) player.mark};
    final answer = await GameApi.post(link.action('join'), {
      'name': name,
      if (link.kind != GameKind.qttt) ...{
        'symbol': quantumMarks.firstWhere((mark) => !taken.contains(mark)),
        'player_id': secret,
      },
    });
    final index = answer['player_index'] as int;
    await GameSeats.save(
      link,
      GameSeat(answer['token'] as String? ?? secret, index),
    );
    return index;
  }

  /// Makes a new game with you as its first player. [winLength] is for
  /// Quantum Tic-Tac-Toe.
  static Future<GameLink> create(
    GameKind kind, {
    required String name,
    int players = 2,
    int winLength = 4,
  }) async {
    final answer = await GameApi.post(GameLink.create(kind), {
      if (kind != GameKind.ttt3d) 'max_players': players,
      if (kind == GameKind.qttt) ...{'name': name, 'win_length': winLength},
    });
    final link = GameLink(kind, answer['game_uuid'] as String);
    if (kind == GameKind.qttt) {
      await GameSeats.save(link, GameSeat(answer['token'] as String, 0));
    } else {
      await _join(link, name, const Uuid().v4(), const []);
    }
    return link;
  }

  String get _secret => GameSeats.of(link)!.secret;

  /// Plays a square of [GameSnapshot.wholeGrids]. In Quantum Tic-Tac-Toe a
  /// [second] square makes it a quantum move.
  Future<void> play(int grid, (int, int) square, {(int, int)? second}) async {
    if (!yourTurn) return;
    final (left, top) = game!.wholeGrids[grid].origin;
    final (x, y) = (square.$1 + left, square.$2 + top);
    switch (link.kind) {
      case GameKind.ttt3d:
        await _move({'layer': grid, 'row': y, 'col': x});
      case GameKind.ttti:
        await _move({'x': x, 'y': y});
      case GameKind.qttt:
        final turn = QuantumTurn(_json!);
        await _quantum(
          second == null
              ? turn.place((y, x))
              : turn.split((y, x), (second.$2 + top, second.$1 + left)),
        );
      default:
        throw UnsupportedError('${link.kind} is played in the browser');
    }
  }

  Future<void> observe() async {
    if (canObserve) await _quantum(QuantumTurn(_json!).observe(_random));
  }

  Future<void> _move(GameJson move) => send(() async {
    final answer = await GameApi.post(link.action('move'), {
      ...move,
      'player_id': _secret,
    });
    show({..._json!, ...answer});
  });

  Future<void> _quantum(GameJson state) => send(() async {
    final winner = state['winner'];
    final GameJson answer;
    try {
      answer = await GameApi.post(link.action('move'), {
        'token': _secret,
        'state': state,
        'winner': ?winner,
        // The site refuses the move if the board changed since.
        'version': _json!['version'],
      });
    } on GameApiException catch (e) {
      if (e.status != 409) rethrow;
      throw GameApiException(e.status, 'The board changed. Try again.');
    }
    show({
      ..._json!,
      'game_state': state,
      'version': answer['version'],
      'winner': winner,
      if (winner != null) 'phase': 'finished',
    });
  });
}
