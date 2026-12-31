// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_play_sheet.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:fluffychat/s_comm/game_cards/site_sign_in.dart';
import 'package:fluffychat/s_comm/games_page/my_games.dart';
import 'package:fluffychat/s_comm/rail_item.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// All your games, those waiting for you first.
class GamesPage extends StatefulWidget {
  static const route = '/rooms/games';

  /// The [GameLink.name] of a game to open right away.
  final String? open;

  const GamesPage({super.key, this.open});

  @override
  State<GamesPage> createState() => _GamesPageState();
}

class _GamesPageState extends State<GamesPage> {
  @override
  void initState() {
    super.initState();
    _openWanted();
  }

  @override
  void didUpdateWidget(GamesPage old) {
    super.didUpdateWidget(old);
    if (old.open != widget.open) _openWanted();
  }

  void _openWanted() {
    final link = GameLink.named(widget.open ?? '');
    if (link == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final room = MyGames.instance.games
          .where((game) => game.link == link)
          .firstOrNull
          ?.room;
      await _open(link, room);
      // So the same game can be opened from the Home screen again.
      if (mounted) context.go(GamesPage.route);
    });
  }

  Future<void> _open(GameLink link, Room? room) => link.kind.playsInApp
      ? GamePlaySheet.open(context, link, room: room)
      : UrlLauncher(context, '${link.page}').launchUrl();

  Future<void> _refresh() =>
      MyGames.instance.refresh(Matrix.of(context).widget.clients);

  Future<void> _signOut() async {
    await SiteAccount.signOut();
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: MyGames.instance,
    builder: (context, _) {
      final theme = Theme.of(context);
      final mine = MyGames.instance;
      final signIn = mine.signIn;
      return Scaffold(
        appBar: AppBar(
          leading: Center(
            child: FluffyThemes.isColumnMode(context)
                ? CloseButton(onPressed: () => context.go('/rooms'))
                : BackButton(onPressed: () => context.go('/rooms')),
          ),
          title: const Text('Games'),
          actions: [
            IconButton(
              tooltip: 'Look again',
              icon: const Icon(Icons.refresh_outlined),
              onPressed: _refresh,
            ),
            if (mine.loaded && signIn == null)
              SiteAccountMenu(onSignOut: _signOut),
          ],
        ),
        body: SafeArea(
          child: _KeepGamesFresh(
            every: const Duration(seconds: 30),
            child: !mine.loaded
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _refresh,
                    child: ListView(
                      children: [
                        if (signIn != null)
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: SiteSignInPrompt(
                              what: 'Acquire, Hnefatafl and Senet',
                              several: true,
                              possible: signIn.possible,
                              onSignedIn: _refresh,
                            ),
                          ),
                        if (mine.games.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'No games going on. Start one from S-Comm '
                              'Extras in the + menu of a chat.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        for (final game in mine.games)
                          ListTile(
                            key: ValueKey(game.link),
                            leading: Badge(
                              isLabelVisible: game.yourTurn,
                              smallSize: 10,
                              backgroundColor: theme.colorScheme.error,
                              child: const Icon(Icons.casino_outlined),
                            ),
                            title: Text(
                              [
                                game.link.kind.title,
                                if (game.against.isNotEmpty) game.against,
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              game.status,
                              style: game.yourTurn
                                  ? TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: theme.colorScheme.primary,
                                    )
                                  : null,
                            ),
                            trailing: IconButton(
                              tooltip: 'Take it off this list',
                              icon: const Icon(Icons.close),
                              onPressed: () => mine.hide(game.link),
                            ),
                            onTap: () async {
                              await _open(game.link, game.room);
                              if (mounted) await _refresh();
                            },
                          ),
                        if (mine.incomplete)
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              "Some games couldn't be loaded.",
                              textAlign: TextAlign.center,
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ),
      );
    },
  );
}

/// Asks about the games now and [every] so often, while it's on screen.
class _KeepGamesFresh extends StatefulWidget {
  final Duration every;
  final Widget child;

  const _KeepGamesFresh({required this.every, required this.child});

  @override
  State<_KeepGamesFresh> createState() => _KeepGamesFreshState();
}

class _KeepGamesFreshState extends State<_KeepGamesFresh> {
  late final AppLifecycleListener _lifecycle;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () => _timer?.cancel(),
      onShow: _start,
    );
    // Not while the page is being built, as it may already know the answer.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(widget.every, (_) => _refresh());
    _refresh();
  }

  void _refresh() =>
      MyGames.instance.refresh(Matrix.of(context).widget.clients);

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The Games page in the rail with the spaces, with a light while a game waits
/// for you. Nothing while it's off.
class SCommGamesRailItem extends StatelessWidget {
  const SCommGamesRailItem({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: SCommSettings.changes,
    builder: (context, _, _) => !SCommSettings.gamesPage.value
        ? const SizedBox.shrink()
        : _KeepGamesFresh(
            every: const Duration(minutes: 3),
            child: ListenableBuilder(
              listenable: MyGames.instance,
              builder: (context, _) => SCommRailItem(
                path: GamesPage.route,
                title: 'Games',
                icon: Icons.casino_outlined,
                light: MyGames.instance.waiting > 0,
              ),
            ),
          ),
  );
}
