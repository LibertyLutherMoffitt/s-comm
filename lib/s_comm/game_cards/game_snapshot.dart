// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/s_comm/game_cards/quantum_ttt.dart';
import 'package:fluffychat/s_comm/game_cards/senet_house.dart';

/// One square of a board.
class GameCell {
  /// The mark to write in it, such as X.
  final String mark;

  /// Whose mark it is, as an index into the players: decides its colour.
  final int? player;

  /// Fills the square with this colour (0xAARRGGBB).
  final int? fill;

  /// Not settled yet (a quantum mark), so drawn faintly.
  final bool faint;

  /// A playing piece: a disc in the player's colour, with [mark] on it.
  final bool piece;

  /// Its symbol in Senet, which a piece on it wears too.
  final SenetHouse? house;

  const GameCell({
    this.mark = '',
    this.player,
    this.fill,
    this.faint = false,
    this.piece = false,
    this.house,
  });
}

/// A rectangular board. Squares nobody has played aren't in [cells].
class GameGrid {
  final int columns;
  final int rows;
  final Map<(int column, int row), GameCell> cells;
  final String? label;

  /// The squares whoever's turn it is may play.
  final Set<(int column, int row)> playable;

  /// What the site calls the top left square, on a board without edges.
  final (int column, int row) origin;

  const GameGrid({
    required this.columns,
    required this.rows,
    required this.cells,
    this.label,
    this.playable = const {},
    this.origin = (0, 0),
  });

  /// The same board with some squares to play.
  GameGrid withPlayable(Map<(int, int), GameCell> squares) => GameGrid(
    columns: columns,
    rows: rows,
    cells: {...cells, ...squares},
    label: label,
    playable: squares.keys.toSet(),
    origin: origin,
  );

  /// All of an endless board that has marks or can be played, to play on.
  factory GameGrid.whole(
    Map<(int, int), GameCell> cells,
    Set<(int, int)> playable,
  ) {
    final used = {...cells.keys, ...playable};
    if (used.isEmpty) return const GameGrid(columns: 3, rows: 3, cells: {});
    final left = used.map((at) => at.$1).reduce(min);
    final top = used.map((at) => at.$2).reduce(min);
    return GameGrid(
      columns: used.map((at) => at.$1).reduce(max) - left + 1,
      rows: used.map((at) => at.$2).reduce(max) - top + 1,
      cells: {
        for (final MapEntry(key: (x, y), value: cell) in cells.entries)
          (x - left, y - top): cell,
      },
      playable: {for (final (x, y) in playable) (x - left, y - top)},
      origin: (left, top),
    );
  }

  /// The part of an endless board with marks on it and one square around
  /// them, at most [size] squares each way. When there's more, the latest
  /// mark (the last in [cells]) stays in view.
  factory GameGrid.crop(Map<(int, int), GameCell> cells, {int size = 11}) {
    if (cells.isEmpty) return const GameGrid(columns: 3, rows: 3, cells: {});
    (int, int) range(Iterable<int> used, int latest) {
      final from = used.reduce(min) - 1;
      final length = used.reduce(max) + 2 - from;
      if (length <= size) return (from, length);
      return ((latest - size ~/ 2).clamp(from, from + length - size), size);
    }

    final latest = cells.keys.last;
    final (left, columns) = range(cells.keys.map((at) => at.$1), latest.$1);
    final (top, rows) = range(cells.keys.map((at) => at.$2), latest.$2);
    return GameGrid(
      columns: columns,
      rows: rows,
      cells: {
        for (final MapEntry(key: (x, y), value: cell) in cells.entries)
          if (x >= left && x < left + columns && y >= top && y < top + rows)
            (x - left, y - top): cell,
      },
    );
  }
}

class GamePlayer {
  final String name;
  final String mark;

  const GamePlayer(this.name, [this.mark = '']);
}

/// A game as it stood when the site was last asked.
class GameSnapshot {
  final List<GamePlayer> players;
  final List<GameGrid> grids;

