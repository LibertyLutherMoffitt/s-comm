// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/s_comm/daily_games/daily_game.dart';
import 'package:fluffychat/s_comm/daily_games/daily_result.dart';
import 'package:fluffychat/s_comm/daily_games/quotes_round.dart';
import 'package:fluffychat/s_comm/daily_games/wordle_round.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:fluffychat/s_comm/game_cards/site_sign_in.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Today's round of a daily game.
class DailyGamePage extends StatefulWidget {
  final DailyGame game;

  const DailyGamePage(this.game, {super.key});

  @override
  State<DailyGamePage> createState() => _DailyGamePageState();
}

class _DailyGamePageState extends State<DailyGamePage> {
  GameJson? _round;
  bool _busy = false;
  String? _problem;
  SiteSignInNeeded? _signIn;

  /// The site has a new round every day, and your browser may have played.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _refresh();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!_busy) await _run(widget.game.load);
  }

  Future<void> _guess(Object guess) async {
    final date = _round?['date'];
    if (_busy || date is! String) return;
    await _run(() => widget.game.guess(date, guess), after: widget.game.load);
  }

  /// Shows the round [ask] gives. When that fails [after] says how things are
  /// now, as a guess may have counted although its answer got lost.
  Future<void> _run(
    Future<GameJson> Function() ask, {
    Future<GameJson> Function()? after,
  }) async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    GameJson? round;
    String? problem;
    SiteSignInNeeded? signIn;
    try {
      round = await ask();
    } catch (e, s) {
      Logs().w('s-comm: no answer from ${widget.game.title}', e, s);
      if (e is SiteSignInNeeded) signIn = e;
      problem = e is GameApiException
          ? e.message
          : "Couldn't reach rhysfuller.com";
      if (after != null && signIn == null) {
        try {
          round = await after();
        } catch (e, s) {
          Logs().w('s-comm: ${widget.game.title} is unknown now', e, s);
          if (e is SiteSignInNeeded) signIn = e;
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _round = round;
      _problem = signIn == null ? problem : null;
      _signIn = signIn;
    });
  }

  Future<void> _signOut() async {
    await SiteAccount.signOut();
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final round = _round;
    return Scaffold(
      appBar: AppBar(
        leading: Center(
          child: FluffyThemes.isColumnMode(context)
              ? CloseButton(onPressed: () => context.go('/rooms'))
              : BackButton(onPressed: () => context.go('/rooms')),
        ),
        title: Text(widget.game.title),
        actions: [
          IconButton(
            tooltip: 'Open in browser',
            icon: const Icon(Icons.open_in_new_outlined),
            onPressed: () =>
                UrlLauncher(context, widget.game.page.toString()).launchUrl(),
          ),
          if (_signIn == null) SiteAccountMenu(onSignOut: _signOut),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.only(left: 12, right: 12, bottom: 12),
              child: Column(
                spacing: 8,
                children: [
                  // Keeps its place, so nothing jumps when there's a problem.
                  SizedBox(
                    height: 24,
                    child: Text(
                      _problem ?? '',
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                  Expanded(
                    child: _Content(
                      game: widget.game,
                      round: round,
                      signIn: _signIn,
                      busy: _busy,
                      onGuess: _guess,
                      onRefresh: _refresh,
                    ),
                  ),
                  if (round != null)
                    if (DailyResult.ofRound(widget.game, round)
                        case final DailyResult result)
                      DailyResultButton(result),
                  if (round?['stats'] case final GameJson stats)
                    Text(
                      'Played ${stats['played']} · Won ${stats['won']} · '
                      'Streak ${stats['current_streak']} '
                      '(best ${stats['best_streak']})',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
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

/// The round, or what stands in its way.
class _Content extends StatelessWidget {
  final DailyGame game;
  final GameJson? round;
  final SiteSignInNeeded? signIn;
  final bool busy;
  final void Function(Object guess) onGuess;
  final VoidCallback onRefresh;

  const _Content({
    required this.game,
    required this.round,
    required this.signIn,
    required this.busy,
    required this.onGuess,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final signIn = this.signIn;
    final round = this.round;
    if (signIn != null) {
      return Center(
        child: SiteSignInPrompt(
          what: game.title,
          possible: signIn.possible,
          onSignedIn: onRefresh,
        ),
      );
    }
    if (round == null) {
      return Center(
        child: busy
            ? const CircularProgressIndicator()
            : FilledButton(
                onPressed: onRefresh,
                child: const Text('Try again'),
              ),
      );
    }
    if (round['skipped'] == true) {
      return const Center(
        child: Text(
          "Today's Wordle is called off. Your streak is safe.",
          textAlign: TextAlign.center,
        ),
      );
    }
    // A new day starts with a clean slate.
    final key = ValueKey(round['date']);
    return switch (game) {
      DailyGame.wordle => WordleRound(
        round,
        key: key,
        busy: busy,
        onGuess: onGuess,
      ),
      DailyGame.quotes => QuotesRound(
        round,
        key: key,
        onGuess: busy ? null : onGuess,
      ),
    };
  }
}
