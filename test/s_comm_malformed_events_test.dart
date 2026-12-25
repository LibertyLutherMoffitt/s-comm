// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/events/message_reactions.dart';
import 'package:fluffychat/s_comm/link_preview_cards.dart';
import 'package:fluffychat/s_comm/link_previews.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/models/timeline_chunk.dart'; // ignore: implementation_imports

import 'utils/test_client.dart';

/// Messages and reactions that no honest client sends, but anyone can.
void main() {
  late Room room;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    room = Room(id: RoomId('!r:b'), client: await prepareTestClient());
  });

  Event event(String id, String type, Map<String, Object?> content) => Event(
    eventId: EventId(id),
    type: type,
    senderId: UserId('@mallory:b'),
    originServerTs: DateTime(2026),
    room: room,
    content: content,
    status: EventStatus.synced,
  );

  Future<void> show(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(body: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a reaction with a broken address', (tester) async {
    final message = event('\$m', EventTypes.Message, {'body': 'hi'});
    final timeline = Timeline(
      room: room,
      chunk: TimelineChunk(events: []),
    );
    timeline.aggregatedEvents[EventId('\$m')] = {
      RelationshipTypes.reaction: {
        for (final (i, key) in ['mxc://[', '👍'].indexed)
          event('\$r$i', EventTypes.Reaction, {
            'm.relates_to': {
              'rel_type': RelationshipTypes.reaction,
              'event_id': '\$m',
              'key': key,
            },
          }),
      },
    };
    await show(tester, MessageReactions(message, timeline));
    expect(tester.takeException(), isNull);
    expect(find.text('👍'), findsOneWidget);
    expect(find.text('mxc://['), findsOneWidget);
  });

  testWidgets('a link preview with a broken picture address', (tester) async {
    final message = event('\$p', EventTypes.Message, {
      'body': 'https://a.example',
      SCommLinkPreviews.key: [
        {
          'matched_url': 'https://a.example',
          'og:title': 'Still here',
          'og:image': 'mxc://[',
        },
      ],
    });
    await show(
      tester,
      SCommLinkPreviewCards(
        event: message,
        textColor: Colors.black,
        linkColor: Colors.blue,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Still here'), findsOneWidget);
  });
}