  /// The boards to play on, where they're more than a card has room for.
  final List<GameGrid>? _wholeGrids;
  List<GameGrid> get wholeGrids => _wholeGrids ?? grids;

  /// Whether someone can still take a seat.
  final bool canJoin;

  /// Who has to act, as an index into [players]. Null when nobody does.
  final int? turn;

  /// "Alice's turn", "Bob won", "Waiting for players (1 of 2)".
  final String status;
  final bool finished;

  const GameSnapshot({
    required this.players,
    required this.grids,
    required this.status,
    this.turn,
    this.finished = false,
    this.canJoin = false,
    List<GameGrid>? wholeGrids,
  }) : _wholeGrids = wholeGrids;

  /// The same with other names for some players.
  GameSnapshot named(Map<String, String> names) {
    if (names.isEmpty) return this;
    var status = this.status;
    for (final player in players) {
      final name = names[player.name];
      if (name == null) continue;
      if (this.status == "${player.name}'s turn") status = "$name's turn";
      if (this.status == '${player.name} won') status = '$name won';
    }
    return GameSnapshot(
      players: [
        for (final player in players)
          GamePlayer(names[player.name] ?? player.name, player.mark),
      ],
      grids: grids,
      status: status,
      turn: turn,
      finished: finished,
      canJoin: canJoin,
      wholeGrids: _wholeGrids,
    );
  }

  factory GameSnapshot._of({
    required List<GamePlayer> players,
    required List<GameGrid> grids,
    required int turn,
    int? seats,
    int? maxSeats,
    List<GameGrid>? wholeGrids,
    String? result,
  }) {
    final canJoin = players.length < (maxSeats ?? seats ?? 0);
    if (result != null) {
      return GameSnapshot(
        players: players,
        grids: grids,
        status: result,
        finished: true,
        wholeGrids: wholeGrids,
      );
    }
    if (seats != null && players.length < seats) {
      return GameSnapshot(
        players: players,
        grids: grids,
        status: 'Waiting for players (${players.length} of $seats)',
        canJoin: canJoin,
        wholeGrids: wholeGrids,
      );
    }
    return GameSnapshot(
      players: players,
      grids: grids,
      turn: turn,
      status: "${players[turn].name}'s turn",
      canJoin: canJoin,
      wholeGrids: wholeGrids,
    );
  }
}

// The parsers below read the site's public JSON. Anything they don't expect
// throws, and the card then says it couldn't load the board.

typedef GameJson = Map<String, Object?>;

(int, int) _pair(String key) {
  final [a, b] = key.split(',').map(int.parse).toList();
  return (a, b);
}

/// Players of the Tic-Tac-Toe games that let everyone choose a symbol. The
/// answer also holds each player's id, which is left alone.
List<GamePlayer> _symbolPlayers(GameJson json) => [
  for (final player in (json['players'] as List).cast<GameJson>())
    GamePlayer(player['name'] as String, player['symbol'] as String),
];

GameCell _symbolCell(List<GamePlayer> players, Object? symbol) {
  final player = players.indexWhere((player) => player.mark == symbol);
  return GameCell(mark: symbol as String, player: player < 0 ? null : player);
}

String? _symbolResult(List<GamePlayer> players, Object? winner) {
  if (winner == null || winner == '') return null;
  for (final player in players) {
    if (player.mark == winner) return '${player.name} won';
  }
  return winner == 'draw' ? 'Draw' : '$winner won';
}

/// Squares are "layer,row,column".
GameSnapshot parseTtt3d(GameJson json) {
  final players = _symbolPlayers(json);
  final layers = List.generate(3, (_) => <(int, int), GameCell>{});
  for (final MapEntry(:key, :value) in (json['state'] as GameJson).entries) {
    final [layer, row, column] = key.split(',').map(int.parse).toList();
    layers[layer][(column, row)] = _symbolCell(players, value);
  }
  return GameSnapshot._of(
    players: players,
    grids: [
      for (final (i, label) in const ['Bottom', 'Middle', 'Top'].indexed)
        GameGrid(
          columns: 3,
          rows: 3,
          cells: layers[i],
          label: label,
          playable: {
            for (var square = 0; square < 9; square++)
              if (!layers[i].containsKey((square % 3, square ~/ 3)))
                (square % 3, square ~/ 3),
          },
        ),
    ],
    turn: json['current_turn'] as int,
    seats: 2,
    result: _symbolResult(players, json['winner']),
  );
}

