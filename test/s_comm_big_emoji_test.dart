// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/big_emoji.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

class _NoDatabase extends Fake implements DatabaseApi {}

Event _event(Map<String, Object?> content) => Event.fromJson(
  {
    'content': content,
    'type': EventTypes.Message,
    'event_id': '\$e',
    'sender': '@a:b',
    'origin_server_ts': 0,
  },
  Room(
    id: RoomId('!r:b'),
    client: Client('test', database: _NoDatabase()),
  ),
);

void main() {
  test('only emoji is big, up to 27', () {
    bool big(String body) =>
        sCommIsBigEmoji(_event({'msgtype': 'm.text', 'body': body}));
    expect(big('😀'), true);
    expect(big('😀 👍🏽 ❤️ 🇳🇴 1️⃣'), true);
    expect(big('👨‍👩‍👧'), true);
    expect(big('hi 😀'), false);
    expect(big('1'), false);
    expect(big(''), false);
    expect(big('😀' * 27), true);
    expect(big('😀' * 28), false);
  });

  test('custom emotes count as emoji', () {
    bool big(String html) => sCommIsBigEmoji(
      _event({
        'msgtype': 'm.text',
        'body': ':a:',
        'format': 'org.matrix.custom.html',
        'formatted_body': html,
      }),
    );
    expect(big('<img data-mx-emoticon src="mxc://a/b" alt=":a:">'), true);
    expect(big('<img data-mx-emoticon src="mxc://a/b"> 😀'), true);
    expect(big('<img data-mx-emoticon src="mxc://a/b"> hi'), false);
  });
}
