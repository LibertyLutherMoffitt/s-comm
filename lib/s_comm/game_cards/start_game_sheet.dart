// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/chat/trust_user_key_dialog.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_opponents.dart';
import 'package:fluffychat/s_comm/game_cards/game_play_sheet.dart';
import 'package:fluffychat/s_comm/game_cards/game_session.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:fluffychat/s_comm/game_cards/site_link.dart';
import 'package:fluffychat/s_comm/game_cards/site_sign_in.dart';
import 'package:fluffychat/s_comm/go_secure/chat_actions.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Picks a game, starts it on the site and returns its link.
class StartGameSheet extends StatefulWidget {
  final Room room;
  final Future<String?>? suggestedName;

  const StartGameSheet({super.key, required this.room, this.suggestedName});

  /// Starts a game, sends its link to [room] and opens it. The message is only
  /// the link, so it's a card here and a link to play in other apps.
  static Future<void> start(
    BuildContext context,
    Room room, {
    EventId? threadRootEventId,
  }) async {
    if (!await showTrustUserInRoomDialog(context, room)) return;
    if (!context.mounted ||
        !await goSecureReady(context, room, thread: threadRootEventId)) {
      return;
    }
    if (!context.mounted) return;
    final name = GameNameField.suggest(room.client);
    final link = await showAdaptiveBottomSheet<GameLink>(
      context: context,
      builder: (context) => StartGameSheet(room: room, suggestedName: name),
    );
    if (link == null) return;
    // Sealed if a Go Secure bubble is on.
    Future<void> send() => GoSecure.of(room.client).sendText(
      room,
      link.page.toString(),
      threadRootEventId: threadRootEventId,
    );
    if (!context.mounted) {
      try {
        return await send();
      } on GoSecureException {
        return goSecureKeepAsDraft(
          room,
          link.page.toString(),
          thread: threadRootEventId,
        );
      }
    }
    // ignore: unawaited_futures
    sendOrExplain(context, send);
    await GamePlaySheet.open(context, link, room: room);
  }

  @override
  State<StartGameSheet> createState() => _StartGameSheetState();
}

class _StartGameSheetState extends State<StartGameSheet> {
  final _name = TextEditingController();
  GameOpponents _opponents = const GameOpponents();
  GameKind _kind = GameKind.ttt3d;
  int _players = 2;
  int _winLength = 4;
  SiteSignInNeeded? _signIn;
  bool _busy = false;
  String? _problem;

  static const _about = {
    GameKind.ttt3d: 'Three in a row on three stacked boards',
    GameKind.ttti: 'Four in a row on a board without edges',
    GameKind.qttt: 'Marks that sit on two squares until someone looks',
    GameKind.acquire: 'Found, grow and merge hotel chains',
    GameKind.hnef: 'Vikings: bring the king to a corner, or catch him',
    GameKind.senet: 'Race your pieces off an ancient Egyptian board',
  };

  /// The most players the site allows.
  int get _maxPlayers => switch (_kind) {
    GameKind.ttti => 8,
    GameKind.qttt => 10,
    _ => 2,
  };

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _ready => _kind.needsAccount
      ? _opponents.suit(_kind)
      : _name.text.trim().isNotEmpty;

  /// What the site says about people it doesn't know by their Matrix IDs, with
  /// the names they have here.
  String _notLinked(List<Object?> ids) {
    final names = [
      for (final id in ids)
        widget.room
            .unsafeGetUserFromMemoryOrFallback(UserId('$id'))
            .calcDisplayname(),
    ];
    final one = names.length == 1;
    return "${names.join(' and ')} ${one ? "hasn't" : "haven't"} linked a "
        'Matrix name on rhysfuller.com yet. Type their user name there '
        'instead, or ask them to link it. s-comm offers that to them when '
        'they start a game like this.';
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _problem = null;
      _signIn = null;
    });
    try {
      final link = _kind.needsAccount
          ? await _opponents.start(_kind)
          : await GameSession.create(
              _kind,
              name: _name.text.trim(),
              players: _players,
              winLength: _winLength,
            );
      if (mounted) Navigator.of(context).pop(link);
    } catch (e, s) {
      Logs().w('Unable to start a game', e, s);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _signIn = e is SiteSignInNeeded ? e : null;
        _problem = switch (e) {
          SiteSignInNeeded() => null,
          GameApiException(json: {'not_linked': final List<Object?> ids}) =>
            _notLinked(ids),
          GameApiException(:final status, :final message) when status < 500 =>
            message,
          _ => "Couldn't start the game. Try again.",
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: CloseButton(onPressed: () => Navigator.of(context).pop()),
        title: const Text('Start a game'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final kind in _about.keys)
                  if (kind.playsInApp)
                    ChoiceChip(
                      showCheckmark: false,
                      label: Text(kind.title),
                      selected: kind == _kind,
                      onSelected: (_) => setState(() {
                        _kind = kind;
                        _players = _players.clamp(2, _maxPlayers);
                        _problem = null;
                        _signIn = null;
                      }),
                    ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(_about[_kind]!),
            ),
            if (_maxPlayers > 2)
              GameNumberTile(
                label: 'Players',
                value: _players,
                from: 2,
                to: _maxPlayers,
                onChanged: (value) => setState(() => _players = value),
              ),
            if (_kind == GameKind.qttt)
              GameNumberTile(
                label: 'In a row to win',
                value: _winLength,
                from: 3,
                to: 8,
                onChanged: (value) => setState(() => _winLength = value),
              ),
            const SizedBox(height: 8),
            if (_kind.needsAccount) ...[
              GameOpponentPicker(
                // Starts over where the number of opponents is another.
                key: ValueKey(_kind == GameKind.acquire),
                kind: _kind,
                room: widget.room,
                onChanged: (opponents) =>
                    setState(() => _opponents = opponents),
              ),
              if (_signIn == null) SiteLinkPrompt(client: widget.room.client),
            ] else
              GameNameField(
                controller: _name,
                suggestion: widget.suggestedName,
              ),
            const SizedBox(height: 16),
            if (_problem case final problem?)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  problem,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            if (_signIn case final signIn?)
              SiteSignInPrompt(
                what: _kind.title,
                possible: signIn.possible,
                onSignedIn: _start,
              )
            else
              ListenableBuilder(
                listenable: _name,
                builder: (context, _) => FilledButton(
                  onPressed: _busy || !_ready ? null : _start,
                  child: Text(_busy ? 'Starting…' : 'Start and send'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
