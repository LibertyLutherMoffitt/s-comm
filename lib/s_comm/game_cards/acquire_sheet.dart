// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/s_comm/game_cards/acquire_game.dart';
import 'package:fluffychat/s_comm/game_cards/game_board.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/site_link.dart';
import 'package:fluffychat/s_comm/game_cards/site_sign_in.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Plays Acquire without leaving the chat.
class AcquireSheet extends StatefulWidget {
  final GameLink link;

  /// The chat it's in, whose people are shown by their Matrix names.
  final Room? room;

  const AcquireSheet(this.link, {super.key, this.room});

  @override
  State<AcquireSheet> createState() => _AcquireSheetState();
}

class _AcquireSheetState extends State<AcquireSheet> {
  late final _session = AcquireSession(widget.link, room: widget.room);
  late final AppLifecycleListener _lifecycle;
  String? _tile;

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
    super.dispose();
  }

  void _pick(String tile) =>
      setState(() => _tile = _tile == tile ? null : tile);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _session,
    builder: (context, _) {
      final state = _session.state;
      final signIn = _session.signIn;
      final problem = _session.problem;
      return Scaffold(
        appBar: AppBar(
          leading: CloseButton(onPressed: () => Navigator.of(context).pop()),
          title: const Text('Acquire'),
          actions: [
            IconButton(
              tooltip: 'Open in browser',
              icon: const Icon(Icons.open_in_new_outlined),
              onPressed: () =>
                  UrlLauncher(context, widget.link.page.toString()).launchUrl(),
            ),
            if (signIn == null) SiteAccountMenu(onSignOut: _session.signOut),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (state != null)
                if (widget.room?.client case final client?)
                  SiteLinkPrompt(client: client),
              if (signIn != null)
                SiteSignInPrompt(
                  what: 'Acquire',
                  possible: signIn.possible,
                  onSignedIn: _session.follow,
                )
              else if (state != null)
                _Table(
                  session: _session,
                  state: state,
                  tile: state.hand.contains(_tile) ? _tile : null,
                  onPick: _pick,
                )
              else if (problem == null)
                const Center(child: Text('Loading…')),
              if (problem != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    problem,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// The whole game: the board, what you can do, the chains and the players.
class _Table extends StatelessWidget {
  final AcquireSession session;
  final AcquireState state;
  final String? tile;
  final void Function(String tile) onPick;

  const _Table({
    required this.session,
    required this.state,
    required this.tile,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final tile = this.tile;
    final theme = Theme.of(context);
    final placing = state.yourTurn && state.phase == 'place' && !session.busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) => Center(
            child: GameGridView(
              state.grid,
              cellSize: min(constraints.maxWidth / 12, 36).floorToDouble(),
              picked: tile == null ? null : AcquireState.squareOf(tile),
              onTap: !placing
                  ? null
                  : (square) => onPick(
                      state.hand.firstWhere(
                        (tile) => AcquireState.squareOf(tile) == square,
                      ),
                    ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          session.busy
              ? 'Sending…'
              : state.yourTurn
              ? _yourTurn[state.phase] ?? 'Your turn'
              : state.status,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (!state.game.finished)
          // Starts afresh with every step of the game.
          IgnorePointer(
            ignoring: session.busy,
            child: _Move(
              key: ValueKey((
                state.phase,
                state.yourTurn,
                state.merger?.gone.name,
              )),
              session: session,
              state: state,
              tile: tile,
              onPick: onPick,
            ),
          ),
        const Divider(height: 32),
        for (final chain in state.chains) _ChainTile(chain),
        const SizedBox(height: 8),
        for (final (i, player) in state.game.players.indexed)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(
              i == state.you
                  ? '${state.nameOf(player)} (you)'
                  : state.nameOf(player),
              style: i == state.game.turn
                  ? const TextStyle(fontWeight: FontWeight.bold)
                  : null,
            ),
            trailing: Text(switch (state.moneyOf(player.name)) {
              final money? => _dollars(money),
              null => 'hidden',
            }),
          ),
      ],
    );
  }

  static const _yourTurn = {
    'place': 'Your turn: place a tile',
    'buy': 'Your turn: buy up to 3 shares',
    'merger_choice': 'Choose the chain that survives',
    'merger_resolve': 'Decide about your shares',
  };
}

String _dollars(int amount) => '\$$amount';

/// What you can do now.
class _Move extends StatelessWidget {
  final AcquireSession session;
  final AcquireState state;
  final String? tile;
  final void Function(String tile) onPick;

  const _Move({
    super.key,
    required this.session,
    required this.state,
    required this.tile,
    required this.onPick,
  });

  Future<void> _end(BuildContext context) async {
    final answer = await showOkCancelAlertDialog(
      context: context,
      title: 'End the game?',
      message: 'All shares are sold and the richest player wins.',
      okLabel: 'End the game',
      cancelLabel: 'Keep playing',
    );
    if (answer == OkCancelResult.ok) await session.end();
  }

  @override
  Widget build(BuildContext context) {
    final merger = state.merger;
    return Column(
      spacing: 8,
      children: [
        if (!state.yourTurn || state.phase == 'place')
          _Hand(
            state: state,
            tile: tile,
            onPick: state.yourTurn ? onPick : null,
          ),
        if (state.yourTurn)
          switch (state.phase) {
            'place' when tile != null => _Place(session, state, tile!),
            'buy' => _Buy(session, state),
            'merger_choice' => _ChainButtons(
              state.tied,
              onPressed: session.chooseSurvivor,
            ),
            'merger_resolve' when merger != null => _Merge(session, merger),
            _ => const SizedBox.shrink(),
          },
        if (state.canEnd)
          TextButton(
            onPressed: () => _end(context),
            child: const Text('End the game'),
          ),
      ],
    );
  }
}

class _Hand extends StatelessWidget {
  final AcquireState state;
  final String? tile;
  final void Function(String tile)? onPick;

  const _Hand({required this.state, required this.tile, required this.onPick});

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 8,
    runSpacing: 4,
    children: [
      for (final tile in state.hand)
        ChoiceChip(
          label: Text(tile),
          showCheckmark: false,
          selected: tile == this.tile,
          onSelected: onPick == null ? null : (_) => onPick!(tile),
        ),
    ],
  );
}

class _Place extends StatelessWidget {
  final AcquireSession session;
  final AcquireState state;
  final String tile;

  const _Place(this.session, this.state, this.tile);

  @override
  Widget build(BuildContext context) {
    final effect = state.effectOf(tile);
    return Column(
      spacing: 8,
      children: [
        Text(
          effect == TileEffect.found
              ? '$tile founds a chain. Which one?'
              : '$tile: ${effect.description}',
        ),
        switch (effect) {
          TileEffect.found => _ChainButtons(
            state.unfounded,
            onPressed: (chain) => session.place(tile, chain),
          ),
          TileEffect.unplayable => FilledButton.tonal(
            onPressed: () => session.discard(tile),
            child: Text('Swap $tile for another tile'),
          ),
          _ => FilledButton(
            onPressed: () => session.place(tile),
            child: Text('Place $tile'),
          ),
        },
      ],
    );
  }
}

class _ChainButtons extends StatelessWidget {
  final List<AcquireChain> chains;
  final void Function(String chain) onPressed;

  const _ChainButtons(this.chains, {required this.onPressed});

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 8,
    runSpacing: 4,
    children: [
      for (final chain in chains)
        ActionChip(
          avatar: _Dot(chain),
          label: Text(chain.name),
          onPressed: () => onPressed(chain.name),
        ),
    ],
  );
}

class _Buy extends StatefulWidget {
  final AcquireSession session;
  final AcquireState state;

  const _Buy(this.session, this.state);

  @override
  State<_Buy> createState() => _BuyState();
}

class _BuyState extends State<_Buy> {
  final _shares = <String, int>{};

  @override
  Widget build(BuildContext context) {
    final chains = widget.state.chains;
    final count = _shares.values.fold(0, (sum, shares) => sum + shares);
    final cost = chains.fold(
      0,
      (sum, chain) => sum + chain.price * (_shares[chain.name] ?? 0),
    );
    final money = widget.state.money - cost;
    return Column(
      children: [
        for (final chain in chains)
          _Stepper(
            leading: _Dot(chain),
            label: chain.name,
            detail: '${_dollars(chain.price)}, ${chain.left} left',
            value: _shares[chain.name] ?? 0,
            max:
                count < 3 &&
                    chain.price <= money &&
                    (_shares[chain.name] ?? 0) < chain.left
                ? 3
                : _shares[chain.name] ?? 0,
            onChanged: (shares) => setState(() => _shares[chain.name] = shares),
          ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: () => widget.session.buy({
            for (final MapEntry(key: chain, value: shares) in _shares.entries)
              if (shares > 0) chain: shares,
          }),
          child: Text(
            count == 0
                ? 'End turn without buying'
                : 'Buy for ${_dollars(cost)} and end turn',
          ),
        ),
      ],
    );
  }
}

class _Merge extends StatefulWidget {
  final AcquireSession session;
  final AcquireMerger merger;

  const _Merge(this.session, this.merger);

  @override
  State<_Merge> createState() => _MergeState();
}

class _MergeState extends State<_Merge> {
  int _sell = 0;
  int _trade = 0;

  @override
  Widget build(BuildContext context) {
    final merger = widget.merger;
    final AcquireMerger(:gone, :survivor) = merger;
    final keep = gone.yours - _sell - _trade;
    return Column(
      children: [
        Text(
          '${survivor.name} takes over ${gone.name}. '
          'You have ${gone.yours} shares of ${gone.name}.',
          textAlign: TextAlign.center,
        ),
        _Stepper(
          label: 'Sell',
          detail: '${_dollars(gone.price)} each',
          value: _sell,
          max: gone.yours - _trade,
          onChanged: (sell) => setState(() => _sell = sell),
        ),
        _Stepper(
          label: 'Trade',
          detail: '2 for 1 share of ${survivor.name}',
          value: _trade,
          step: 2,
          max: merger.maxTrade(_sell),
          onChanged: (trade) => setState(() => _trade = trade),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: () => widget.session.decideMerger(
            sell: _sell,
            trade: _trade,
            keep: keep,
          ),
          child: Text(keep == 0 ? 'Confirm' : 'Confirm and keep $keep'),
        ),
      ],
    );
  }
}

class _Stepper extends StatelessWidget {
  final Widget? leading;
  final String label;
  final String detail;
  final int value;
  final int max;
  final int step;
  final void Function(int value) onChanged;

  const _Stepper({
    this.leading,
    required this.label,
    required this.detail,
    required this.value,
    required this.max,
    this.step = 1,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    leading: leading,
    minLeadingWidth: 0,
    title: Text(label),
    subtitle: Text(detail),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Fewer: $label',
          icon: const Icon(Icons.remove),
          onPressed: value == 0 ? null : () => onChanged(value - step),
        ),
        Text('$value'),
        IconButton(
          tooltip: 'More: $label',
          icon: const Icon(Icons.add),
          onPressed: value + step > max ? null : () => onChanged(value + step),
        ),
      ],
    ),
  );
}

class _Dot extends StatelessWidget {
  final AcquireChain chain;

  const _Dot(this.chain);

  @override
  Widget build(BuildContext context) =>
      Icon(Icons.circle, size: 16, color: Color(chain.color));
}

class _ChainTile extends StatelessWidget {
  final AcquireChain chain;

  const _ChainTile(this.chain);

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    leading: _Dot(chain),
    minLeadingWidth: 0,
    title: Text(chain.name),
    subtitle: Text(
      '${chain.size} tiles${chain.safe ? ' (safe)' : ''}, '
      '${_dollars(chain.price)} a share',
    ),
    trailing: Text('You have ${chain.yours}'),
  );
}
