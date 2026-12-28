// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_play_sheet.dart';
import 'package:fluffychat/s_comm/game_cards/game_seats.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/game_cards/games_in_chat.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The games going on in a chat, over the top of its messages, with a light
/// when it's your turn. A game's card scrolls away; this stays until the game
/// is over or you hide it.
class SCommGameBar extends StatefulWidget {
  final Room room;
  final Timeline? timeline;

  const SCommGameBar({super.key, required this.room, required this.timeline});

  @override
  State<SCommGameBar> createState() => _SCommGameBarState();
}

typedef _Game = ({GameLink link, GameSnapshot game, bool yourTurn});

class _SCommGameBarState extends State<SCommGameBar> {
  static const _fastest = Duration(seconds: 10);
  static const _slowest = Duration(seconds: 40);

  late final AppLifecycleListener _lifecycle;
  late GamesInChat _games;
  Timer? _timer;
  Duration _wait = _fastest;
  bool _loading = false;
  bool _again = false;
  bool _paused = false;

  /// How each game stood when the site was last asked.
  final Map<GameLink, _Game> _known = {};

  /// Tells the open menu about news.
  final _news = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    _games = GamesInChat(widget.room.id);
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _paused = true;
        _timer?.cancel();
      },
      onShow: () {
        _paused = false;
        _loadSoon();
      },
    );
    SCommSettings.changes.addListener(_settingsChanged);
    GamePlaySheet.closed.addListener(_loadSoon);
    _games.look(widget.timeline?.events ?? const []);
    _load();
  }

  @override
  void didUpdateWidget(SCommGameBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final otherRoom = oldWidget.room.id != widget.room.id;
    if (otherRoom) {
      _games = GamesInChat(widget.room.id);
      _known.clear();
    }
    if (_games.look(widget.timeline?.events ?? const []) || otherRoom) {
      _loadSoon();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    SCommSettings.changes.removeListener(_settingsChanged);
    GamePlaySheet.closed.removeListener(_loadSoon);
    _news.dispose();
    super.dispose();
  }

  late bool _on = SCommSettings.gameCards.value;

  void _settingsChanged() {
    if (_on == SCommSettings.gameCards.value) return;
    setState(() => _on = SCommSettings.gameCards.value);
    _loadSoon();
  }

  void _loadSoon() {
    _wait = _fastest;
    _load();
  }

  Future<void> _load() async {
    _timer?.cancel();
    if (_loading) {
      _again = true;
      return;
    }
    if (!_on || _paused) return;
    final games = _games;
    final links = games.going;
    if (links.isEmpty) return;
    _loading = true;
    final before = _summary;
    await Future.wait([for (final link in links) _ask(games, link)]);
    _loading = false;
    if (!mounted) return;
    if (_summary == before) {
      // Nobody has moved: ask less often.
      _wait = _wait * 2 > _slowest ? _slowest : _wait * 2;
    } else {
      _wait = _fastest;
      setState(() {});
      _news.value++;
    }
    if (_again) {
      _again = false;
      return _load();
    }
    if (!_paused) _timer = Timer(_wait, _load);
  }

  String get _summary => [
    for (final (:link, :game, :yourTurn) in _shown)
      '${link.kind.name}/${link.id} ${game.status} $yourTurn',
  ].join('\n');

  Future<void> _ask(GamesInChat games, GameLink link) async {
    try {
      final (json, you) = await _state(link);
      final game = link.kind.parse!(json);
      if (game.finished) return games.over(link);
      if (!mounted || games != _games) return;
      _known[link] = (
        link: link,
        game: game,
        yourTurn: you != null && you == game.turn,
      );
    } on GameApiException catch (e, s) {
      Logs().w('Unable to load a game for the bar', e, s);
      if (e.status == 404) games.over(link);
    } catch (e, s) {
      // Keeps what it knew, and tries again later.
      Logs().w('Unable to load a game for the bar', e, s);
    }
  }

  /// How a game stands, and which player you are if that's known: from the
  /// seat you took on this device, or for Acquire from your account.
  static Future<(GameJson, int?)> _state(GameLink link) async {
    if (link.kind == GameKind.acquire &&
        !kIsWeb &&
        await SiteAccount.isSignedIn()) {
      try {
        final json = await SiteAccount.get(link.action('state'));
        final names = (json['turn_order'] as List).cast<Object?>();
        final you = names.indexOf(json['me']);
        return (json, you < 0 ? null : you);
      } on SiteSignInNeeded {
        // Anyone can look.
      } on GameApiException catch (e) {
        if (e.status >= 500) rethrow;
      }
    }
    return (await GameApi.get(link.state!), GameSeats.of(link)?.index);
  }

  /// The games to show, those waiting for you first. In a group, not the ones
  /// between others with no place left for you.
  List<_Game> get _shown {
    final games = [
      for (final link in _games.going)
        if (_known[link] case final known?)
          if (widget.room.isDirectChat ||
              !link.kind.hasSeats ||
              known.game.canJoin ||
              GameSeats.of(link) != null)
            known,
    ];
    return [
      ...games.where((game) => game.yourTurn),
      ...games.where((game) => !game.yourTurn),
    ];
  }

  Future<void> _open(BuildContext context, GameLink link) =>
      link.kind.playsInApp
      ? GamePlaySheet.open(context, link)
      : UrlLauncher(context, '${link.page}').launchUrl();

  void _hide(GameLink link) {
    _games.over(link);
    setState(() {});
    _news.value++;
  }

  Future<void> _menu() async {
    final link = await showAdaptiveBottomSheet<GameLink>(
      context: context,
      builder: (context) => Scaffold(
        appBar: AppBar(
          leading: CloseButton(onPressed: () => Navigator.of(context).pop()),
          title: const Text('Games in this chat'),
        ),
        body: ValueListenableBuilder(
          valueListenable: _news,
          builder: (context, _, _) => ListView(
            children: [
              for (final game in _shown)
                ListTile(
                  leading: _Light(on: game.yourTurn),
                  title: Text(game.link.kind.title),
                  subtitle: Text(_status(game)),
                  onTap: () => Navigator.of(context).pop(game.link),
                  trailing: IconButton(
                    tooltip: 'Hide this game',
                    icon: const Icon(Icons.close),
                    onPressed: () => _hide(game.link),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (link != null && mounted) await _open(context, link);
  }

  static String _status(_Game game) =>
      game.yourTurn ? 'Your turn' : game.game.status;

  @override
  Widget build(BuildContext context) {
    final games = _on ? _shown : const <_Game>[];
    if (games.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final first = games.first;
    final alone = games.length == 1;
    final waiting = games.where((game) => game.yourTurn).length;
    final title = alone ? first.link.kind.title : '${games.length} games';
    final status = alone
        ? _status(first)
        : waiting == 0
        ? null
        : waiting == 1
        ? 'Your turn in ${first.link.kind.title}'
        : 'Your turn in $waiting';
    return Center(
      heightFactor: 1,
      child: Container(
        margin: const EdgeInsets.only(left: 12, top: 8, right: 12),
        constraints: BoxConstraints(maxWidth: SCommLook.timelineMaxWidth),
        child: Material(
          color: first.yourTurn
              ? colors.primaryContainer
              : colors.surfaceContainerHighest,
          elevation: 3,
          borderRadius: BorderRadius.circular(AppConfig.borderRadius),
          clipBehavior: Clip.hardEdge,
          child: InkWell(
            onTap: alone ? () => _open(context, first.link) : _menu,
            child: Padding(
              padding: const EdgeInsets.only(left: 14),
              child: Row(
                spacing: 10,
                children: [
                  _Light(on: first.yourTurn),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        text: title,
                        children: [
                          if (status != null)
                            TextSpan(
                              text: ' · $status',
                              style: TextStyle(
                                fontWeight: first.yourTurn
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: first.yourTurn
                            ? colors.onPrimaryContainer
                            : colors.onSurface,
                      ),
                    ),
                  ),
                  alone
                      ? IconButton(
                          tooltip: 'Hide this game',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => _hide(first.link),
                        )
                      : const Padding(
                          padding: EdgeInsets.all(12),
                          child: Icon(Icons.expand_more),
                        ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A game's icon, with a light on it when it's your turn.
class _Light extends StatelessWidget {
  final bool on;

  const _Light({required this.on});

  @override
  Widget build(BuildContext context) => Badge(
    isLabelVisible: on,
    smallSize: 10,
    backgroundColor: Theme.of(context).colorScheme.error,
    child: const Icon(Icons.casino_outlined, size: 20),
  );
}
