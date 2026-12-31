// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:async/async.dart' show StreamGroup;
import 'package:fluffychat/s_comm/rtc_interop.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:matrix/matrix.dart';

/// Ringing for a call, and saying no to it (MSC4310, as Element Call does).
abstract class SCommCallRing {
  static const declineType = 'org.matrix.msc4310.rtc.decline';

  /// What happens on the phone's own call screen. Everyone has to share this:
  /// each `onEvent` cuts off the ones before it.
  static final Stream<CallEvent?> phoneEvents = FlutterCallkitIncoming.onEvent;

  /// What a call is about, or null if it isn't said. Element calls a voice
  /// call "audio" ("m.audio" in the MSC), and older s-comm "voice".
  static MatrixRtcCallIntent? intentOf(Map<String, Object?> content) =>
      switch (content.tryGet<String>('m.call.intent', TryGet.silent)) {
        'audio' || 'm.audio' || 'voice' => .voice,
        'video' || 'm.video' => .video,
        _ => null,
      };

  /// What [intentOf] reads, as Element Call writes it.
  static String intentName(MatrixRtcCallIntent intent) => switch (intent) {
    .voice => 'audio',
    .video => 'video',
  };

  /// Rings the other person of a direct chat, or tells a group about the call.
  /// Returns what a decline refers to. Element only rings for one that
  /// refers to the caller's [membershipEventId].
  static Future<String?> start(
    Room room,
    MatrixRtcCallIntent intent, {
    String? membershipEventId,
  }) {
    final userId = room.directChatMatrixID;
    return room.sendEvent({
      ...RtcNotificationContent.create(
        type: userId == null ? .notification : .ring,
      ).toJson(),
      'slot_id': SCommRtc.slotId,
      if (membershipEventId != null)
        'm.relates_to': {
          'rel_type': RelationshipTypes.reference,
          'event_id': membershipEventId,
        },
      // Without it, phones showed every call as a video call.
      'm.call.intent': intentName(intent),
      'm.mentions': userId == null
          ? {'room': true}
          : {
              'user_ids': [userId],
            },
    }, type: RtcNotificationContent.eventType);
  }

  /// Whether [event] still is a reason to ring, not one from before the
  /// computer slept or the phone was out of reach. The clocks of the server
  /// and this device may differ a little.
  static bool isRecent(Event event) =>
      DateTime.now().difference(event.originServerTs) <
      RtcNotificationContent.maxLifetime;

  static Future<void> decline(Event ring) async {
    await ring.room.sendEvent(
      {
        'm.relates_to': {'rel_type': 'm.reference', 'event_id': ring.eventId},
      },
      type: declineType,
      displayPendingEvent: false,
    );
  }

  /// The declines in [room] of the ring with the ID that [ringId] gives.
  static Stream<Event> declines(Room room, String? Function() ringId) =>
      StreamGroup.merge([
        room.client.onTimelineEvent.stream,
        room.client.onDecryptedTimelineEvent.stream,
      ]).where((event) {
        if (event.room.id != room.id || event.type != declineType) return false;
        final id = ringId();
        return id != null && event.relationshipEventId == id;
      });
}
