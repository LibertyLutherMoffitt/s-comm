// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/keys/history.dart';
import 'package:fluffychat/s_comm/keys/room_list.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

enum RoomSwitcherFilter { all, dms, groups, spaces }

/// Ctrl+K: type part of a room's name, then Enter. Arrow keys, Tab,
/// Ctrl+N/P and Ctrl+J/K move the highlight.
Future<void> showRoomSwitcher(
  BuildContext context,
  Client client, {
  RoomSwitcherFilter filter = RoomSwitcherFilter.all,
}) async {
  final room = await showDialog<Room>(
    context: context,
    builder: (_) => _RoomSwitcher(client: client, filter: filter),
  );
  if (room == null || !context.mounted) return;
  if (room.isSpace) {
    SCommHistory.openSpace(context, room.id, keepChat: false);
    return;
  }
  context.go('/rooms/${room.id}');
}

/// Opens the room [offset] places after the current one in the room list as
/// it is shown: in the open space, with the filter and hidden rooms.
void switchRoomBy(
  BuildContext context,
  Client client,
  String? currentRoomId,
  int offset,
) {
  final rooms = (SCommRoomList.shownRooms ?? _defaultRooms(client))
      .where((r) => !r.isSpace && r.membership == Membership.join)
      .toList();
  if (rooms.isEmpty) return;
  final index = rooms.indexWhere((r) => r.id == currentRoomId);
  final next = index == -1
      ? (offset > 0 ? 0 : rooms.length - 1)
      : (index + offset) % rooms.length;
  context.go('/rooms/${rooms[next].id}');
  // The list follows, also past its top or bottom edge, if it's shown.
  if (SCommRoomList.isShown) SCommRoomList.reveal(rooms[next].id);
}

/// What the room list shows when it opens, without a filter.
List<Room> _defaultRooms(Client client) {
  if (!AppSettings.hideRoomsInSpaces.value) return client.rooms;
  final inSpaces = {
    for (final space in client.rooms.where((r) => r.isSpace))
      for (final child in space.spaceChildren) ?child.roomId,
  };
  return client.rooms.where((r) => !inSpaces.contains(r.id)).toList();
}

class _RoomSwitcher extends StatefulWidget {
  final Client client;
  final RoomSwitcherFilter filter;

  const _RoomSwitcher({required this.client, required this.filter});

  @override
  State<_RoomSwitcher> createState() => _RoomSwitcherState();
}

class _RoomSwitcherState extends State<_RoomSwitcher> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  int _highlight = 0;

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool _matchesFilter(Room room) => switch (widget.filter) {
    RoomSwitcherFilter.all => true,
    RoomSwitcherFilter.dms => room.isDirectChat,
    RoomSwitcherFilter.groups => !room.isDirectChat && !room.isSpace,
    RoomSwitcherFilter.spaces => room.isSpace,
  };

  List<(Room, String)> _results(L10n l10n) {
    final query = _query.text.toLowerCase().trim();
    final rooms = widget.client.rooms
        .where((r) => r.membership == Membership.join && _matchesFilter(r))
        .map((r) => (r, r.sCommDisplayname(MatrixLocals(l10n))))
        .where(
          (entry) =>
              query.isEmpty ||
              entry.$2.toLowerCase().contains(query) ||
              (entry.$1.canonicalAlias.toLowerCase().contains(query)),
        )
        .toList();
    if (query.isNotEmpty) {
      // Names that start with the query first.
      rooms.sort((a, b) {
        final aStarts = a.$2.toLowerCase().startsWith(query) ? 0 : 1;
        final bStarts = b.$2.toLowerCase().startsWith(query) ? 0 : 1;
        return aStarts.compareTo(bStarts);
      });
    }
    return rooms;
  }

  void _move(int delta, int count) {
    if (count == 0) return;
    setState(() => _highlight = (_highlight + delta) % count);
    final offset = _highlight * 56.0;
    if (_scroll.hasClients) {
      _scroll.jumpTo(
        offset.clamp(0, _scroll.position.maxScrollExtent).toDouble(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final results = _results(l10n);
    if (_highlight >= results.length) _highlight = 0;
    void open() {
      if (results.isEmpty) return;
      Navigator.of(context).pop(results[_highlight].$1);
    }

    final title = switch (widget.filter) {
      RoomSwitcherFilter.all => 'Jump to a room',
      RoomSwitcherFilter.dms => 'Jump to a direct message',
      RoomSwitcherFilter.groups => 'Jump to a group',
      RoomSwitcherFilter.spaces => 'Jump to a space',
    };

    return Dialog(
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.fromLTRB(16, 64, 16, 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 480),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.of(context).pop(),
            const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                _move(1, results.length),
            const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                _move(-1, results.length),
            const SingleActivator(LogicalKeyboardKey.tab): () =>
                _move(1, results.length),
            const SingleActivator(LogicalKeyboardKey.tab, shift: true): () =>
                _move(-1, results.length),
            const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
                _move(1, results.length),
            const SingleActivator(LogicalKeyboardKey.keyP, control: true): () =>
                _move(-1, results.length),
            const SingleActivator(LogicalKeyboardKey.keyJ, control: true): () =>
                _move(1, results.length),
            const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
                _move(-1, results.length),
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  controller: _query,
                  autofocus: true,
                  onChanged: (_) => setState(() => _highlight = 0),
                  onSubmitted: (_) => open(),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_outlined),
                    hintText: title,
                  ),
                ),
              ),
              Flexible(
                child: ListView.builder(
                  controller: _scroll,
                  shrinkWrap: true,
                  itemExtent: 56,
                  itemCount: results.length,
                  itemBuilder: (context, i) {
                    final (room, name) = results[i];
                    return ListTile(
                      selected: i == _highlight,
                      leading: Avatar(
                        mxContent: room.avatar,
                        name: name,
                        size: 32,
                      ),
                      title: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: room.notificationCount > 0
                          ? Badge.count(count: room.notificationCount)
                          : null,
                      onTap: () => Navigator.of(context).pop(room),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