/// Squares are "x,y".
GameSnapshot parseInfiniteTtt(GameJson json) {
  final players = _symbolPlayers(json);
  final cells = {
    for (final MapEntry(:key, :value) in (json['state'] as GameJson).entries)
      _pair(key): _symbolCell(players, value),
  };
  return GameSnapshot._of(
    players: players,
    grids: [GameGrid.crop(cells)],
    wholeGrids: [
      GameGrid.whole(cells, {
        for (final at
            in (json['valid_moves'] as List? ?? const []).cast<List>())
          (at.first as int, at.last as int),
      }),
    ],
    turn: json['current_turn'] as int,
    // Two are enough to start, even when there's room for more.
    seats: 2,
    maxSeats: json['max_players'] as int?,
    result: _symbolResult(players, json['winner']),
  );
}

const quantumMarks = ['X', 'O', '△', '□', '◇', '✦', '☆', '♠', '♥', '♦'];

/// Squares are "row,column". A quantum square holds the marks of everyone
/// who may turn out to own it.
GameSnapshot parseQuantumTtt(GameJson json) {
  final players = [
    for (final (i, player)
        in (json['players'] as List).cast<GameJson>().indexed)
      GamePlayer(player['name'] as String, quantumMarks[i]),
  ];
  // Empty until the first move.
  final state = json['game_state'] as GameJson?;
  final cells = <(int, int), GameCell>{};
  for (final MapEntry(:key, :value)
      in (state?['grid'] as GameJson? ?? const {}).entries) {
    if (value is! GameJson) continue;
    final (row, column) = _pair(key);
    final owner = value['player'] as int?;
    final maybe = (value['players'] as List? ?? const []).cast<int>().toSet();
    cells[(column, row)] = owner != null
        ? GameCell(mark: quantumMarks[owner], player: owner)
        : GameCell(
            mark: maybe.map((player) => quantumMarks[player]).join(),
            player: maybe.length == 1 ? maybe.single : null,
            faint: true,
          );
  }
  final winner = json['winner'] as int?;
  return GameSnapshot._of(
    players: players,
    grids: [GameGrid.crop(cells)],
    wholeGrids: [
      GameGrid.whole(cells, {
        for (final (row, column) in quantumOpenSquares(state)) (column, row),
      }),
    ],
    turn: state?['currentPlayerIdx'] as int? ?? 0,
    seats: json['max_players'] as int,
    result: winner != null
        ? '${players[winner].name} won'
        : json['phase'] == 'finished'
        ? 'Game over'
        : null,
  );
}

/// The colours of the site's own board. The second half are the names old
/// games were saved with.
const chainColors = {
  'Fuller Fields': 0xFFF5C518,
  'Moffitt Manors': 0xFFDC2626,
  'La Quinoa': 0xFF8B5E3C,
  'Hammer Halls': 0xFF64B5F6,
  'Taiwanese Towers': 0xFFCC3366,
  'Elegance Suites': 0xFF7C3AED,
  'Sus Spaces': 0xFF4A9E6A,
  'Worldwide': 0xFF0EA5E9,
  'Sackson': 0xFFA855F7,
  'Festival': 0xFF22C55E,
  'Imperial': 0xFF3B82F6,
  'American': 0xFFEF4444,
  'Continental': 0xFFF97316,
  'Tower': 0xFFEAB308,
};
const _loneTile = 0xFF8A8F98;

