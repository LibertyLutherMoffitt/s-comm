// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/late_decryption.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

/// Answers every lookup with nothing.
class _NoDatabase extends Fake implements DatabaseApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<Null>.value();
}

void main() {
  final room = Room(
    id: RoomId('!r:b'),
    client: Client('test', database: _NoDatabase()),
  );
  // Like a push's event: microseconds, which Android's notification drops.
  final sent = DateTime.fromMicrosecondsSinceEpoch(1766890000123456);
  final decrypted = Event(
    content: {'msgtype': 'm.text', 'body': 'hi'},
    type: EventTypes.Message,
    eventId: EventId(r'$late'),
    senderId: UserId('@alice:b'),
    originServerTs: sent,
    room: room,
  );

  Message message(String text, int ms, String sender) => Message(
    text,
    DateTime.fromMillisecondsSinceEpoch(ms),
    Person(key: sender, name: sender),
  );

  List<Message> shown() => [
    message('earlier', 1766889000000, '@bob:b'),
    message(
      '💬 New message in s-comm',
      sent.millisecondsSinceEpoch,
      '@alice:b',
    ),
    message('later', 1766891000000, '@bob:b'),
  ];

  test('the message takes the placeholder\'s place', () {
    final messages = shown();
    final real = message('hi', sent.millisecondsSinceEpoch, '@alice:b');
    expect(sCommReplacePlaceholder(messages, decrypted, real), isTrue);
    expect(messages.map((m) => m.text), ['earlier', 'hi', 'later']);
  });

  test('or the placeholder goes', () {
    final messages = shown();
    expect(sCommReplacePlaceholder(messages, decrypted, null), isTrue);
    expect(messages.map((m) => m.text), ['earlier', 'later']);
  });

  test('nothing changes when the placeholder is gone', () {
    final messages = shown()..removeAt(1);
    final real = message('hi', sent.millisecondsSinceEpoch, '@alice:b');
    expect(sCommReplacePlaceholder(messages, decrypted, real), isFalse);
    expect(messages.map((m) => m.text), ['earlier', 'later']);
    expect(sCommReplacePlaceholder(null, decrypted, real), isFalse);
  });

  test('another sender at the same moment is not the placeholder', () {
    final messages = [message('bob', sent.millisecondsSinceEpoch, '@bob:b')];
    expect(sCommReplacePlaceholder(messages, decrypted, null), isFalse);
  });
}
