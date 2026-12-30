// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/events/html_message.dart';
import 'package:fluffychat/s_comm/formatting/composer_preview.dart';
import 'package:fluffychat/s_comm/formatting/languages.dart';
import 'package:fluffychat/s_comm/formatting/list_enter.dart';
import 'package:fluffychat/s_comm/formatting/markdown.dart';
import 'package:fluffychat/s_comm/formatting/maths.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' show parseFragment;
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
      (r'so \(x^2\) is', 'so ${_inline('x^2')} is'),
      (r'\( x \)2 and \(y\)', '${_inline('x')}2 and ${_inline('y')}'),
      (r'\[x+y\]', _block('x+y')),
      ('\\[\n  x\n  +y\n\\]\nend', '${_block('x +y')}<p>end</p>'),
      (r'so \[x\] is', 'so ${_inline('x')} is'),
      (r'`\(x\)`', r'<code>\(x\)</code>'),
      ('```\n\\[\nx\n\\]\n```', '<pre><code>\\[\nx\n\\]\n</code></pre>'),
      // Not formulas.
      (r'\\(x\\)', r'\(x\)'),
      (r'a \(b', 'a (b'),
      ('\\[a\nb', '[a<br/>b'),
      // Money.
      (r'$5/$6 each', r'$5/$6 each'),
      (r'cost $5 and $6', r'cost $5 and $6'),
      ('\$\$\$ money\nmore', '\$\$\$ money<br/>more'),
      // Spoilers, also with spaces inside the bars.
      ('||hidden||', '<span data-mx-spoiler="">hidden</span>'),
      ('|| hidden ||', '<span data-mx-spoiler="">hidden</span>'),
      (
        'a || b c || and ||d ||',
        'a <span data-mx-spoiler="">b c</span> and '
            '<span data-mx-spoiler="">d</span>',
      ),
      ('`|| code ||`', '<code>|| code ||</code>'),
      ('|| ||', '|| ||'),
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

  group('Code', () {
    /// The text in the spans of each colour.
    Map<String, List<String>> colors(String language, String code) {
      final body = parseFragment(sCommHighlight(code, language));
      expect(body.text, code);
      return {
        for (final span in body.querySelectorAll('span'))
          span.className.substring(5): [
            for (final other in body.querySelectorAll('span'))
              if (other.className == span.className) other.text,
          ],
      };
    }

    test('in cRust', () {
      expect(
        colors('cRust', '''
recipe parse(line) { // "no"
    knead ch in chars(line) { order (ch == "\\"<a>" with stuffed) { n += 1.5 } }
    lines = 2
}'''),
        {
          'keyword': ['recipe', 'knead', 'in', 'order', 'with'],
          'title': ['parse'],
          'comment': ['// "no"'],
          'built_in': ['chars'],
          'string': [r'"\"<a>"'],
          'literal': ['stuffed'],
          'number': ['1.5', '2'],
        },
      );
    });

    test('in Weave', () {
      expect(
        colors('weave', '''
# five
nicer :: Thread -> Fire
nicer s is and (twice s) (fires s through windows 3 through any sandwich)
sandwich _ is Shadow
[a b] as air through join "\\n"'''),
        {
          'comment': ['# five'],
          'title': ['nicer', 'nicer', 'sandwich'],
          'keyword': [
            '::', '->', 'is', 'through', 'through', 'is', 'as', 'through', //
          ],
          'type': ['Thread', 'Fire'],
          'built_in': [
            'and', 'fires', 'windows', 'any', 'air', 'join', //
          ],
          'number': ['3'],
          'variable': ['_'],
          'literal': ['Shadow'],
          'string': [r'"\n"'],
        },
      );
    });

    test('in Domain', () {
      expect(
        colors('domain', '''
# A search
Cursed Energy: stdin
Domain Expansion: Dijkstra from 0 0
Cursed Technique: Count By "x" technically fine
    Using: (g) -> at(g, rows(g) - 1)
Consider n As 3
Reveal: stdout'''),
        {
          'comment': ['# A search', 'technically fine'],
          'keyword': [
            'Cursed Energy:', 'Domain Expansion:', 'from', //
            'Cursed Technique:', '->', 'Consider', 'As', 'Reveal:',
          ],
          'literal': ['stdin', 'stdout'],
          'title': ['Dijkstra', 'Count By'],
          'number': ['0', '0', '1', '3'],
          'string': ['"x"'],
          'attr': ['    Using'],
          'built_in': ['at', 'rows'],
          'variable': ['n'],
        },
      );
    });

    test('in Domain with a block of Python', () {
      final found = colors('domain', '''
Domain Expansion: Python : List<Text> -> List<Int>
    import sys

    print("Count By")
Reveal: stdout''');
      expect(found['keyword'], containsAll(['import', 'Reveal:']));
      expect(found['string'], ['"Count By"']);
      expect(found['title'], ['Python']);
      expect(colors('domain', 'Reveal: Weave\n    is')['keyword'], [
        'Reveal:',
        'is',
      ]);
    });

    test('in others as before', () {
      expect(colors('dart', 'final x = 1;')['keyword'], ['final']);
      expect(colors('reflex', 'a <b>'), isEmpty);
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

    testWidgets('has a button to copy each block of code', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      await show(tester, sCommMarkdown('`no`'));
      expect(find.byIcon(Icons.copy_outlined), findsNothing);
      await show(
        tester,
        sCommMarkdown('```\na <b>\n\n  c\n```\n\n- x\n  ```\n  y\n  ```'),
        width: 100,
      );
      await tester.tap(find.byIcon(Icons.copy_outlined).first);
      await tester.pump();
      expect(copied, 'a <b>\n\n  c');
      expect(find.byIcon(Icons.check), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.byIcon(Icons.check), findsNothing);
    });

    testWidgets('knows the formula at a place', (tester) async {
      await show(tester, sCommMarkdown(r'so $x^2=y$ and $z$'));
      final context = tester.element(find.byType(HtmlMessage));
      String? at(Finder finder) =>
          SCommMaths.sourceAt(context, tester.getCenter(finder));
      expect(at(find.byType(Math).first), 'x^2=y');
      // Drawn in parts, but still one formula.
      expect(at(find.byType(Math).at(1)), 'x^2=y');
      expect(at(find.byType(Math).last), 'z');
      expect(SCommMaths.sourceAt(context, const Offset(2, 2)), null);
    });

    test('lists its formulas, without the one it replies to', () {
      expect(
        SCommMaths.sourcesIn(
          '<mx-reply>${_inline('no')}</mx-reply>'
          '${sCommMarkdown('\$a<b\$\n\n\$\$c\$\$')}',
        ),
        ['a<b', 'c'],
      );
    });

    group('being written', () {
      test('has a preview if formatting changes it', () {
        String? html(String text) => SCommComposerPreview.htmlOf(room, text);
        for (final text in [
          'hi', 'a\nb', 'a\n\nb', '1 < 2', ':fire:', 'https://a.b', //
          '/plain **a**', '/join **a**', r'$5/$6', ' ',
        ]) {
          expect(html(text), null, reason: text);
        }
        expect(html('**a**'), '<strong>a</strong>');
        expect(html('/me **a**'), '<strong>a</strong>');
        expect(html('/confetti **a**'), '<strong>a</strong> 🎉');
        expect(html(r'\(x\)'), _inline('x'));
      });

      testWidgets('shows it, and what is wrong with it', (tester) async {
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
        expect(find.byType(HtmlMessage), findsNothing);
        text.text = r'so $x$';
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(find.byType(Math), findsOneWidget);
        text.text = r'so $\frac{x$';
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(find.textContaining('Not valid LaTeX'), findsOneWidget);
        text.text = List.filled(80, '- a').join('\n');
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(
          tester.getSize(find.byType(SCommComposerPreview)).height,
          lessThanOrEqualTo(600 / 5),
        );
        text.clear();
        await tester.pump();
        expect(find.byType(HtmlMessage), findsNothing);
        await tester.pumpAndSettle();
      });
    });

    testWidgets('keeps the line breaks of plain text', (tester) async {
      await show(tester, sCommPlainHtml('one\ntwo'));
      expect(find.text('one\ntwo', findRichText: true), findsOneWidget);
    });
  });
}
