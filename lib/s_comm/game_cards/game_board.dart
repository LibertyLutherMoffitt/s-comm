// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:material_ui/material_ui.dart';

/// A player's colour, in a shade that reads on the card.
Color gamePlayerColor(int player, ColorScheme colors) => HSLColor.fromAHSL(
  1,
  const [
    190.0,
    0.0,
    85.0,
    40.0,
    265.0,
    25.0,
    155.0,
    330.0,
    215.0,
    290.0,
  ][player % 10],
  0.75,
  colors.brightness == Brightness.dark ? 0.65 : 0.38,
).toColor();

class GamePlayers extends StatelessWidget {
  final GameSnapshot game;

  /// Which of them is you, when you play from this device.
  final int? you;

  const GamePlayers(this.game, {super.key, this.you});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      children: [
        for (final (i, player) in game.players.indexed)
          Text.rich(
            TextSpan(
              children: [
                if (player.mark.isNotEmpty)
                  TextSpan(
                    text: '${player.mark} ',
                    style: TextStyle(color: gamePlayerColor(i, colors)),
                  ),
                TextSpan(text: i == you ? '${player.name} (you)' : player.name),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurface,
              fontWeight: i == game.turn ? FontWeight.bold : null,
            ),
          ),
      ],
    );
  }
}

/// All of a game's grids side by side, small enough for a card.
class GameBoardPreview extends StatelessWidget {
  final GameSnapshot game;

  const GameBoardPreview(this.game, {super.key});

  static const _width = 276.0;
  static const _gap = 12.0;

  @override
  Widget build(BuildContext context) {
    final columns = game.grids.fold(0, (sum, grid) => sum + grid.columns);
    final cell = min(
      32.0,
      (_width - _gap * (game.grids.length - 1)) / columns,
    ).floorToDouble();
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: _gap,
      children: [
        for (final grid in game.grids) GameGridView(grid, cellSize: cell),
      ],
    );
  }
}

/// One grid with its label. Tapping works only on the squares that can be
/// played, and only when [onTap] is set.
class GameGridView extends StatelessWidget {
  final GameGrid grid;
  final double cellSize;
  final void Function((int column, int row) square)? onTap;
  final (int column, int row)? picked;

  const GameGridView(
    this.grid, {
    super.key,
    required this.cellSize,
    this.onTap,
    this.picked,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onTap = this.onTap;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTapUp: onTap == null
              ? null
              : (details) {
                  final square = (
                    details.localPosition.dx ~/ cellSize,
                    details.localPosition.dy ~/ cellSize,
                  );
                  if (grid.playable.contains(square)) onTap(square);
                },
          child: CustomPaint(
            size: Size(grid.columns * cellSize, grid.rows * cellSize),
            painter: _GridPainter(
              grid,
              theme.colorScheme,
              theme.textTheme.bodyMedium?.fontFamily,
              canPlay: onTap != null,
              picked: picked,
            ),
          ),
        ),
        if (grid.label case final label?)
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

class _GridPainter extends CustomPainter {
  final GameGrid grid;
  final ColorScheme colors;
  final String? fontFamily;
  final bool canPlay;
  final (int, int)? picked;

  const _GridPainter(
    this.grid,
    this.colors,
    this.fontFamily, {
    required this.canPlay,
    this.picked,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.width / grid.columns;
    final line = Paint()
      ..color = colors.outlineVariant
      ..style = PaintingStyle.stroke;
    for (var row = 0; row < grid.rows; row++) {
      for (var column = 0; column < grid.columns; column++) {
        final square = Rect.fromLTWH(column * side, row * side, side, side);
        final cell = grid.cells[(column, row)];
        if (cell?.fill case final fill?) {
          canvas.drawRect(square, Paint()..color = Color(fill));
        }
        if (canPlay && grid.playable.contains((column, row))) {
          canvas.drawRect(
            square,
            Paint()
              ..color = colors.primary.withAlpha(
                picked == (column, row) ? 130 : 28,
              ),
          );
        }
        canvas.drawRect(square, line);
        if (cell == null) continue;
        if (cell.piece) {
          canvas.drawCircle(
            square.center,
            side * 0.36,
            Paint()..color = gamePlayerColor(cell.player ?? 0, colors),
          );
        }
        cell.house?.paint(
          canvas,
          square.center,
          side * (cell.piece ? 0.46 : 0.62),
          cell.piece ? colors.surface : colors.onSurface,
        );
        if (cell.mark.isNotEmpty) _mark(canvas, square, cell);
      }
    }
  }

  void _mark(Canvas canvas, Rect square, GameCell cell) {
    final player = cell.player;
    final color = cell.piece
        ? colors.surface
        : player == null
        ? colors.onSurface
        : gamePlayerColor(player, colors);
    final text = TextPainter(
      text: TextSpan(
        text: cell.mark,
        style: TextStyle(
          fontFamily: fontFamily,
          color: cell.faint ? color.withAlpha(140) : color,
          fontSize:
              square.height *
              (cell.piece
                  ? 0.5
                  : cell.faint
                  ? 0.45
                  : 0.7),
          fontWeight: cell.faint ? null : FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    // Long marks shrink to fit their square.
    final scale = min(1.0, (square.width - 2) / max(1.0, text.width));
    canvas
      ..save()
      ..translate(square.center.dx, square.center.dy)
      ..scale(scale);
    text.paint(canvas, Offset(-text.width / 2, -text.height / 2));
    canvas.restore();
    text.dispose();
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.grid != grid ||
      old.colors != colors ||
      old.fontFamily != fontFamily ||
      old.canPlay != canPlay ||
      old.picked != picked;
}
