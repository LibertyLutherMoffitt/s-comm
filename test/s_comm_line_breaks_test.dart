// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/chat/events/html_message.dart';
import 'package:fluffychat/s_comm/line_breaks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as parser;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

String _shown(WidgetTester tester) =>
    tester.widget<RichText>(find.byType(RichText).first).text.toPlainText();

late Client _client;

Future<void> _pump(WidgetTester tester, String html) => tester.pumpWidget(
  MaterialApp(
    home: Material(
      child: HtmlMessage(
        html: html,
        room: Room(id: RoomId('!room:ws42.top'), client: _client),
        fontSize: 14,
        linkStyle: const TextStyle(),
        onOpen: (_) {},
      ),
    ),
  ),
);

void main() {
  setUpAll(() async => _client = await prepareTestClient());

  bool keeps(String html) => sCommPrepareNewlines(parser.parse(html).body!);

  test('plain text and simple bot HTML keep their lines', () {
    expect(keeps('Wordle & Other Games\nAlice 3/6\nBob 4/6'), isTrue);
    expect(keeps('<b>Wordle &amp; Other Games</b>\nAlice: <i>3/6</i>'), isTrue);
  });

  test('HTML that lays out its own lines is drawn as HTML', () {
    expect(keeps('<p>one\ntwo</p>'), isFalse);
    expect(keeps('one<br>\ntwo'), isFalse);
    expect(keeps('<ul>\n<li>a</li>\n</ul>'), isFalse);
    expect(keeps('one line'), isFalse);
  });

  test('spaces still collapse, lines stay', () {
    expect(sCommCollapseKeepingNewlines('a   b \r\n  c\td'), 'a b\nc d');
  });

  testWidgets('a plain multi-line message shows its lines', (tester) async {
    await _pump(tester, 'Wordle &amp; Other Games\n\nAlice 3/6\nBob 4/6\n');
    expect(_shown(tester), 'Wordle & Other Games\n\nAlice 3/6\nBob 4/6');
  });

  testWidgets('bot HTML with newlines shows its lines', (tester) async {
    await _pump(tester, '<b>Daily summary</b>\nAlice: 3/6\nBob: X/6');
    expect(_shown(tester), 'Daily summary\nAlice: 3/6\nBob: X/6');
  });

  testWidgets('markdown HTML is unchanged', (tester) async {
    await _pump(tester, '<p>soft\nbreak</p>\n<p>next</p>');
    expect(_shown(tester), 'soft break\n\nnext');
  });
}
