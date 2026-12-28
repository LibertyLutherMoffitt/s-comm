// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/s_comm/game_cards/acquire_game.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_session.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Who to play against, in the games with accounts.
class GameOpponents {
  /// People in the chat, by Matrix ID.
  final Set<String> picked;

  /// Names on the site.
  final List<String> named;
  final int computers;

  const GameOpponents({
    this.picked = const {},
    this.named = const [],
    this.computers = 0,
  });

  /// Whether [kind] can be played with this many.
  bool suit(GameKind kind) {
    final count = picked.length + named.length + computers;
    return kind == GameKind.acquire ? count >= 1 && count <= 5 : count == 1;
  }

  Future<GameLink> start(GameKind kind) => kind == GameKind.acquire
      ? AcquireSession.create(this)
      : GameSession.challenge(kind, this);
}

/// Picks opponents from the people in the chat, or by their names on the site.
class GameOpponentPicker extends StatefulWidget {
  final GameKind kind;
  final Room room;
  final void Function(GameOpponents opponents) onChanged;

  const GameOpponentPicker({
    super.key,
    required this.kind,
    required this.room,
    required this.onChanged,
  });

  @override
  State<GameOpponentPicker> createState() => _GameOpponentPickerState();
}

class _GameOpponentPickerState extends State<GameOpponentPicker> {
  static const _shown = 16;

  final _names = TextEditingController();
  late List<User> _people = _members();
  final _picked = <String>{};
  String _search = '';
  int _computers = 0;

  bool get _several => widget.kind == GameKind.acquire;

  @override
  void initState() {
    super.initState();
    if (widget.room.directChatMatrixID case final friend?) {
      _picked.add('$friend');
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _changed());
    _load();
  }

  @override
  void dispose() {
    _names.dispose();
    super.dispose();
  }

  List<User> _members() =>
      widget.room
          .getParticipants()
          .where((user) => user.id != widget.room.client.userID)
          .toList()
        ..sort(
          (a, b) => a.calcDisplayname().toLowerCase().compareTo(
            b.calcDisplayname().toLowerCase(),
          ),
        );

  Future<void> _load() async {
    try {
      await widget.room.requestParticipants();
    } catch (e, s) {
      Logs().w('Unable to load who is in the chat', e, s);
    }
    if (mounted) setState(() => _people = _members());
  }

  List<String> get _named => [
    for (final name in _names.text.split(RegExp(r'[,\s]+')))
      if (name.isNotEmpty) name,
  ];

  void _changed() {
    if (!mounted) return;
    widget.onChanged(
      GameOpponents(picked: {..._picked}, named: _named, computers: _computers),
    );
  }

  void _pick(String id, bool picked) {
    setState(() {
      if (!_several) {
        _picked.clear();
        _computers = 0;
        _names.clear();
      }
      picked ? _picked.add(id) : _picked.remove(id);
    });
    _changed();
  }

  void _setComputers(int computers) {
    setState(() {
      if (!_several) {
        _picked.clear();
        _names.clear();
      }
      _computers = computers;
    });
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final found = _people
        .where(
          (user) => '${user.calcDisplayname()} ${user.id}'
              .toLowerCase()
              .contains(_search),
        )
        .toList();
    final hidden = max(0, found.length - _shown);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text(
          _several ? 'Opponents' : 'Opponent',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        if (_people.length > _shown)
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Find someone in this chat',
            ),
            onChanged: (text) => setState(() => _search = text.toLowerCase()),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            if (!_several)
              FilterChip(
                avatar: const Icon(Icons.smart_toy_outlined, size: 18),
                showCheckmark: false,
                label: const Text('Computer'),
                selected: _computers > 0,
                onSelected: (on) => _setComputers(on ? 1 : 0),
              ),
            // Those you picked stay in sight.
            for (final user in {
              ..._people.where((user) => _picked.contains(user.id)),
              ...found.take(_shown),
            })
              FilterChip(
                showCheckmark: false,
                label: Text(user.calcDisplayname()),
                selected: _picked.contains(user.id),
                onSelected: (picked) => _pick(user.id, picked),
              ),
            if (hidden > 0) Chip(label: Text('and $hidden more')),
          ],
        ),
        TextField(
          controller: _names,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: _several ? 'Others' : 'Someone else',
            helperText: _several
                ? 'Their rhysfuller.com user names, with commas between'
                : 'Their rhysfuller.com user name',
          ),
          onChanged: (text) {
            if (!_several && text.trim().isNotEmpty) {
              setState(() {
                _picked.clear();
                _computers = 0;
              });
            }
            _changed();
          },
        ),
        if (_several)
          GameNumberTile(
            label: 'Computer players',
            value: _computers,
            from: 0,
            to: 5,
            onChanged: _setComputers,
          ),
      ],
    );
  }
}

class GameNumberTile extends StatelessWidget {
  final String label;
  final int value;
  final int from;
  final int to;
  final void Function(int) onChanged;

  const GameNumberTile({
    super.key,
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
