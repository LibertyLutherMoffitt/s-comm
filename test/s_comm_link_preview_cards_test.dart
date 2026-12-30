// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/s_comm/link_preview_cards.dart';
import 'package:fluffychat/s_comm/link_previews.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// A 3x2 PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAMAAAACCAIAAAASFvFNAAAAEElEQVR4nGP8zwAFTDAGAwATKQED8NgHhAAAAABJRU5ErkJggg==',
);

void main() {
  testWidgets('pictures stay in memory only up to a limit', (tester) async {
    final fetched = <String>[];
    final client = (await tester.runAsync(
      () async =>
          Client(
              'cards',
              database: await MatrixSdkDatabase.init(
                'cards',
                database: await databaseFactoryFfi.openDatabase(':memory:'),
                sqfliteFactory: databaseFactoryFfi,
              ),
              httpClient: MockClient((request) async {
                if (request.url.path.contains('/download/')) {
                  fetched.add(request.url.pathSegments.last);
                  return http.Response.bytes(_png, 200);
                }
                return http.Response('{"versions":["v1.11"]}', 200);
              }),
            )
            ..homeserver = Uri.parse('https://a.example')
            ..accessToken = 'token',
    ))!;
    final room = Room(id: RoomId('!room:a.example'), client: client);

    Future<void> show(String picture) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SCommLinkPreviewCards(
              key: UniqueKey(),
              event: Event(
                eventId: EventId('\$$picture'),
                type: EventTypes.Message,
                senderId: UserId('@bob:a.example'),
                originServerTs: DateTime(2026),
                room: room,
                content: {
                  'body': 'https://b.example',
                  SCommLinkPreviews.key: [
                    {
                      'matched_url': 'https://b.example',
                      'og:title': 'Page',
                      'og:image': 'mxc://a.example/$picture',
                    },
                  ],
                },
              ),
              textColor: Colors.black,
              linkColor: Colors.blue,
            ),
          ),
        ),
      );
      for (var i = 0; i < 40 && find.byType(Image).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(find.byType(Image), findsOneWidget);
    }

    final limit = SCommLinkPreviewCards.maxPictureBytes;
    addTearDown(() => SCommLinkPreviewCards.maxPictureBytes = limit);
    // Room for two.
    SCommLinkPreviewCards.maxPictureBytes = _png.length * 2;
    for (final picture in ['a', 'b', 'a', 'c', 'a', 'b']) {
      await show(picture);
    }
    // c took the place of b, which was drawn longer ago than a.
    expect(fetched, ['a', 'b', 'c', 'b']);
  });
}
