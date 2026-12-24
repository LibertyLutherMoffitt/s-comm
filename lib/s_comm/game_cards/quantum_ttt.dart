// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:math';

import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';

// Quantum Tic-Tac-Toe has no referee: the site stores whatever board a player
// sends. So these are the rules of its own page (qttt_game.html), kept to the
// same JSON, and both can play the same game.

typedef Square = (int row, int column);

/// The page's colours, which it keeps in the game's log.
const _logColors = [
  '#00e5ff',
  '#ff4444',
  '#a3e635',
  '#fbbf24',
  '#a78bfa',
  '#fb923c',
  '#34d399',
  '#f472b6',
  '#60a5fa',
  '#c084fc',
];

String _key(Square at) => '${at.$1},${at.$2}';

Square _square(String key) {
  final [row, column] = key.split(',').map(int.parse).toList();
  return (row, column);
}

/// The nine squares in and around [at].
Iterable<Square> _around(Square at) sync* {
  for (var row = -1; row <= 1; row++) {
    for (var column = -1; column <= 1; column++) {
      yield (at.$1 + row, at.$2 + column);
    }
  }
}

/// The squares in reach that aren't settled. [state] is null before the first
/// move.
Set<Square> quantumOpenSquares(GameJson? state) {
  if (state == null) return _around((0, 0)).toSet();
  final grid = state['grid'] as GameJson? ?? const {};
  return {
    for (final key in (state['valid'] as List? ?? const []).cast<String>())
      if ((grid[key] as GameJson?)?['type'] != 'solid') _square(key),
  };
}

/// Whether [state] has quantum marks left to observe.
bool quantumCanObserve(GameJson? state) =>
    (state?['grid'] as GameJson? ?? const {}).values.any(
      (cell) => cell is GameJson && cell['type'] == 'quantum',
    );

/// A turn of Quantum Tic-Tac-Toe. Each method plays one kind of move on a copy
/// of the game's state and returns the state after it, with the next player's
/// turn or a winner.
class QuantumTurn {
  final GameJson _state;
  final List<String> _names;

  QuantumTurn._(this._state, this._names);

  /// [game] is the site's answer for the game.
  factory QuantumTurn(GameJson game) {
    final stored = game['game_state'];
    final players = game['max_players'] as int;
    return QuantumTurn._(
      stored != null
          ? jsonDecode(jsonEncode(stored)) as GameJson
          : {
              'grid': <String, Object?>{},
              'valid': [for (final at in _around((0, 0))) _key(at)],
              'numPlayers': players,
              'winLength': game['win_length'],
              'currentPlayerIdx': 0,
              'moveType': 'move',
              'quantumFirst': null,
              'gameOver': false,
              'winner': null,
              'winLine': <Object?>[],
              'counts': {
                for (var i = 0; i < players; i++)
                  '$i': {'solid': 0, 'quantum': 0, 'collapsed': 0},
              },
              'log': <Object?>[],
            },
      [
        for (final player in (game['players'] as List).cast<GameJson>())
          player['name'] as String,
      ],
    );
  }

  GameJson get _grid => _state['grid'] as GameJson;
  int get _player => _state['currentPlayerIdx'] as int;

  /// Settles a square as yours, whoever had quantum marks on it.
  GameJson place(Square at) {
    if (_grid[_key(at)] == null) {
      _settle(at, _player, 'solid');
    } else {
      _settle(at, _player, 'collapsed');
    }
    _log('${quantumMarks[_player]} places solid at ${_key(at)}');
    return _next();
  }

  /// Leaves a mark on two empty squares, which may later settle as yours.
  GameJson split(Square first, Square second) {
    for (final at in [first, second]) {
      _grid[_key(at)] = {
        'type': 'quantum',
        'players': [_player],
      };
    }
    _count(_player, 'quantum');
    _log('${quantumMarks[_player]} quantum: ${_key(first)} + ${_key(second)}');
    return _next();
  }

  /// Settles every quantum square for one of the players with a mark on it.
  GameJson observe(Random random) {
    var settled = 0;
    for (final MapEntry(:key, :value) in _grid.entries.toList()) {
      if (value is! GameJson || value['type'] != 'quantum') continue;
      final players = (value['players'] as List).cast<int>();
      if (players.isEmpty) continue;
      _settle(
        _square(key),
        players[random.nextInt(players.length)],
        'collapsed',
      );
      settled++;
    }
    _log('${quantumMarks[_player]} observes — $settled cell(s) collapsed');
    return _next();
  }

  void _settle(Square at, int player, String counter) {
    _grid[_key(at)] = {'type': 'solid', 'player': player};
    _count(player, counter);
    final valid = _state['valid'] as List;
    for (final near in _around(at)) {
      if (!valid.contains(_key(near))) valid.add(_key(near));
    }
  }

  void _count(int player, String counter) {
    final counts = (_state['counts'] as GameJson)['$player'] as GameJson;
    counts[counter] = (counts[counter] as int? ?? 0) + 1;
  }

  void _log(String message, [int? player]) {
    final log = _state['log'] as List
      ..add({'msg': message, 'color': _logColors[player ?? _player]});
    if (log.length > 40) log.removeAt(0);
  }

  GameJson _next() {
    final win = _win();
    if (win != null) {
      final (winner, line) = win;
      _state['gameOver'] = true;
      _state['winner'] = winner;
      _state['winLine'] = line;
      _log('🏆 ${quantumMarks[winner]} (${_names[winner]}) wins!', winner);
      return _state;
    }
    _state['currentPlayerIdx'] = (_player + 1) % (_state['numPlayers'] as int);
    _state['moveType'] = 'move';
    _state['quantumFirst'] = null;
    return _state;
  }

  (int, List<String>)? _win() {
    final length = _state['winLength'] as int;
    final owners = {
      for (final MapEntry(:key, :value) in _grid.entries)
        if (value is GameJson && value['type'] == 'solid')
          _square(key): value['player'] as int,
    };
    for (final MapEntry(key: (row, column), value: player) in owners.entries) {
      for (final (down, right) in const [(0, 1), (1, 0), (1, 1), (1, -1)]) {
        final line = [
          for (var i = 0; i < length; i++) (row + down * i, column + right * i),
        ];
        if (line.every((at) => owners[at] == player)) {
          return (player, line.map(_key).toList());
        }
      }
    }
    return null;
  }
}
