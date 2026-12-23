// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/look/shared_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Answers every lookup with nothing.
class _NoDatabase extends Fake implements DatabaseApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<Null>.value();
}

void main() {
  final theme = {
    'version': 1,
    'name': 'Melon <night>',
    'primary': 0xFFD6AE57,
    'settings': {
      'background': 0xFF120A16,
      'accent': 0xFFD01D38,
      'bubble_shape': 'hexagonal',
      'avatar_shape': 'hexagon',
      'avatar_outline': 'thin',
      'avatars': true,
      'avatar_scale': 1,
    },
  };

  Event event(Map<String, Object?> content) => Event.fromJson(
    {
      'content': content,
      'type': EventTypes.Message,
      'event_id': '\$t',
      'sender': '@a:b',
      'origin_server_ts': 0,
    },
    Room(
      id: RoomId('!r:b'),
      client: Client('t', database: _NoDatabase()),
    ),
  );

  test('a theme message carries the theme and reads in other clients', () {
    final content = SCommSharedTheme.content(theme);
    expect(content['body'], startsWith('s-comm theme: Melon <night>\n```json'));
    expect(content['formatted_body'], contains('Melon &lt;night&gt;'));
    expect(SCommSharedTheme.of(event(content))?['name'], 'Melon <night>');
    expect(
      SCommSharedTheme.of(event({'msgtype': 'm.text', 'body': 'x'})),
      isNull,
    );
  });

  testWidgets('the card shows a preview and a button', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SCommThemeCard(
              event: event(SCommSharedTheme.content(theme)),
              theme: theme,
              textColor: Colors.white,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Melon <night>'), findsOneWidget);
    expect(find.text('Use this theme'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(BubbleShape.hexagonal.name, 'hexagonal');
  });
}
