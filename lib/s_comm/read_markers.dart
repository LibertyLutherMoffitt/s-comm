// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/reactions_dialog.dart';
import 'package:fluffychat/s_comm/seen_by.dart';
import 'package:fluffychat/utils/room_status_extension.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Where each person has read up to, like Element: their little avatar
/// sits under the last message they've read, so someone who hasn't caught
/// up shows higher in the chat. The newest message keeps FluffyChat's own
/// "seen" row under it ([SeenByRow]); this is for every message above it.
class SCommReadMarkers extends StatelessWidget {
  /// The chat's messages, newest first, as the chat shows them.
  final List<Event> events;
  final int index;
  final Timeline timeline;

  const SCommReadMarkers({
    super.key,
    required this.events,
    required this.index,
    required this.timeline,
  });

  @override
  Widget build(BuildContext context) {
    if (index == 0) return const SizedBox.shrink();
    final room = events[index].room;
    return StreamBuilder(
      stream: room.client.onSync.stream.where(
        (update) =>
            update.rooms?.join?[room.id]?.ephemeral?.any(
              (e) => e.type == 'm.receipt',
            ) ??
            false,
      ),
      builder: (context, _) {
        final users = readPositions(timeline, events)[index];
        if (users == null || users.isEmpty) return const SizedBox.shrink();
        const maxAvatars = 5;
        final theme = Theme.of(context);
        final event = events[index];
        return Container(
          width: double.infinity,
          alignment: Alignment.center,
          child: Container(
            constraints: BoxConstraints(maxWidth: SCommLook.timelineMaxWidth),
            alignment: event.senderId == room.client.userID
                ? Alignment.topRight
                : Alignment.topLeft,
            padding: const EdgeInsets.only(
              bottom: 4,
              top: 1,
              left: 8,
              right: 8,
            ),
            child: SCommSeenByTap(
              users: users,
              child: Wrap(
                spacing: 4,
                children: [
                  for (final user in users.take(maxAvatars))
                    Avatar(
                      mxContent: user.avatarUrl,
                      name: user.sCommName,
                      size: 16,
                    ),
                  if (users.length > maxAvatars)
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: Material(
                        color: theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(32),
                        child: Center(
                          child: Text(
                            '+${users.length - maxAvatars}',
                            style: const TextStyle(fontSize: 9),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static List<Event>? _lastEvents;
  static String? _lastReceipts;
  static Map<int, List<User>> _last = const {};

  /// Who has read up to each message (by its index in [events]), for
  /// everyone but me and those already shown under the newest message.
  static Map<int, List<User>> readPositions(
    Timeline timeline,
    List<Event> events,
  ) {
    if (events.isEmpty) return const {};
    final room = events.first.room;
    final me = room.client.userID;
    final receipts = room.receiptState;
    final latest = <String, LatestReceiptStateData>{};
    for (final users in [
      receipts.global.otherUsers,
      receipts.mainThread?.otherUsers ?? const {},
    ]) {
      for (final MapEntry(key: userId, value: receipt) in users.entries) {
        if (userId == me) continue;
        final known = latest[userId];
        if (known == null || receipt.ts > known.ts) latest[userId] = receipt;
      }
    }
    final signature = [
      for (final MapEntry(:key, :value) in latest.entries)
        '$key=${value.eventId}@${value.ts}',
    ].join(',');
    if (identical(events, _lastEvents) && signature == _lastReceipts) {
      return _last;
    }

    final visible = {
      for (final (i, e) in events.indexed) e.eventId.toString(): i,
    };
    final everything = timeline.events;
    final atNewest = {
      for (final u in sCommSeenBy(
        room,
        events.first,
        room.getSeenByUsers(timeline, eventId: events.first.eventId),
      ))
        u.id.toString(),
    };

    final positions = <int, List<User>>{};
    for (final MapEntry(key: userId, value: receipt) in latest.entries) {
      if (atNewest.contains(userId)) continue;
      final eventId = receipt.eventId.toString();
      var index = visible[eventId];
      if (index == null) {
        // A receipt on something the chat doesn't show: the nearest shown
        // message before it.
        final at = everything.indexWhere(
          (e) => e.eventId.toString() == eventId,
        );
        if (at != -1) {
          for (var j = at; j < everything.length; j++) {
            index = visible[everything[j].eventId.toString()];
            if (index != null) break;
          }
        }
      }
      // Not loaded at all: the newest message sent before they read.
      index ??= () {
        for (var j = 0; j < events.length; j++) {
          if (events[j].originServerTs.millisecondsSinceEpoch <= receipt.ts) {
            return j;
          }
        }
        return null;
      }();
      // Sending a message means you've read up to it, but servers don't
      // always move your receipt when you send: so nobody shows as behind
      // their own newest message.
      final ownNewest = events.indexWhere((e) => e.senderId == userId);
      if (ownNewest != -1 && (index == null || ownNewest < index)) {
        index = ownNewest;
      }
      if (index == null || index == 0) continue;
      (positions[index] ??= []).add(
        room.unsafeGetUserFromMemoryOrFallback(UserId(userId)),
      );
    }
    _lastEvents = events;
    _lastReceipts = signature;
    _last = positions;
    return positions;
  }
}
