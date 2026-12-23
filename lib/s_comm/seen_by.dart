// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:matrix/matrix.dart';

/// Who has read [event], the newest message: FluffyChat's list, which only
/// counts a read receipt that sits on [event] or on an event loaded after
/// it, plus everyone whose latest receipt is from after [event] was sent.
///
/// The second part is for receipts on events the timeline never shows,
/// which some clients send (e.g. on a call notice or a state event), and
/// which left direct chats without the little "seen" avatar.
List<User> sCommSeenBy(Room room, Event event, List<User> fluffyChat) {
  final seen = {for (final user in fluffyChat) user.id: user};
  final sent = event.originServerTs.millisecondsSinceEpoch;
  final receipts = room.receiptState;
  for (final users in [
    receipts.global.otherUsers,
    receipts.mainThread?.otherUsers ?? const {},
  ]) {
    for (final MapEntry(key: userId, value: receipt) in users.entries) {
      if (userId == room.client.userID || userId == event.senderId) continue;
      if (receipt.ts < sent) continue;
      final id = UserId(userId);
      seen.putIfAbsent(id, () => room.unsafeGetUserFromMemoryOrFallback(id));
    }
  }
  return seen.values.toList();
}
