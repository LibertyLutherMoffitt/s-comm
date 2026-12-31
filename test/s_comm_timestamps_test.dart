// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/events/html_message.dart';
import 'package:fluffychat/s_comm/formatting/composer_preview.dart';
import 'package:fluffychat/s_comm/formatting/markdown.dart';
import 'package:fluffychat/s_comm/formatting/timestamps.dart';
import 'package:fluffychat/s_comm/reply_thumbnail.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

void main() {
  late Room room;

  setUp(() async {
    room = Room(
      id: RoomId('!room:example.org'),
      client: await prepareTestClient(loggedIn: true),
    );
    await SCommSettings.timestamps.setItem(true);
  });

  test('it says how far away a time is', () {
    final now = DateTime(2026, 6, 15, 12);
    String at(Duration away) => sCommRelativeTime(now.add(away), now);
    expect(at(Duration.zero), 'now');
    expect(at(const Duration(seconds: 1)), 'in 1 second');
    expect(at(const Duration(seconds: -45)), '45 seconds ago');
    expect(at(const Duration(seconds: 60)), 'in 1 minute');
    expect(at(const Duration(minutes: 59, seconds: 50)), 'in 1 hour');
    expect(at(const Duration(hours: -3)), '3 hours ago');
    expect(at(const Duration(hours: 23, minutes: 50)), 'in 1 day');
    expect(at(const Duration(days: 29)), 'in 29 days');
    expect(at(const Duration(days: 31)), 'in 1 month');
    expect(at(const Duration(days: 340)), 'in 11 months');
    expect(at(const Duration(days: -350)), '1 year ago');
    expect(at(const Duration(days: 800)), 'in 2 years');
  });

  test('what is typed becomes a time that other apps can read', () {
    const time =
        '<time datetime="2027-01-02T18:30:00.000Z" data-scomm-time="R">'
        '2 Jan 2027, 18:30 UTC</time>';
    expect(sCommMarkdown('See you <t:1798914600:R>!'), 'See you $time!');
    expect(sCommMarkdown('**<t:1798914600:R>**'), '<strong>$time</strong>');
    expect(sCommMarkdown('<t:1798914600>'), contains('data-scomm-time="f"'));
    expect(
      SCommTimestamps.write(DateTime.utc(2027, 1, 2, 18, 30), .relative),
      '<t:1798914600:R>',
    );
    expect(SCommComposerPreview.htmlOf(room, '<t:1798914600:R>'), time);
    // From an app that doesn't know them.
    expect(SCommTimestamps.mark('&lt;t:1798914600:R&gt;'), time);
  });

  test('what is not a time, or in code, stays', () async {
    for (final text in [
      '`<t:1798914600:R>`',
      '```\n<t:1798914600:R>\n```',
      '<t:1798914600:x>',
      '<t:9999999999999:R>',
      '<t:soon>',
    ]) {
      expect(sCommMarkdown(text), isNot(contains('<time')), reason: text);
    }
    const attribute = '<a href="x&lt;t:1&gt;">x</a>&lt;t:';
    expect(SCommTimestamps.mark(attribute), attribute);
    await SCommSettings.timestamps.setItem(false);
    expect(sCommMarkdown('<t:1798914600:R>'), isNot(contains('<time')));
  });

  test('previews have the time, not the code for it', () {
    final event = Event(
      type: EventTypes.Message,
      content: {
        'msgtype': 'm.text',
        'body': '**Party** <t:1798914600:R>, a < b',
      },
      eventId: EventId(r'$1'),
      senderId: UserId('@a:example.org'),
      originServerTs: DateTime.now(),
      room: room,
    );
    for (final preview in [sCommPollPreview(event), sCommPictureLabel(event)]) {
      expect(preview, matches(r'^Party \d+ Jan.*, \d\d:\d\d, a < b$'));
    }
  });

  testWidgets('it is drawn in the reader\'s time zone, and keeps up', (
    tester,
  ) async {
    Future<void> show(String html) => tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: HtmlMessage(
            html: html,
            room: room,
            fontSize: 16,
            linkStyle: const TextStyle(),
            onOpen: (_) {},
          ),
        ),
      ),
    );
    final soon = DateTime.now().add(const Duration(hours: 3));
    await show(sCommMarkdown(SCommTimestamps.write(soon, .relative)));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('in 3 hours'), findsOneWidget);
    // Another app's, with another zone.
    await show('<time datetime="2027-01-02T20:30:00+02:00">x</time>');
    await tester.pump(const Duration(seconds: 1));
    final local = DateTime.utc(2027, 1, 2, 18, 30).toLocal();
    expect(find.textContaining('January ${local.day}, 2027'), findsOneWidget);
    // One that can't be read shows what's inside.
    await show('<time datetime="soon">whenever</time>');
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('whenever', findRichText: true), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    // The database warns after 10 seconds, on the test's clock.
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('one is put where the cursor is', (tester) async {
    final text = TextEditingController(text: 'At !')
      ..selection = const TextSelection.collapsed(offset: 3);
    addTearDown(text.dispose);
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                TextField(controller: text, focusNode: focus),
                TextButton(
                  onPressed: () => SCommTimestamps.insert(context, text, focus),
                  child: const Text('Insert'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Insert'));
    await tester.pumpAndSettle();
    // "2 days ago" is a time too.
    final picker = tester.widget<DatePickerDialog>(
      find.byType(DatePickerDialog),
    );
    expect(picker.firstDate.isBefore(DateTime(2000)), isTrue);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Keeps itself up to date'));
    await tester.pumpAndSettle();
    expect(text.text, matches(r'^At <t:\d+:R>!$'));
    // To go on typing.
    expect(focus.hasFocus, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });
}
