// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/s_comm/game_cards/acquire_sheet.dart';
import 'package:fluffychat/s_comm/game_cards/game_board.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_session.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The name others see in a game, starting from your Matrix name.
class GameNameField extends StatefulWidget {
  final TextEditingController controller;
  final Future<String?>? suggestion;

  const GameNameField({super.key, required this.controller, this.suggestion});

  /// Your display name, or your user name without one.
  static Future<String?> suggest(Client client) async {
    try {
      final profile = await client.fetchOwnProfile();
      if (profile.displayName case final name?) return name;
    } catch (e, s) {
      Logs().w('Unable to suggest a name for a game', e, s);
    }
    return client.userID?.localpart;
  }

  static const maxLength = 24;

  @override
  State<GameNameField> createState() => _GameNameFieldState();
}

class _GameNameFieldState extends State<GameNameField> {
  @override
  void initState() {
    super.initState();
    widget.suggestion?.then((name) {
      if (!mounted || name == null || widget.controller.text.isNotEmpty) return;
      widget.controller.text = name.characters
          .take(GameNameField.maxLength)
          .toString();
    });
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    maxLength: GameNameField.maxLength,
    decoration: const InputDecoration(
      labelText: 'Your name in the game',
      helperText: 'rhysfuller.com shows it to anyone with the link',
      counterText: '',
    ),
  );
}

/// Plays a game without leaving the chat.
class GamePlaySheet extends StatefulWidget {
  final GameLink link;
  final Future<String?>? suggestedName;

  const GamePlaySheet(this.link, {super.key, this.suggestedName});

  /// Counts the games closed again, where you may have moved.
  static final closed = ValueNotifier(0);

  static Future<void> open(BuildContext context, GameLink link) async {
    if (link.kind == GameKind.acquire) {
      await showAdaptiveBottomSheet<void>(
        context: context,
        builder: (context) => AcquireSheet(link),
      );
    } else {
      final name = GameNameField.suggest(Matrix.of(context).client);
      await showAdaptiveBottomSheet<void>(
        context: context,
        builder: (context) => GamePlaySheet(link, suggestedName: name),
      );
    }
    closed.value++;
  }

  @override
  State<GamePlaySheet> createState() => _GamePlaySheetState();
}

class _GamePlaySheetState extends State<GamePlaySheet> {
  late final _session = GameSession(widget.link);
  late final AppLifecycleListener _lifecycle;
  final _name = TextEditingController();

