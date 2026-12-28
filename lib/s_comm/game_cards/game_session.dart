// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_opponents.dart';
import 'package:fluffychat/s_comm/game_cards/game_people.dart';
import 'package:fluffychat/s_comm/game_cards/game_seats.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/game_cards/game_state.dart';
import 'package:fluffychat/s_comm/game_cards/live_game.dart';
import 'package:fluffychat/s_comm/game_cards/quantum_ttt.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:matrix/matrix.dart';
import 'package:uuid/uuid.dart';

/// A piece going from one square to another, or off the board, and how to tell
/// the site.
class PieceMove {
  final (int column, int row) from;
  final (int column, int row)? to;
  final GameJson body;

  const PieceMove(this.from, this.to, this.body);
}

/// A game being played in the app: follows it on the site and sends moves.
class GameSession extends LiveGame {
  final GameLink link;
  final Room? room;
  final Random _random;

  GameSession(this.link, {this.room, Random? random})
    : _random = random ?? Random.secure(),
      seat = GameSeats.of(link)?.index;

  GameJson? _json;
  GameSnapshot? game;

  /// Which player you are, once you've joined from this device or signed in.
  int? seat;

  /// Set when you have to sign in before anything else.
  SiteSignInNeeded? signIn;

  bool get yourTurn => !busy && seat != null && seat == game?.turn;

  bool get canJoin => !busy && seat == null && (game?.canJoin ?? false);

  bool get canObserve =>
      yourTurn &&
      link.kind == GameKind.qttt &&
      quantumCanObserve(_json?['game_state'] as GameJson?);

  @override
  Future<GameJson> load() => link.kind.needsAccount
      ? SiteAccount.get(link.action('state'))
      : GameApi.get(link.state!);

  @override
  void show(GameJson json) {
    signIn = null;
    if (link.kind.needsAccount) seat = GameState.seatIn(link.kind, json);
    game = link.kind.parse!(json).named(GamePeople.namesOf(link, json, room));
    _json = json;
    if (game!.finished) pause();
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
    game = null;
    seat = null;
    await refresh();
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

  /// Starts Hnefatafl or Senet against one of the chat, the site's computer, or
  /// somebody by their name on the site.
  static Future<GameLink> challenge(
    GameKind kind,
    GameOpponents opponents,
  ) async {
    final answer = await SiteAccount.post(GameLink.create(kind), {
      if (opponents.picked.firstOrNull case final id?)
        'opponent_matrix': id
      else
        'opponent': opponents.named.firstOrNull ?? 'ai',
    });
    return GameLink(kind, '${answer['game_id']}');
  }

  /// Every move the site allows you now, in Hnefatafl and Senet.
  List<PieceMove> get moves => !yourTurn
      ? const []
      : switch (link.kind) {
          GameKind.hnef => [
            for (final move in (_json!['legal_moves'] as List).cast<List>())
              if (move.cast<int>() case [
                final fromRow,
                final fromColumn,
                final toRow,
                final toColumn,
              ])
                PieceMove((fromColumn, fromRow), (toColumn, toRow), {
                  'startX': fromRow,
                  'startY': fromColumn,
                  'endX': toRow,
                  'endY': toColumn,
                }),
          ],
          GameKind.senet => [
            for (final move in (_json!['valid_moves'] as List).cast<List>())
              if (move.cast<int>() case [final from, final to])
                PieceMove(senetSquare(from), to < 30 ? senetSquare(to) : null, {
                  'from_sq': from,
                  'to_sq': to,
                }),
          ],
          _ => const [],
        };

  /// What you threw in Senet and haven't moved yet, or 0.
  int get thrown =>
      yourTurn && link.kind == GameKind.senet ? _json!['last_roll'] as int : 0;

  bool get canThrow => yourTurn && link.kind == GameKind.senet && thrown == 0;

  /// What the computer did after your last move in Senet.
  String? news;

  Future<void> throwSticks() => send(() async {
    news = null;
    await SiteAccount.post(link.action('roll'), const {});
    show(await load());
  });

  Future<void> movePiece(PieceMove move) => _movePiece(move.body);

  /// When a throw allows nothing in Senet.
  Future<void> skip() => _movePiece(const {'from_sq': -1, 'to_sq': -1});

  Future<void> _movePiece(GameJson move) => send(() async {
    final you = seat;
    final answer = await SiteAccount.post(link.action('move'), move);
    final throws = [
      for (final event in (answer['events'] as List? ?? const []))
        if (event case {
          'side': final String side,
          'roll': final int roll,
        } when side != (you == 0 ? 'L' : 'D'))
          roll,
    ];
    news = throws.isEmpty
        ? null
        : 'The computer threw ${throws.join(', then ')}';
    show(await load());
  });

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
