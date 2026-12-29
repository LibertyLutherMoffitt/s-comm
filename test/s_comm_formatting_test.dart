// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/events/html_message.dart';
import 'package:fluffychat/s_comm/formatting/list_enter.dart';
import 'package:fluffychat/s_comm/formatting/markdown.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

String _inline(String tex) =>
    '<span data-mx-maths="$tex"><code>$tex</code></span>';
String _block(String tex) =>
    '<div data-mx-maths="$tex"><pre><code>$tex</code></pre></div>';

void main() {
  group('Markdown', () {
    for (final (text, html) in [
      ('a\nb', 'a<br/>b'),
      ('a\n\nb', '<p>a</p><p>b</p>'),
      // Two spaces or a backslash don't break the line twice.
      ('one  \ntwo', 'one<br/>two'),
      ('one\\\ntwo', 'one<br/>two'),
      // Code is shown as it was typed.
      ('`a<b>`', '<code>a&lt;b&gt;</code>'),
      ('```\nx<y>\n```', '<pre><code>x&lt;y&gt;\n</code></pre>'),
      ('```\na\n\n\n\nb\n```', '<pre><code>a\n\n\n\nb\n</code></pre>'),
      ('```\na  \n\$\$\n```', '<pre><code>a  \n\$\$\n</code></pre>'),
      (r'`$$a$$` `$5/$6`', r'<code>$$a$$</code> <code>$5/$6</code>'),
      // Typed HTML stays text.
      ('<b>hi</b> 1 < 2', '&lt;b&gt;hi&lt;/b&gt; 1 &lt; 2'),
      ('> q\n\nr', '<blockquote><p>q</p></blockquote><p>r</p>'),
      // Formulas.
      (r'so $x^2$ is', 'so ${_inline('x^2')} is'),
      (r'$a<b$ and $c>d$', '${_inline('a&lt;b')} and ${_inline('c&gt;d')}'),
      (r'$$x+y$$', _block('x+y')),
      ('\$\$\na \\\\\n\nb\n\$\$\nend', '${_block(r'a \\  b')}<p>end</p>'),
      (r'x $$ a $$ y', 'x ${_inline('a')} y'),
      ('\$\$a\$\$ then\nmore', '${_inline('a')} then<br/>more'),
      // Money.
      (r'$5/$6 each', r'$5/$6 each'),
      (r'cost $5 and $6', r'cost $5 and $6'),
      ('\$\$\$ money\nmore', '\$\$\$ money<br/>more'),
    ]) {
      test(text.replaceAll('\n', '⏎'), () => expect(sCommMarkdown(text), html));
    }

    test('plain text keeps its line breaks', () {
      expect(
        sCommPlainHtml('a <b>\r\n&amp;\nc'),
        'a &lt;b&gt;<br>&amp;amp;<br>c',
      );
    });
  });

  group('Enter in a list', () {
    String? next(String text) {
      final value = sCommNextListItem(
        TextEditingValue(
          text: text.replaceFirst('|', ''),
          selection: TextSelection.collapsed(offset: text.indexOf('|')),
        ),
      );
      return value?.text.replaceRange(
        value.selection.start,
        value.selection.start,
        '|',
      );
    }

    for (final (before, after) in [
      ('- a|', '- a\n- |'),
      ('- a|\n- c', '- a\n- |\n- c'),
      ('- [x] a|', '- [x] a\n- [ ] |'),
      ('9. a|', '9. a\n10. |'),
      ('- a\n  * b|', '- a\n  * b\n  * |'),
      ('- |', null),
      ('a|', null),
      ('-a|', null),
    ]) {
      test(before.replaceAll('\n', '⏎'), () => expect(next(before), after));
    }

    test('nowhere', () {
      expect(sCommNextListItem(const TextEditingValue(text: '- a')), null);
    });
  });

  group('A message', () {
    late Room room;
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      room = Room(id: RoomId('!r:b'), client: await prepareTestClient());
    });

    Future<void> show(WidgetTester tester, String html, {double? width}) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                child: HtmlMessage(
                  html: html,
                  room: room,
                  fontSize: 16,
                  linkStyle: const TextStyle(),
                  onOpen: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    testWidgets('draws formulas, also in narrow bubbles and tables', (
      tester,
    ) async {
      const tex = r'\frac{a}{b}+\sqrt{x}=\sum_{i=0}^n x_i+c+d+e+f+g+h+i+j';
      await show(
        tester,
        '${sCommMarkdown('so \$$tex\$ is\n\n\$\$$tex\$\$')}'
        '${sCommMarkdown('|a|b|\n|-|-|\n|\$$tex\$|\$x\$|')}',
        width: 120,
      );
      expect(find.byType(Math), findsWidgets);
      expect(find.textContaining('frac', findRichText: true), findsNothing);
    });

    testWidgets('shows what is not LaTeX as it is', (tester) async {
      await show(tester, sCommMarkdown(r'$\frac{a$'));
      expect(find.byType(Math), findsNothing);
      expect(find.textContaining(r'\frac{a', findRichText: true), findsWidgets);
    });

    testWidgets('keeps the line breaks of plain text', (tester) async {
      await show(tester, sCommPlainHtml('one\ntwo'));
      expect(find.text('one\ntwo', findRichText: true), findsOneWidget);
    });
  });
}