  /// In Quantum Tic-Tac-Toe: marking two squares instead of taking one, and
  /// the first of them.
  bool _quantum = false;
  (int, int)? _first;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: _session.pause,
      onShow: _session.follow,
    );
    _session.follow();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _session.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _tap(int grid, (int, int) square) async {
    if (!_quantum) return _session.play(grid, square);
    // Quantum marks only go on empty squares.
    final board = _session.game!.wholeGrids[grid];
    if (board.cells.containsKey(square)) return;
    final first = _first;
    if (first == null || first == square) {
      setState(() => _first = first == null ? square : null);
      return;
    }
    setState(() {
      _first = null;
      _quantum = false;
    });
    await _session.play(grid, first, second: square);
  }

  Future<void> _observe() async {
    setState(() {
      _first = null;
      _quantum = false;
    });
    await _session.observe();
  }

  String _status(GameSnapshot? game) {
    if (game == null) return 'Loading…';
    if (_session.busy) return 'Sending…';
    if (!_session.yourTurn) return game.status;
    if (!_quantum) return 'Your turn';
    return _first == null
        ? 'Pick the first of two empty squares'
        : 'Pick the second square';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _session,
    builder: (context, _) {
      final theme = Theme.of(context);
      final game = _session.game;
      final problem = _session.problem;
      return Scaffold(
        appBar: AppBar(
          leading: CloseButton(onPressed: () => Navigator.of(context).pop()),
          title: Text(widget.link.kind.title),
          actions: [
            IconButton(
              tooltip: 'Open in browser',
              icon: const Icon(Icons.open_in_new_outlined),
              onPressed: () =>
                  UrlLauncher(context, widget.link.page.toString()).launchUrl(),
            ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              spacing: 12,
              children: [
                if (game != null) GamePlayers(game, you: _session.seat),
                Expanded(
                  child: game == null
                      ? const SizedBox.shrink()
                      : _PlayBoard(
                          game.wholeGrids,
                          onTap: _session.yourTurn ? _tap : null,
                          picked: _first,
                        ),
                ),
                Text(_status(game), style: theme.textTheme.titleMedium),
                if (problem != null)
                  Text(
                    problem,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                if (_session.canJoin) ...[
                  GameNameField(
                    controller: _name,
                    suggestion: widget.suggestedName,
                  ),
                  ListenableBuilder(
                    listenable: _name,
                    builder: (context, _) => FilledButton(
                      onPressed: _name.text.trim().isEmpty
                          ? null
                          : () => _session.join(_name.text.trim()),
                      child: const Text('Join'),
                    ),
                  ),
                ],
                if (widget.link.kind == GameKind.qttt && _session.yourTurn)
                  _QuantumMoves(
                    quantum: _quantum,
                    onChanged: (quantum) => setState(() {
                      _quantum = quantum;
                      _first = null;
                    }),
                    onObserve: _session.canObserve ? _observe : null,
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _QuantumMoves extends StatelessWidget {
  final bool quantum;
  final void Function(bool quantum) onChanged;
  final VoidCallback? onObserve;

  const _QuantumMoves({
    required this.quantum,
    required this.onChanged,
    required this.onObserve,
  });

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 12,
    runSpacing: 8,
    children: [
      SegmentedButton(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(
            value: false,
            label: Text('Place'),
            tooltip: 'Take one square for good',
          ),
          ButtonSegment(
            value: true,
            label: Text('Quantum'),
            tooltip: 'Mark two squares that may become yours',
          ),
        ],
        selected: {quantum},
        onSelectionChanged: (selected) => onChanged(selected.single),
      ),
      Tooltip(
        message: 'Settle every quantum square at random',
        child: OutlinedButton(
          onPressed: onObserve,
          child: const Text('Observe'),
        ),
      ),
    ],
  );
}

/// The board at a size for fingers. A large one gets smaller squares first,
/// then scrolls. It also zooms.
class _PlayBoard extends StatelessWidget {
  final List<GameGrid> grids;
  final void Function(int grid, (int, int) square)? onTap;
  final (int, int)? picked;

  const _PlayBoard(this.grids, {required this.onTap, required this.picked});

  static const _cell = 44.0;
  static const _smallestCell = 26.0;

  @override
  Widget build(BuildContext context) {
    final onTap = this.onTap;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (grids.length > 1) {
          return SingleChildScrollView(
            child: Center(
              child: Wrap(
                spacing: 16,
                runSpacing: 16,
                alignment: WrapAlignment.center,
                children: [
                  for (var i = 0; i < grids.length; i++)
                    GameGridView(
                      grids[i],
                      cellSize: _cell,
                      onTap: onTap == null
                          ? null
                          : (square) => onTap(i, square),
                    ),
                ],
              ),
            ),
          );
        }
        final grid = grids.single;
        final cell = min(
          constraints.maxWidth / grid.columns,
          constraints.maxHeight / grid.rows,
        ).clamp(_smallestCell, _cell);
        return ClipRect(
          child: InteractiveViewer(
            constrained: false,
            minScale: 0.3,
            maxScale: 2,
            child: SizedBox(
              width: max(constraints.maxWidth, grid.columns * cell),
              height: max(constraints.maxHeight, grid.rows * cell),
              child: Center(
                child: GameGridView(
                  grid,
                  cellSize: cell,
                  picked: picked,
                  onTap: onTap == null ? null : (square) => onTap(0, square),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
