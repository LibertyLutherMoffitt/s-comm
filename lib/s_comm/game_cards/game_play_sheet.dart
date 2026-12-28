// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/s_comm/game_cards/acquire_sheet.dart';
import 'package:fluffychat/s_comm/game_cards/game_board.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_session.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/game_cards/senet_house.dart';
import 'package:fluffychat/s_comm/game_cards/site_link.dart';
import 'package:fluffychat/s_comm/game_cards/site_sign_in.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' hide Visibility;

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

  /// The chat it's in, whose people are shown by their Matrix names.
  final Room? room;

  const GamePlaySheet(this.link, {super.key, this.suggestedName, this.room});

  /// Counts the games closed again, where you may have moved.
  static final closed = ValueNotifier(0);

  static Future<void> open(
    BuildContext context,
    GameLink link, {
    Room? room,
  }) async {
    if (link.kind == GameKind.acquire) {
      await showAdaptiveBottomSheet<void>(
        context: context,
        builder: (context) => AcquireSheet(link, room: room),
      );
    } else {
      final name = GameNameField.suggest(Matrix.of(context).client);
      await showAdaptiveBottomSheet<void>(
        context: context,
        builder: (context) =>
            GamePlaySheet(link, suggestedName: name, room: room),
      );
    }
    closed.value++;
  }

  @override
  State<GamePlaySheet> createState() => _GamePlaySheetState();
}

class _GamePlaySheetState extends State<GamePlaySheet> {
  late final _session = GameSession(widget.link, room: widget.room);
  late final AppLifecycleListener _lifecycle;
  final _name = TextEditingController();

  /// In Quantum Tic-Tac-Toe: marking two squares instead of taking one, and
  /// the first of them. In Hnefatafl, the piece to move.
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

  /// Hnefatafl: a piece, then where to. In Senet a throw leaves each piece one
  /// way to go, so the piece is enough.
  Future<void> _tapPiece((int, int) square) async {
    final moves = _session.moves;
    if (moves.any((move) => move.from == square)) {
      if (widget.link.kind == GameKind.senet) {
        return _session.movePiece(
          moves.firstWhere((move) => move.from == square),
        );
      }
      setState(() => _first = _first == square ? null : square);
      return;
    }
    final move = moves
        .where((move) => move.from == _first && move.to == square)
        .firstOrNull;
    setState(() => _first = null);
    if (move != null) await _session.movePiece(move);
  }

  /// The board with the squares to tap marked, in the games with pieces.
  List<GameGrid> _grids(GameSnapshot game) {
    if (!widget.link.kind.needsAccount) return game.wholeGrids;
    final grid = game.grids.single;
    return [
      grid.withPlayable({
        for (final move in _session.moves)
          for (final square in [move.from, if (move.from == _first) ?move.to])
            square: grid.cells[square] ?? const GameCell(),
      }),
    ];
  }

  Future<void> _tap(int grid, (int, int) square) async {
    if (widget.link.kind.needsAccount) return _tapPiece(square);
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
    if (widget.link.kind == GameKind.senet) {
      if (_session.canThrow) return 'Your turn: throw the sticks';
      final thrown = 'You threw ${_session.thrown}';
      return _session.moves.isEmpty
          ? '$thrown, but nothing can move'
          : '$thrown: pick a piece to move';
    }
    if (widget.link.kind == GameKind.hnef) {
      return _first == null ? 'Your turn: pick a piece' : 'Pick where it goes';
    }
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
      final signIn = _session.signIn;
      final client = widget.room?.client;
      final account = widget.link.kind.needsAccount;
      return Scaffold(
        appBar: AppBar(
          leading: CloseButton(onPressed: () => Navigator.of(context).pop()),
          title: Text(widget.link.kind.title),
          actions: [
            if (widget.link.kind == GameKind.senet)
              IconButton(
                tooltip: 'What the symbols mean',
                icon: const Icon(Icons.help_outline),
                onPressed: () => SenetHouse.explain(context),
              ),
            IconButton(
              tooltip: 'Open in browser',
              icon: const Icon(Icons.open_in_new_outlined),
              onPressed: () =>
                  UrlLauncher(context, widget.link.page.toString()).launchUrl(),
            ),
            if (account && signIn == null)
              SiteAccountMenu(onSignOut: _session.signOut),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              spacing: 12,
              children: [
                if (signIn != null)
                  SiteSignInPrompt(
                    what: widget.link.kind.title,
                    possible: signIn.possible,
                    onSignedIn: _session.follow,
                  ),
                if (account && game != null && client != null)
                  SiteLinkPrompt(client: client),
                if (game != null) GamePlayers(game, you: _session.seat),
                Expanded(
                  child: game == null
                      ? const SizedBox.shrink()
                      : _PlayBoard(
                          _grids(game),
                          onTap: _session.yourTurn ? _tap : null,
                          picked: _first,
                        ),
                ),
                if (widget.link.kind == GameKind.senet && game != null)
                  Text(_session.news ?? ''),
                if (signIn == null)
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
                if (widget.link.kind == GameKind.senet &&
                    game != null &&
                    !game.finished)
                  // Keeps its place, so the board doesn't move under a finger.
                  Visibility.maintain(
                    visible:
                        _session.canThrow ||
                        _session.thrown > 0 && _session.moves.isEmpty,
                    child: FilledButton(
                      onPressed: _session.thrown > 0
                          ? _session.skip
                          : _session.throwSticks,
                      child: Text(
                        _session.thrown > 0 ? 'Skip' : 'Throw the sticks',
                      ),
                    ),
                  ),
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
