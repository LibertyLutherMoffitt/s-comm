// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/go_secure/cipher.dart';
import 'package:fluffychat/s_comm/go_secure/signal_view.dart';
import 'package:fluffychat/s_comm/go_secure/style.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _secret = 'Meet at the harbour at nine';

void main() {
  final key = GoSecureCipher.randomBytes(GoSecureCipher.keyLength);
  final signal = GoSecureSignal.tryParse(
    GoSecureCipher.seal(_secret, key: key, keyGroup: 'KVZ', context: 'here'),
  )!;
  var opened = 0;

  setUp(() async {
    opened = 0;
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  Widget view({
    GoSecureReveal reveal = GoSecureReveal.hold,
    GoSecureStyle style = GoSecureStyle.machine,
    bool hasKey = true,
    double width = 390,
    double textScale = 1,
    bool reduceMotion = false,
  }) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(800, 600),
        textScaler: TextScaler.linear(textScale),
        disableAnimations: reduceMotion,
      ),
      child: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: GoSecureSignalView(
              signal: signal,
              hasKey: hasKey,
              open: () {
                opened++;
                return const GoSecureText(_secret);
              },
              reveal: reveal,
              style: style,
              color: Colors.white,
              textBuilder: (context, text, color) => Text(text.text),
            ),
          ),
        ),
      ),
    ),
  );

  Offset letters(WidgetTester tester) =>
      tester.getCenter(find.byType(GoSecureSignalView));

  testWidgets('is only readable while it is held', (tester) async {
    await tester.pumpWidget(view());
    expect(find.text(_secret), findsNothing);
    expect(opened, 0, reason: 'nothing is decrypted before it is asked for');

    final finger = await tester.startGesture(letters(tester));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text(_secret), findsOneWidget);

    await finger.up();
    await tester.pumpAndSettle();
    expect(find.text(_secret), findsNothing);
  });

  testWidgets('seals again when the hold is interrupted', (tester) async {
    await tester.pumpWidget(view());
    final finger = await tester.startGesture(letters(tester));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text(_secret), findsOneWidget);
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(find.text(_secret), findsNothing);
  });

  testWidgets('a tap does nothing when set to hold', (tester) async {
    await tester.pumpWidget(view());
    await tester.tapAt(letters(tester));
    await tester.pumpAndSettle();
    expect(opened, 0);
  });

  testWidgets('opens and seals on a tap when set to tap', (tester) async {
    await tester.pumpWidget(view(reveal: GoSecureReveal.tap));
    await tester.tapAt(letters(tester));
    await tester.pumpAndSettle();
    expect(find.text(_secret), findsOneWidget);
    await tester.tapAt(letters(tester));
    await tester.pumpAndSettle();
    expect(find.text(_secret), findsNothing);
  });

  testWidgets('is always open when set to always', (tester) async {
    await tester.pumpWidget(view(reveal: GoSecureReveal.always));
    await tester.pumpAndSettle();
    expect(find.text(_secret), findsOneWidget);
    await tester.pumpWidget(view());
    await tester.pumpAndSettle();
    expect(find.text(_secret), findsNothing);
  });

  testWidgets('stays sealed without the key', (tester) async {
    for (final reveal in GoSecureReveal.values) {
      await tester.pumpWidget(view(reveal: reveal, hasKey: false));
      final finger = await tester.startGesture(letters(tester));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(find.text(_secret), findsNothing, reason: reveal.name);
      expect(find.text('No key on this device'), findsOneWidget);
      await finger.up();
      await tester.pumpWidget(const SizedBox());
    }
    expect(opened, 0);
  });

  testWidgets('disappears at once when the key is burned', (tester) async {
    await tester.pumpWidget(view(reveal: GoSecureReveal.always));
    await tester.pumpAndSettle();
    await tester.pumpWidget(view(reveal: GoSecureReveal.always, hasKey: false));
    expect(find.text(_secret), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('No key on this device'), findsOneWidget);
  });

  testWidgets('can be read with a screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(view());
    final node = tester.getSemantics(find.bySemanticsLabel('Sealed message'));
    tester.semantics.performAction(
      find.semantics.byLabel('Sealed message'),
      SemanticsAction.tap,
    );
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    await tester.pumpAndSettle();
    expect(find.text(_secret), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('skips the animation with reduced motion or when turned off', (
    tester,
  ) async {
    Future<void> expectInstant(Widget widget) async {
      await tester.pumpWidget(widget);
      await tester.tapAt(letters(tester));
      await tester.pump();
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.text(_secret), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }

    await expectInstant(view(reveal: GoSecureReveal.tap, reduceMotion: true));
    await SCommSettings.goSecureAnimations.setItem(false);
    await expectInstant(view(reveal: GoSecureReveal.tap));
  });

  testWidgets('fits any width, text size and look', (tester) async {
    for (final style in GoSecureStyle.values) {
      for (final width in const [120.0, 200.0, 280.0, 390.0, 700.0]) {
        for (final scale in const [0.8, 1.0, 2.0]) {
          await tester.pumpWidget(
            view(style: style, width: width, textScale: scale),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '${style.name} at $width, text × $scale',
          );
          // The lock stays in the corner, 14 from the edge of the message.
          final message = tester.getRect(find.byType(GoSecureSignalView));
          final lock = tester.getRect(find.byIcon(Icons.lock_outlined));
          expect(lock.right, lessThanOrEqualTo(message.right));
          if (width == 280 && scale == 1) {
            expect(message.right - lock.right, closeTo(14, 4));
          }
        }
      }
    }
  });
}
