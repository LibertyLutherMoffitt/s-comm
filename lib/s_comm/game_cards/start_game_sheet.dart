// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/chat/trust_user_key_dialog.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_play_sheet.dart';
import 'package:fluffychat/s_comm/game_cards/game_session.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Picks a game, starts it on the site and returns its link.
class StartGameSheet extends StatefulWidget {
  final Future<String?>? suggestedName;

  const StartGameSheet({super.key, this.suggestedName});

  /// Starts a game, sends its link to [room] and opens it. The message is only
  /// the link, so it's a card here and a link to play in other apps.
  static Future<void> start(
    BuildContext context,
    Room room, {
    EventId? threadRootEventId,
  }) async {
    if (!await showTrustUserInRoomDialog(context, room)) return;
    if (!context.mounted) return;
    final name = GameNameField.suggest(room.client);
    final link = await showAdaptiveBottomSheet<GameLink>(
      context: context,
      builder: (context) => StartGameSheet(suggestedName: name),
    );
    if (link == null) return;
    // ignore: unawaited_futures
    room.sendTextEvent(
      link.page.toString(),
      threadRootEventId: threadRootEventId,
    );
    if (!context.mounted) return;
    await GamePlaySheet.open(context, link);
  }

  @override
  State<StartGameSheet> createState() => _StartGameSheetState();
}

class _StartGameSheetState extends State<StartGameSheet> {
  final _name = TextEditingController();
  GameKind _kind = GameKind.ttt3d;
  int _players = 2;
  int _winLength = 4;
  bool _busy = false;
  String? _problem;

  static const _about = {
    GameKind.ttt3d: 'Three in a row on three stacked boards',
    GameKind.ttti: 'Four in a row on a board without edges',
    GameKind.qttt: 'Marks that sit on two squares until someone looks',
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

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final link = await GameSession.create(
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
        _problem = "Couldn't start the game. Try again.";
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
            for (final MapEntry(key: kind, value: about) in _about.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  kind == _kind
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: kind == _kind ? theme.colorScheme.primary : null,
                ),
                title: Text(kind.title),
                subtitle: Text(about),
                selected: kind == _kind,
                onTap: () => setState(() {
                  _kind = kind;
                  _players = _players.clamp(2, _maxPlayers);
                }),
              ),
            if (_maxPlayers > 2)
              _NumberTile(
                label: 'Players',
                value: _players,
                from: 2,
                to: _maxPlayers,
                onChanged: (value) => setState(() => _players = value),
              ),
            if (_kind == GameKind.qttt)
              _NumberTile(
                label: 'In a row to win',
                value: _winLength,
                from: 3,
                to: 8,
                onChanged: (value) => setState(() => _winLength = value),
              ),
            const SizedBox(height: 8),
            GameNameField(controller: _name, suggestion: widget.suggestedName),
            const SizedBox(height: 16),
            if (_problem case final problem?)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  problem,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            ListenableBuilder(
              listenable: _name,
              builder: (context, _) => FilledButton(
                onPressed: _busy || _name.text.trim().isEmpty ? null : _start,
                child: Text(_busy ? 'Starting…' : 'Start and send'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NumberTile extends StatelessWidget {
  final String label;
  final int value;
  final int from;
  final int to;
  final void Function(int) onChanged;

  const _NumberTile({
    required this.label,
    required this.value,
    required this.from,
    required this.to,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    trailing: DropdownButton<int>(
      value: value,
      items: [
        for (var i = from; i <= to; i++)
          DropdownMenuItem(value: i, child: Text('$i')),
      ],
      onChanged: (value) => onChanged(value!),
    ),
  );
}
