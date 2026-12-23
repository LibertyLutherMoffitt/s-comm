// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/utils/custom_http_client.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Shows a card for each rhysfuller.com game a text message links to. The
/// message itself stays an ordinary link, so other apps show it as one.
class SCommGameCards extends StatelessWidget {
  /// The message's text, without the message it replies to.
  final String text;

  /// The message as it's normally shown. Left out when it's only a game
  /// link, which the card stands in for.
  final Widget child;

  const SCommGameCards({super.key, required this.text, required this.child});

  @override
  Widget build(BuildContext context) {
    final links = GameLink.findAll(text);
    if (links.isEmpty) return child;
    // Listens, so switching cards off stops the ones on screen right away.
    return ValueListenableBuilder(
      valueListenable: SCommSettings.changes,
      builder: (context, _, _) =>
          SCommSettings.gameCards.value ? _withCards(links) : child,
    );
  }

  Widget _withCards(List<GameLink> links) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!GameLink.isOnlyLink(text)) child,
        for (final link in links)
          Padding(
            padding: const EdgeInsets.all(8),
            child: SCommGameCard(link, key: ValueKey(link)),
          ),
      ],
    );
  }
}

/// A game's board, whose turn it is and a button to play. It asks the site
/// again every so often while it's on screen and the game goes on.
class SCommGameCard extends StatefulWidget {
  final GameLink link;

  const SCommGameCard(this.link, {super.key});

  static final _client = CustomHttpClient.createHTTPClient();

  @visibleForTesting
  static Future<http.Response> Function(Uri url) fetch = _client.get;

  @override
  State<SCommGameCard> createState() => _SCommGameCardState();
}

class _SCommGameCardState extends State<SCommGameCard> {
  static const _fastest = Duration(seconds: 10);
  static const _slowest = Duration(minutes: 2);

  /// The last answers, so a card scrolled back into view shows its board
  /// at once.
  static final _lastBodies = <GameLink, String>{};
  static const _keep = 50;

  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  Duration _wait = _fastest;
  String? _body;
  GameSnapshot? _game;
  String? _problem;
  bool _gone = false;
  bool _loading = false;
  bool _paused = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _paused = true;
        _timer?.cancel();
      },
      onShow: () {
        _paused = false;
        _wait = _fastest;
        _load();
      },
    );
    final last = _lastBodies[widget.link];
    if (last != null) _show(last);
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _show(String body) {
    _game = widget.link.kind.parse!(jsonDecode(body) as Map<String, Object?>);
    _body = body;
  }

  Future<void> _load() async {
    final url = widget.link.state;
    if (url == null || _loading || _gone || (_game?.finished ?? false)) return;
    _timer?.cancel();
    _loading = true;
    String? problem;
    try {
      final response = await SCommGameCard.fetch(
        url,
      ).timeout(const Duration(seconds: 20));
      if (!mounted) return;
      // The site says so in JSON. Any other 404 means it doesn't have this
      // kind of board (yet), not that the game is gone.
      if (response.statusCode == 404 &&
          (response.headers['content-type'] ?? '').startsWith(
            'application/json',
          )) {
        _gone = true;
        problem = 'This game no longer exists';
      } else if (response.statusCode != 200) {
        throw http.ClientException('HTTP ${response.statusCode}', url);
      } else {
        final body = utf8.decode(response.bodyBytes);
        if (body == _body) {
          // Nobody has moved: ask less often.
          _wait = _slower(_wait);
        } else {
          _show(body);
          _wait = _fastest;
          _lastBodies.remove(widget.link);
          _lastBodies[widget.link] = body;
          if (_lastBodies.length > _keep) {
            _lastBodies.remove(_lastBodies.keys.first);
          }
        }
      }
    } catch (e, s) {
      Logs().w('Unable to load a game card', e, s);
      problem = "Couldn't load the board";
      _wait = _slower(_wait);
    } finally {
      _loading = false;
    }
    if (!mounted) return;
    setState(() => _problem = problem);
    if (!_paused && !_gone && !(_game?.finished ?? false)) {
      _timer = Timer(_wait, _load);
    }
  }

  static Duration _slower(Duration wait) =>
      wait * 2 > _slowest ? _slowest : wait * 2;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final game = _game;
    final problem = _problem;
    final status = widget.link.state == null
        ? 'Open it to see the board'
        : game?.status ?? (problem == null ? 'Loading…' : null);

    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(AppConfig.borderRadius / 2),
      child: Container(
        width: 300,
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Row(
              spacing: 8,
              children: [
                Icon(Icons.casino_outlined, size: 20, color: colors.primary),
                Expanded(
                  child: Text(
                    widget.link.kind.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            if (game != null) ...[
              _Players(game),
              // Shrinks to fit narrow bubbles.
              Center(
                child: FittedBox(fit: BoxFit.scaleDown, child: _Board(game)),
              ),
            ],
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (status != null)
                        Text(
                          status,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                      if (problem != null)
                        Text(
                          problem,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.error,
                          ),
                        ),
                    ],
                  ),
                ),
                FilledButton(
                  onPressed: () => UrlLauncher(
                    context,
                    widget.link.page.toString(),
                  ).launchUrl(),
                  child: Text(game?.finished ?? false ? 'Open' : 'Play'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A player's colour, in a shade that reads on the card.
Color _playerColor(int player, ColorScheme colors) => HSLColor.fromAHSL(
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

class _Players extends StatelessWidget {
  final GameSnapshot game;

  const _Players(this.game);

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
                    style: TextStyle(color: _playerColor(i, colors)),
                  ),
                TextSpan(text: player.name),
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

class _Board extends StatelessWidget {
  final GameSnapshot game;

  const _Board(this.game);

  static const _width = 276.0;
  static const _gap = 12.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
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
        for (final grid in game.grids)
          Column(
            children: [
              CustomPaint(
                size: Size(grid.columns * cell, grid.rows * cell),
                painter: _GridPainter(
                  grid,
                  colors,
                  theme.textTheme.bodyMedium?.fontFamily,
                ),
              ),
              if (grid.label case final label?)
                Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _GridPainter extends CustomPainter {
  final GameGrid grid;
  final ColorScheme colors;

  final String? fontFamily;

  const _GridPainter(this.grid, this.colors, this.fontFamily);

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
        canvas.drawRect(square, line);
        if (cell == null) continue;
        if (cell.piece) {
          canvas.drawCircle(
            square.center,
            side * 0.36,
            Paint()..color = _playerColor(cell.player ?? 0, colors),
          );
        }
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
        : _playerColor(player, colors);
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
      old.grid != grid || old.colors != colors || old.fontFamily != fontFamily;
}