/// Tiles are named A1 to I12, row first, and map to their chain or "lone".
GameSnapshot parseAcquire(GameJson json) {
  final names = (json['turn_order'] as List).cast<String>();
  // In a merger the shareholders decide in turn, not the player who placed
  // the tile.
  var actor = json['current_player'] as String;
  final merger = json['merger_state'] as GameJson?;
  if (json['phase'] == 'merger_resolve' && merger != null) {
    final order = (merger['shareholder_order'] as List).cast<String>();
    final next = merger['current_sh_idx'] as int;
    if (next < order.length) actor = order[next];
  }
  final winner = json['winner'] as String? ?? '';
  return GameSnapshot._of(
    players: names.map(GamePlayer.new).toList(),
    grids: [
      GameGrid(
        columns: 12,
        rows: 9,
        cells: {
          for (final MapEntry(key: tile, value: chain)
              in (json['board'] as GameJson).entries)
            (int.parse(tile.substring(1)) - 1, tile.codeUnitAt(0) - 65):
                GameCell(fill: chainColors[chain] ?? _loneTile),
        },
      ),
    ],
    turn: names.indexOf(actor),
    result: winner.isNotEmpty
        ? '$winner won'
        : json['phase'] == 'end'
        ? 'Game over'
        : null,
  );
}

/// Marks the squares with a rule of their own, in a tint that suits light
/// and dark.
const _specialSquare = 0x55C9A84C;

/// The two players of Hnefatafl or Senet, whose names always come first and
/// second, and the letters the site calls their sides by.
GameSnapshot _twoSided(GameJson json, List<String> sides, GameGrid grid) {
  final players = [
    GamePlayer(json['player1'] as String, '●'),
    GamePlayer(json['player2'] as String, '●'),
  ];
  final winner = json['winner'] as String;
  return GameSnapshot._of(
    players: players,
    grids: [grid],
    turn: sides.indexOf(json['current_turn'] as String),
    result: winner == 'N' ? null : '${players[sides.indexOf(winner)].name} won',
  );
}

/// Rows of W (defender), K (their king), B (attacker), E (a corner the king
/// escapes to) or a space.
GameSnapshot parseHnefatafl(GameJson json) {
  final rows = (json['cells'] as List).cast<List>();
  final middle = rows.length ~/ 2;
  return _twoSided(
    json,
    const ['W', 'B'],
    GameGrid(
      columns: rows.first.length,
      rows: rows.length,
      cells: {
        for (final (y, row) in rows.indexed)
          for (final (x, cell) in row.indexed)
            if (cell != ' ' || (x == middle && y == middle))
              (x, y): GameCell(
                mark: cell == 'K' ? 'K' : '',
                player: switch (cell) {
                  'W' || 'K' => 0,
                  'B' => 1,
                  _ => null,
                },
                piece: const ['W', 'K', 'B'].contains(cell),
                // The corners and the throne.
                fill: cell == 'E' || (x == middle && y == middle)
                    ? _specialSquare
                    : null,
              ),
      },
    ),
  );
}

/// Where the site's number for a square of Senet is on the board.
(int column, int row) senetSquare(int number) =>
    (number ~/ 10 == 1 ? 19 - number : number % 10, number ~/ 10);

/// The 30 squares in path order: right, back left, then right again. L is the
/// first player, D the second.
GameSnapshot parseSenet(GameJson json) {
  final squares = (json['squares'] as List).cast<String>();
  final off = json['borne_off'] as GameJson;
  return _twoSided(
    json,
    const ['L', 'D'],
    GameGrid(
      columns: 10,
      rows: 3,
      // In the order the players are listed.
      label: 'Off the board: ${off['L']} and ${off['D']}',
      cells: {
        for (final (i, square) in squares.indexed)
          if (SenetHouse.on(i + 1) case final house
              when house != null || square != ' ')
            senetSquare(i): GameCell(
              player: switch (square) {
                'L' => 0,
                'D' => 1,
                _ => null,
              },
              piece: square != ' ',
              fill: house != null ? _specialSquare : null,
              house: house,
            ),
      },
    ),
  );
}
