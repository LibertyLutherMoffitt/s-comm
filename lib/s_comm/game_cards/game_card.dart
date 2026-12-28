// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_board.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_people.dart';
import 'package:fluffychat/s_comm/game_cards/game_play_sheet.dart';
import 'package:fluffychat/s_comm/game_cards/game_seats.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/game_cards/game_state.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/utils/url_launcher.dart';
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
  final Room? room;

  const SCommGameCards({
    super.key,
    required this.text,
    required this.child,
    this.room,
  });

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
            child: SCommGameCard(link, key: ValueKey(link), room: room),
          ),
      ],
    );
  }
}

/// A game's board, whose turn it is and a button to play. It asks the site
/// again every so often while it's on screen and the game goes on.
class SCommGameCard extends StatefulWidget {
  final GameLink link;

  /// The chat it's in, whose people are shown by their Matrix names.
  final Room? room;

  const SCommGameCard(this.link, {super.key, this.room});

  @override
  State<SCommGameCard> createState() => _SCommGameCardState();
}

class _SCommGameCardState extends State<SCommGameCard> {
  static const _fastest = Duration(seconds: 10);
  static const _slowest = Duration(minutes: 2);

  /// The last answers, so a card scrolled back into view shows its board
  /// at once.
  static final _lastStates = <GameLink, GameState>{};
  static const _keep = 50;

  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  Duration _wait = _fastest;
  GameState? _last;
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
    final last = _lastStates[widget.link];
    if (last != null) _show(last);
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _show(GameState state) {
    final json = state.json;
    _game = widget.link.kind.parse!(json).named(
      GamePeople.namesOf(widget.link, json, widget.room),
    );
    _last = state;
  }

  Future<void> _load() async {
    final url = widget.link.state;
    if (url == null || _loading || _gone || (_game?.finished ?? false)) return;
    _timer?.cancel();
    _loading = true;
    String? problem;
    try {
      final state = await GameState.load(widget.link);
      if (!mounted) return;
      final last = _last;
      if (last != null &&
          last.you == state.you &&
          jsonEncode(last.json) == jsonEncode(state.json)) {
        // Nobody has moved: ask less often.
        _wait = _slower(_wait);
      } else {
        _show(state);
        _wait = _fastest;
        _lastStates.remove(widget.link);
        _lastStates[widget.link] = state;
        if (_lastStates.length > _keep) {
          _lastStates.remove(_lastStates.keys.first);
        }
      }
    } on GameApiException catch (e, s) {
      if (!mounted) return;
      // The site says so in JSON. Any other 404 means it doesn't have this
      // kind of board (yet), not that the game is gone.
      if (e.status == 404 && e.json != null) {
        _gone = true;
        problem = 'This game no longer exists';
      } else {
        Logs().w('Unable to load a game card', e, s);
        problem = "Couldn't load the board";
        _wait = _slower(_wait);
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

  Future<void> _open() async {
    if (!widget.link.kind.playsInApp) {
      return UrlLauncher(context, widget.link.page.toString()).launchUrl();
    }
    await GamePlaySheet.open(context, widget.link, room: widget.room);
    if (!mounted) return;
    // Show the moves made there.
    _wait = _fastest;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final game = _game;
    final seat = GameSeats.of(widget.link)?.index ?? _last?.you;
    final problem = _problem;
    final status = widget.link.state == null
        ? 'Open it to see the board'
        : seat != null && seat == game?.turn
        ? 'Your turn'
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
              GamePlayers(game, you: seat),
              // Shrinks to fit narrow bubbles.
              Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: GameBoardPreview(game),
                ),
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
                  onPressed: _open,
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
