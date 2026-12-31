// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/formatting/markdown.dart';
import 'package:fluffychat/s_comm/plain_preview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

void main() {
  late Room room;

  setUpAll(() async {
    room = Room(id: RoomId('!plain:b'), client: await prepareTestClient());
  });

  Event make(
    Map<String, Object?> content, {
    String id = r'$plain',
    int at = 0,
  }) => Event(
    type: EventTypes.Message,
    content: {'msgtype': 'm.text', ...content},
    eventId: EventId(id),
    senderId: UserId('@bob:b'),
    originServerTs: DateTime(2026, 1, 1, 0, at),
    room: room,
  );

  Map<String, Object?> typed(String text) => {
    'body': text,
    'format': 'org.matrix.custom.html',
    'formatted_body': sCommMarkdown(text),
  };

  String preview(Event event) => event.sCommPlain.calcLocalizedBody(
    const MatrixDefaultLocalizations(),
    hideReply: true,
    hideEdit: true,
    plaintextBody: true,
  );

  for (final (text, expected) in [
    (r'It costs $5/$6', r'It costs $5/$6'),
    ('**Use** `List<int>` & <b>', 'Use List<int> & <b>'),
    ('~~no~~ *yes* __well__', 'no yes well'),
    ('It is ||Snape||', 'It is █████'),
    ('# Title\n\ntext', 'Title\ntext'),
    ('```dart\nfinal a = <int>[];\n```', 'final a = <int>[];'),
    ('- one\n- two', '• one\n• two'),
    ('see\n\n> this\n\nok', 'see\nthis\nok'),
  ]) {
    test(text.replaceAll('\n', '⏎'), () {
      final lines = preview(
        make(typed(text)),
      ).trim().split('\n').where((line) => line.isNotEmpty).join('\n');
      expect(lines, expected);
    });
  }

  test('text without formatting stays as it was typed', () {
    expect(preview(make({'body': r'$5/$6 List<int> *'})), r'$5/$6 List<int> *');
  });

  test('an edit shows what it changes the message to', () {
    final text = preview(
      make({
        'body': '* **new**',
        'm.new_content': {'msgtype': 'm.text', ...typed('**new** <int>')},
        'm.relates_to': {'rel_type': 'm.replace', 'event_id': r'$old'},
      }),
    );
    expect(text, 'new <int>');
  });

  test('a reply leaves out what it replies to', () {
    final text = preview(
      make({
        'body': '> <@a:b> hello\n\nhi',
        'format': 'org.matrix.custom.html',
        'formatted_body':
            '<mx-reply><blockquote>hello</blockquote></mx-reply><b>hi</b>',
      }),
    );
    expect(text, 'hi');
  });

  test('a thread shows its newest message', () {
    final thread = {
      make({'body': 'b'}, id: r'$b', at: 2),
      make({'body': 'a'}, id: r'$a', at: 1),
      // Only just came, so the SDK has it last.
      make({'body': 'c'}, id: r'$c', at: 3),
    };
    expect(thread.sCommNewest.body, 'c');
    expect(thread.toList().reversed.sCommNewest.body, 'c');
  });
}
