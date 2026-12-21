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

  /// The room under the cursor, if the cursor is shown.
  static final ValueNotifier<String?> cursor = ValueNotifier(null);

  /// Called by the room list each time it builds, with the rooms in the
  /// order shown and what a tap on one does.
  static void attach(List<Room> rooms, void Function(Room room) open) {
    _rooms = rooms;
    _open = open;
  }

  static bool get hasRooms => _rooms.isNotEmpty;

  static int get _index => _rooms.indexWhere((r) => r.id == cursor.value);

  /// Moves the cursor [delta] rooms down (negative: up). The first move
  /// shows the cursor on the first room.
  static void move(int delta) {
    if (_rooms.isEmpty) return;
    final i = _index;
    final next = i == -1
        ? (delta > 0 ? 0 : _rooms.length - 1)
        : (i + delta).clamp(0, _rooms.length - 1);
    cursor.value = _rooms[next].id;
  }

  static void first() => _rooms.isEmpty ? null : cursor.value = _rooms.first.id;

  static void last() => _rooms.isEmpty ? null : cursor.value = _rooms.last.id;

  /// Opens the room under the cursor. Returns whether there was one.
  static bool open() {
    final i = _index;
    final open = _open;
    if (i == -1 || open == null) return false;
    cursor.value = null;
    open(_rooms[i]);
    return true;
  }

  static void hide() => cursor.value = null;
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
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: SCommRoomList.cursor,
    builder: (context, cursor, child) {
      final on = cursor == roomId;
      if (on) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) {
            Scrollable.ensureVisible(
              context,
              alignment: 0.5,
              alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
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
