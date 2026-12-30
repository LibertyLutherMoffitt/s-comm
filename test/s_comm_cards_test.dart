// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/cards/card.dart';
import 'package:fluffychat/s_comm/cards/card_view.dart';
import 'package:fluffychat/s_comm/reply_thumbnail.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

const _full = '''
<card color="#d01d38" icon="🍉">
  <title>Build 412</title>
  <subtitle>s-comm &amp; friends</subtitle>
  <text>**Two** tests failed</text>
  <field name="Branch">main</field>
  <progress value="3" max="4">Tests</progress>
  <time at="2030-01-02T03:04:00Z">Next run</time>
  <image src="mxc://example.org/abc" alt="A graph"/>
  <divider/>
  <button href="https://example.org/412">Open</button>
  <button send="!retry 412">Try again</button>
  <footer>From CI</footer>
</card>
And more after it.''';

void main() {
  late Room room;

  setUp(() async {
    room = Room(
      id: RoomId('!room:example.org'),
      client: await prepareTestClient(loggedIn: true),
    );
    await SCommSettings.cards.setItem(true);
  });

  Event message(String body) => Event(
    type: EventTypes.Message,
    content: {'msgtype': 'm.text', 'body': body},
    eventId: EventId(r'$card'),
    senderId: UserId('@bot:example.org'),
    originServerTs: DateTime.now(),
    room: room,
  );

  test('a card with everything', () {
    final card = SCommCard.parse(_full)!;
    expect(card.title, 'Build 412');
    expect(card.subtitle, 's-comm & friends');
    expect(card.icon, '🍉');
    expect(card.color, 0xFFD01D38);
    expect(card.rest, 'And more after it.');
    expect(card.parts.map((part) => part.runtimeType), [
      CardText,
      CardField,
      CardProgress,
      CardTime,
      CardImage,
      CardDivider,
      CardButton,
      CardButton,
      CardText,
    ]);
    expect((card.parts[2] as CardProgress).done, 0.75);
    expect(
      (card.parts[3] as CardTime).at.toUtc(),
      DateTime.utc(2030, 1, 2, 3, 4),
    );
    expect((card.parts[7] as CardButton).message, '!retry 412');
    expect((card.parts.last as CardText).quiet, isTrue);
  });

  test('only at the start of a message, and never empty', () {
    for (final text in [
      'Look: <card><title>x</title></card>',
      '<card>',
      '<card></card>',
      '<cardboard><title>x</title></cardboard>',
      '<card <title>x</title>',
      'hello',
    ]) {
      expect(SCommCard.parse(text), isNull, reason: text);
    }
  });

  test('what is not a tag is text, and one left open ends with the card', () {
    final card = SCommCard.parse('<card>1 < 2 and <b>x</b>\n<text>open</card>');
    expect(card!.parts.map((part) => (part as CardText).text), [
      '1 < 2 and <b>x</b>',
      'open',
    ]);
  });

  test('leaves out what could do harm', () {
    for (final part in [
      '<image src="https://example.org/spy.png"/>',
      '<button href="javascript:alert(1)">x</button>',
      '<button href="file:///etc/passwd">x</button>',
      '<button send="/leave">x</button>',
      '<button send="">x</button>',
      '<progress value="NaN">x</progress>',
      '<progress value="1" max="0">x</progress>',
      '<time at="soon">x</time>',
    ]) {
      final card = SCommCard.parse('<card><title>t</title>$part</card>');
      expect(card!.parts, isEmpty, reason: part);
    }
    final many = SCommCard.parse('<card>${'<divider/>' * 500}</card>');
    expect(many!.parts, hasLength(40));
  });

  test('other apps get HTML with nothing of its own let through', () {
    final html = SCommCard.parse(_full)!.html;
    expect(html, contains('<strong>🍉 Build 412</strong>'));
    expect(html, contains('<a href="https://example.org/412">Open</a>'));
    expect(html, contains('2030-01-02 03:04 UTC'));
    final sly = SCommCard.parse(
      '<card><title>&lt;script&gt;</title>'
      '<field name="&lt;img&gt;">&lt;b&gt;</field></card>',
    )!.html;
    expect(sly, isNot(contains('<script>')));
    expect(sly, isNot(contains('<img>')));
    expect(sly, isNot(contains('<b>')));
  });

  test('previews show the title, and only while cards are on', () async {
    final event = message(_full);
    expect(sCommPollPreview(event), '🍉 Build 412');
    expect(sCommPictureLabel(event), '🍉 Build 412');
    expect(sCommPollPreview(message('hello')), isNull);
    await SCommSettings.cards.setItem(false);
    expect(sCommPollPreview(event), isNull);
    expect(SCommCardView.cardFor(event), isNull);
  });

  testWidgets('it draws, and asks before it sends', (tester) async {
    final view = SCommCardView.cardFor(message(_full))!;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(body: SingleChildScrollView(child: view)),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Build 412'), findsOneWidget);
    expect(find.text('main'), findsOneWidget);
    expect(find.text('75%'), findsOneWidget);
    expect(find.textContaining('Next run'), findsOneWidget);
    await tester.ensureVisible(find.text('Try again'));
    await tester.tap(find.text('Try again'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Send this as you?'), findsOneWidget);
    expect(find.text('!retry 412'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Send this as you?'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    // The database warns after 10 seconds, on the test's clock.
    await tester.pump(const Duration(seconds: 11));
  });
}
