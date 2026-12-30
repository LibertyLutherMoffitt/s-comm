// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Standing in for a sync.
// ignore_for_file: invalid_use_of_internal_member

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/events/message_content.dart';
import 'package:fluffychat/s_comm/formatting/composer_preview.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/s_comm/link_previews.dart';
import 'package:fluffychat/s_comm/live_messages/live_message.dart';
import 'package:fluffychat/s_comm/live_messages/live_message_view.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/models/timeline_chunk.dart'; // ignore: implementation_imports

import 'utils/test_client.dart';

class _Room extends Room {
  final sent = <Map<String, dynamic>>[];

  _Room({required super.id, required super.client});

  @override
  Future<EventId?> sendEvent(
    Map<String, dynamic> content, {
    String type = EventTypes.Message,
    String? txid,
    Event? inReplyTo,
    EventId? editEventId,
    EventId? threadRootEventId,
    EventId? threadLastEventId,
    bool displayPendingEvent = true,
  }) async {
    sent.add(content);
    return EventId('\$sent');
  }
}

const _nice = '''
if #message.reactions > 3 then
  message.content = "nice, lots of reactions!"
else
  message.content = "come on, somebody react!"
end
''';

String _tagged(String code) => '<s-comm code>$code</s-comm code>';

void main() {
  late _Room room;
  var clock = 0;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    room = _Room(id: RoomId('!r:b'), client: await prepareTestClient());
    // Known already, so that drawing them starts no request.
    for (final id in [
      room.client.userID!,
      for (final name in ['ann', 'bob', 'u0', 'u1', 'u2', 'u3'])
        UserId('@$name:b'),
    ]) {
      room.setState(
        StrippedStateEvent(
          type: EventTypes.RoomMember,
          stateKey: id,
          senderId: id,
          content: {'membership': 'join', 'displayname': id.localpart},
        ),
      );
    }
    await GoSecure.of(room.client).reload();
  });

  setUp(() async {
    await AppSettings.store.clear();
    room.sent.clear();
  });

  Event event(
    String id,
    Map<String, Object?> content, {
    String sender = '@ann:b',
    String type = EventTypes.Message,
    EventId? redacts,
  }) => Event(
    eventId: EventId(id),
    type: type,
    senderId: UserId(sender),
    originServerTs: DateTime.fromMillisecondsSinceEpoch(1000 * ++clock),
    room: room,
    redacts: redacts,
    content: {
      if (type == EventTypes.Message) ...{'msgtype': 'm.text', 'body': id},
      ...content,
    },
    status: EventStatus.synced,
  );

  Event live(String id, String code, {String? replyTo}) => event(id, {
    'body': _tagged(code),
    LiveMessages.key: true,
    if (replyTo != null)
      'm.relates_to': {
        'm.in_reply_to': {'event_id': replyTo},
      },
  });

  Event reaction(String id, String to, String emoji, String sender) => event(
    id,
    {
      'm.relates_to': {
        'rel_type': 'm.annotation',
        'event_id': to,
        'key': emoji,
      },
    },
    type: EventTypes.Reaction,
    sender: sender,
  );

  Event reply(String id, String to, String body, {String sender = '@bob:b'}) =>
      event(id, {
        'body': body,
        'm.relates_to': {
          'm.in_reply_to': {'event_id': to},
        },
      }, sender: sender);

  Event edit(String id, String of, String body, {String sender = '@ann:b'}) =>
      event(id, {
        'body': '* $body',
        'm.new_content': {'msgtype': 'm.text', 'body': body},
        'm.relates_to': {'rel_type': 'm.replace', 'event_id': of},
      }, sender: sender);

  Timeline timeline(List<Event> oldestFirst) => Timeline(
    room: room,
    chunk: TimelineChunk(events: oldestFirst.reversed.toList()),
  );

  /// What [code] comes to in a message with nothing around it.
  LiveResult run(String code) => LiveMessages.run(code, {
    'reactions': <Object?>[],
    'replies': <Object?>[],
    'content': null,
  });

  LiveResult resultIn(Timeline timeline, String id) {
    final message = timeline.events.firstWhere((e) => e.eventId == id);
    return LiveMessages.resultFor(
      message,
      LiveMessages.codeIn(message.body)!,
      timeline,
      replyTo: LiveMessages.replyToOf(message, timeline),
    );
  }

  group('The code', () {
    test('is the whole message or nothing', () {
      expect(LiveMessages.codeIn(' ${_tagged('x')}\n'), 'x');
      for (final text in [
        'a ${_tagged('x')}',
        '${_tagged('x')} a',
        '<s-comm code>x',
        '<s-comm code>',
        '',
      ]) {
        expect(LiveMessages.codeIn(text), isNull, reason: text);
      }
    });

    test('has to be valid Lua', () {
      expect(LiveMessages.mistakeIn(_nice), isNull);
      expect(LiveMessages.mistakeIn('if x then'), isNotNull);
      expect(LiveMessages.mistakeIn('hello there'), isNotNull);
    });

    test('uses only the library, also where it does not run', () {
      for (final name in [
        'os', 'io', 'require', 'load', 'print', '_G', 'Message', '_ENV', //
      ]) {
        expect(
          LiveMessages.mistakeIn(
            'if false then local f = function() return $name end end '
            'return "x"',
          ),
          "there is no '$name' to use",
        );
      }
      expect(
        LiveMessages.mistakeIn('function f() return 1 end n = f() return n'),
        isNull,
      );
      expect(run('return math.nothing()').error, isNotNull);
    });

    test('returns its text or sets message.content', () {
      expect(run('return "a"').text, 'a');
      expect(run('message.content = "b"').text, 'b');
      for (final code in [
        '',
        'return true',
        'return {}',
        'return " "',
        'message.content = {}',
        'message = nil',
        'return ("x"):rep(5000)',
      ]) {
        expect(run(code).text, isNull, reason: code);
        expect(run(code).error, isNotNull, reason: code);
      }
    });

    test('is stopped when it takes too long', () {
      expect(run('while true do end').error, 'the script took too long');
      expect(
        run('while true do pcall(function() while true do end end) end').error,
        'the script took too long',
      );
    });

    test('can do maths, with the same numbers on every platform', () {
      for (final (code, text) in [
        ('6 / 2', '3'),
        ('7 / 2', '3.5'),
        ('0.1 + 0.2', '0.3'),
        ('"n " .. 6 / 2', 'n 3'),
        ('tostring(6 / 2)', '3'),
        ('math.floor(3.7) .. math.max(1, 5)', '35'),
        ('2 ^ 10', '1024'),
        ('("ab"):rep(4 / 2)', 'abab'),
        ('math.sqrt(16)', '4'),
        ('string.format("%.2f", math.pi)', '3.14'),
      ]) {
        expect(run('return $code').text, text, reason: code);
      }
    });

    test('gets the same random numbers for the same message', () {
      String? roll(int seed) => LiveMessages.run(
        'local t = {} for i = 1, 50 do t[i] = math.random(6) end '
        'return table.concat(t)',
        const {},
        seed: seed,
      ).text;
      expect(roll(5), roll(5));
      expect(roll(5), isNot(roll(6)));
      expect(roll(5), matches(r'^[1-6]{50}$'));
    });
  });

  group('What the code sees', () {
    test('reactions', () {
      final chat = timeline([
        live(r'$1', _nice),
        for (var i = 0; i < 3; i++) reaction('\$r$i', r'$1', '👍', '@u$i:b'),
      ]);
      expect(resultIn(chat, r'$1').text, 'come on, somebody react!');
      chat.addAggregatedEvent(reaction(r'$r3', r'$1', '👎', '@u0:b'));
      expect(resultIn(chat, r'$1').text, 'nice, lots of reactions!');
    });

    test('who reacted, through the functions', () {
      final chat = timeline([
        live(
          r'$2',
          'local key, n = top(message.reactions) '
              'return count(message.reactions, "👍") .. #people(message.reactions)'
              ' .. key .. n .. message.reactions[1].sender.id '
              '.. count(message.reactions)',
        ),
        reaction(r'$a', r'$2', '👍', '@u:b'),
        reaction(r'$b', r'$2', '👍\uFE0F', '@v:b'),
        reaction(r'$c', r'$2', '🍕', '@u:b'),
      ]);
      expect(resultIn(chat, r'$2').text, '22👍1@u:b3');
    });

    test('replies with their edits, but not deleted ones', () {
      final chat = timeline([
        live(
          r'$3',
          'local s = 0 for _, r in ipairs(message.replies) do '
              's = s + (tonumber(r.content) or 0) end '
              'return #message.replies .. ":" .. s',
        ),
        reply(r'$a', r'$3', '4'),
        reply(r'$b', r'$3', '5'),
        reply(r'$c', r'$3', '100'),
        reply(r'$d', r'$other', '1000'),
      ]);
      expect(resultIn(chat, r'$3').text, '3:109');
      chat.addAggregatedEvent(edit(r'$e', r'$b', '6', sender: '@bob:b'));
      // Not by the one who wrote it.
      chat.addAggregatedEvent(edit(r'$f', r'$a', '7', sender: '@eve:b'));
      chat.events
          .firstWhere((e) => e.eventId == r'$c')
          .setRedactionEvent(event(r'$x', {}, type: EventTypes.Redaction));
      expect(resultIn(chat, r'$3').text, '2:10');
    });

    test('changes to the message it replies to', () {
      const code =
          'local r = message.reply_to '
          'if r.deleted then return "gone" end '
          'return r.content .. " " .. r.edits .. " " .. #r.reactions';
      final chat = timeline([
        event(r'$p', {'body': 'one'}),
        live(r'$4', code, replyTo: r'$p'),
      ]);
      expect(resultIn(chat, r'$4').text, 'one 0 0');
      chat.addAggregatedEvent(edit(r'$e', r'$p', 'two'));
      chat.addAggregatedEvent(reaction(r'$r', r'$p', '👍', '@u:b'));
      expect(resultIn(chat, r'$4').text, 'two 1 1');

      // From before what's loaded, and deleted since.
      final old = event(r'$old', {'body': 'old'});
      final later = live(r'$5', code, replyTo: r'$old');
      String? shown(List<Event> events) => LiveMessages.resultFor(
        later,
        code,
        timeline(events),
        replyTo: LiveMessages.replyToOf(later, timeline(events), fetched: old),
      ).text;
      expect(shown([later]), 'old 0 0');
      expect(
        shown([
          later,
          event(
            r'$x',
            {},
            type: EventTypes.Redaction,
            redacts: EventId(r'$old'),
          ),
        ]),
        'gone',
      );
    });
  });

  test('the code sees the room, and changes to it', () {
    void state(String type, Map<String, Object?> content) => room.setState(
      StrippedStateEvent(
        type: type,
        stateKey: '',
        senderId: UserId('@ann:b'),
        content: content,
      ),
    );
    final chat = timeline([
      live(
        r'$room',
        'return room.name .. "|" .. room.topic .. "|" .. room.members .. "|" '
            '.. #room.pinned .. "|" .. tostring(room.public) '
            '.. tostring(room.encrypted) .. room.id',
      ),
    ]);
    room.summary.mJoinedMemberCount = 7;
    expect(resultIn(chat, r'$room').text, '||7|0|falsefalse!r:b');
    state(EventTypes.RoomName, {'name': 'Pizza'});
    state(EventTypes.RoomTopic, {'topic': 'Yum'});
    state(EventTypes.RoomJoinRules, {'join_rule': 'public'});
    state(EventTypes.RoomPinnedEvents, {
      'pinned': [r'$room'],
    });
    room.summary.mJoinedMemberCount = 8;
    expect(resultIn(chat, r'$room').text, 'Pizza|Yum|8|1|truefalse!r:b');
  });

  group('Sending', () {
    Future<Map<String, dynamic>> send(String text) async {
      await SCommLinkPreviews.sendText(room, text);
      return room.sent.removeLast();
    }

    test('takes the setting, and code that is valid', () async {
      expect((await send(_tagged(_nice)))[LiveMessages.key], isNull);
      await SCommSettings.sendLiveMessages.setItem(true);
      final content = await send(_tagged(_nice));
      expect(content, {
        'msgtype': 'm.text',
        'body': _tagged(_nice),
        LiveMessages.key: true,
      });
      expect((await send(_tagged('os.exit()')))[LiveMessages.key], isNull);
      expect((await send('hi'))[LiveMessages.key], isNull);
    });

    test('fetches no previews for addresses in the code', () {
      expect(
        SCommLinkPreviews.linksIn(_tagged('return "https://a.example"')),
        isEmpty,
      );
    });
  });

  test('previews of a chat show the result', () {
    Event changed(String id, String of, String code) => event(id, {
      'body': '* x',
      'm.new_content': {
        'msgtype': 'm.text',
        'body': _tagged(code),
        LiveMessages.key: true,
      },
      'm.relates_to': {'rel_type': 'm.replace', 'event_id': of},
    });
    final message = live(r'$6', _nice);
    expect(LiveMessages.previewOf(message), 'come on, somebody react!');
    final chat = timeline([
      message,
      for (var i = 0; i < 4; i++) reaction('\$w$i', r'$6', '👍', '@u$i:b'),
    ]);
    expect(
      LiveMessages.previewOf(message, original: message, timeline: chat),
      'nice, lots of reactions!',
    );
    // As the chat last showed it.
    expect(LiveMessages.previewOf(message), 'nice, lots of reactions!');
    expect(
      LiveMessages.previewOf(changed(r'$7', r'$6', 'return "**new** [a](b)"')),
      'new a',
    );
    // Without the message it replies to.
    const parent = 'return message.reply_to.content';
    expect(LiveMessages.previewOf(live(r'$8', parent, replyTo: r'$no')), '…');
    expect(LiveMessages.previewOf(live(r'$9', parent)), isNull);
    expect(
      LiveMessages.previewOf(event(r'$9b', {'body': _tagged(_nice)})),
      isNull,
      reason: 'not sent as a live message',
    );
    expect(LiveMessages.previewOf(live(r'$9c', 'os.exit()')), isNull);
  });

  test('its text can have formatting, links and pictures', () {
    final html = liveMessageHtml(
      '**a** [b](https://x.example/) ![200x900](mxc://b/c) \$x^2\$ <b>raw</b>',
      room,
    );
    expect(html, contains('<strong>a</strong>'));
    expect(html, contains('data-mx-maths'));
    expect(html, contains('<a href="https://x.example/">b</a>'));
    expect(html, contains('src="mxc://b/c"'));
    expect(html, contains('width="200" height="400"'));
    expect(html, isNot(contains('<b>')));
  });

  test('the code gets the addresses of pictures', () {
    final chat = timeline([
      event(r'$pic', {'msgtype': 'm.image', 'url': 'mxc://b/pic'}),
      live(r'$see', 'return message.reply_to.picture', replyTo: r'$pic'),
    ]);
    expect(resultIn(chat, r'$see').text, 'mxc://b/pic');
  });

  group('In the chat', () {
    Future<void> show(WidgetTester tester, Event shown, Timeline chat) =>
        tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            home: Scaffold(
              body: MessageContent(
                shown.getDisplayEvent(chat),
                sCommOriginal: shown,
                timeline: chat,
                textColor: Colors.black,
                linkColor: Colors.blue,
                borderRadius: BorderRadius.zero,
                selected: false,
                bigEmojis: const {},
              ),
            ),
          ),
        );

    testWidgets('it changes with reactions and looks like any other', (
      tester,
    ) async {
      final message = live(r'$10', _nice);
      final chat = timeline([message]);
      await show(tester, message, chat);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('come on, somebody', findRichText: true),
        findsOneWidget,
      );
      for (var i = 0; i < 4; i++) {
        chat.addAggregatedEvent(reaction('\$s$i', r'$10', '👍', '@u$i:b'));
      }
      await show(tester, message, chat);
      expect(
        find.textContaining('nice, lots of', findRichText: true),
        findsOneWidget,
      );
      expect(find.textContaining('live'), findsNothing);
    });

    testWidgets('an edited one still knows its reactions', (tester) async {
      final message = live(r'$11', 'return "old"');
      final chat = timeline([
        message,
        for (var i = 0; i < 4; i++) reaction('\$t$i', r'$11', '👍', '@u$i:b'),
        event(r'$e11', {
          'body': '* x',
          'm.new_content': {
            'msgtype': 'm.text',
            'body': _tagged(_nice),
            LiveMessages.key: true,
          },
          'm.relates_to': {'rel_type': 'm.replace', 'event_id': r'$11'},
        }),
      ]);
      await show(tester, message, chat);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('nice, lots of', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('one that fails is an ordinary message', (tester) async {
      for (final (id, code) in [
        (r'$12', 'return nothing'),
        (r'$13', 'return message.reply_to.content'),
      ]) {
        final message = live(id, code);
        await show(tester, message, timeline([message]));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(_tagged(code), findRichText: true),
          findsOneWidget,
        );
      }
    });
  });

  testWidgets('the message field shows the result or the mistake', (
    tester,
  ) async {
    final text = TextEditingController();
    addTearDown(text.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: SCommComposerPreview(room: room, text: text),
        ),
      ),
    );
    Future<void> type(String value, String shown) async {
      text.text = value;
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(shown, findRichText: true),
        findsOneWidget,
        reason: value,
      );
    }

    await type(_tagged(_nice), 'Send live messages');
    await SCommSettings.sendLiveMessages.setItem(true);
    await type('<s-comm code>return 1', 'has to end with');
    await type(_tagged('return 1 + 1'), '2');
    await type(_tagged('return os'), "there is no 'os' to use");
    await type('**done**', 'done');
    expect(find.textContaining('Not live'), findsNothing);
  });
}
