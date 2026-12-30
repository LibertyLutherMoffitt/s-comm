// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The room list as vim mode sees it: j/k move a cursor over the rooms,
/// Enter opens the room under it, and `-` comes back here from a room.
abstract class SCommRoomList {
  static List<Room> _rooms = const [];
  static void Function(Room room)? _open;
  static BuildContext? _context;
  static ScrollController? _scroll;

  /// The room the list still has to scroll to. Only a cursor move sets it,
  /// so the list doesn't jump back while someone scrolls it by hand.
  static String? _reveal;

  /// The room under the cursor, if the cursor is shown.
  static final ValueNotifier<String?> cursor = ValueNotifier(null);

  /// Ticks when a room has to be scrolled into view without the cursor, as
  /// after Alt+Up/Down opened it.
  static final ValueNotifier<int> _revealed = ValueNotifier(0);

  /// Called by the room list each time it builds, with the rooms in the
  /// order shown and what a tap on one does.
  /// [scroll] is the list's own controller, used when the room to show is
  /// too far off screen to be built yet.
  static void attach(
    BuildContext context,
    List<Room> rooms,
    void Function(Room room) open, {
    ScrollController? scroll,
  }) {
    _context = context;
    _rooms = rooms;
    _open = open;
    _scroll = scroll;
  }

  /// Whether the room list is on screen, not closed or under another page
  /// such as Settings, and has rooms.
  static bool get isShown {
    final context = _context;
    return context != null &&
        context.mounted &&
        (ModalRoute.of(context)?.isCurrent ?? true) &&
        _rooms.isNotEmpty;
  }

  /// The rooms in the order shown, also while a chat covers the list, or
  /// null if there is no list, such as next to Settings.
  static List<Room>? get shownRooms =>
      _context?.mounted == true ? _rooms : null;

  /// Puts the cursor on a room and scrolls to it.
  static void moveTo(String? roomId) {
    if (cursor.value == roomId) return;
    _reveal = roomId;
    cursor.value = roomId;
    _revealLater();
  }

  /// Scrolls the list so that [roomId] is in view, without the cursor: the
  /// room Alt+Up/Down just opened, which may be past the edge of the list.
  static void reveal(String roomId) {
    _reveal = roomId;
    _revealed.value++;
    _revealLater();
  }

  /// A room that isn't built yet can't scroll itself into view. Jump to
  /// about where it is in the list, so that it gets built, and it does the
  /// rest (see [SCommRoomListCursor]).
  static void _revealLater([int tries = 3]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final roomId = _reveal;
      final scroll = _scroll;
      if (roomId == null) return;
      final index = _rooms.indexWhere((r) => r.id == roomId);
      // Nothing more to try: forget it, so that the list doesn't jump to
      // the room much later, when it happens to be built.
      if (tries == 0 ||
          scroll == null ||
          !scroll.hasClients ||
          index == -1 ||
          !scroll.position.hasContentDimensions) {
        _reveal = null;
        return;
      }
      final position = scroll.position;
      final total = position.maxScrollExtent + position.viewportDimension;
      final perRoom = total / _rooms.length;
      scroll.jumpTo(
        (index * perRoom - position.viewportDimension / 2).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
      _revealLater(tries - 1);
    });
  }

  static int get _index => _rooms.indexWhere((r) => r.id == cursor.value);

  /// Moves the cursor [delta] rooms down (negative: up). The first move
  /// shows the cursor on the first room.
  static void move(int delta) {
    if (_rooms.isEmpty) return;
    final i = _index;
    final next = i == -1
        ? (delta > 0 ? 0 : _rooms.length - 1)
        : (i + delta).clamp(0, _rooms.length - 1);
    moveTo(_rooms[next].id);
  }

  static void first() => _rooms.isEmpty ? null : moveTo(_rooms.first.id);

  static void last() => _rooms.isEmpty ? null : moveTo(_rooms.last.id);

  /// Opens the room under the cursor. Returns whether there was one.
  static bool open() {
    final i = _index;
    final open = _open;
    if (i == -1 || open == null) return false;
    hide();
    open(_rooms[i]);
    return true;
  }

  static void hide() => moveTo(null);
}

/// Outlines a room in the list while the vim cursor is on it, and scrolls
/// it into view.
class SCommRoomListCursor extends StatelessWidget {
  final String roomId;
  final Widget child;

  const SCommRoomListCursor({
    super.key,
    required this.roomId,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      SCommRoomList.cursor,
      SCommRoomList._revealed,
    ]),
    builder: (context, child) {
      final on = SCommRoomList.cursor.value == roomId;
      if (SCommRoomList._reveal == roomId) {
        SCommRoomList._reveal = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted) return;
          // Each only scrolls if the room is cut off on its side.
          for (final policy in const [
            ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
            ScrollPositionAlignmentPolicy.keepVisibleAtStart,
          ]) {
            Scrollable.ensureVisible(
              context,
              alignmentPolicy: policy,
              duration: const Duration(milliseconds: 120),
            );
          }
        });
      }
      return DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: on
              ? Border.all(
                  color: Theme.of(context).colorScheme.primary,
                  width: 2,
                )
              : null,
        ),
        child: child,
      );
    },
    child: child,
  );
}

extension SCommListCursorExtension on Widget {
  Widget withSCommListCursor(String roomId) =>
      SCommRoomListCursor(roomId: roomId, child: this);
}
