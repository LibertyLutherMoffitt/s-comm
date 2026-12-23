// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/look/fonts.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/look/peek.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  LookPreset preset(String id) =>
      SCommLook.presets.singleWhere((p) => p.id == id);
  Future<void> apply(String id) =>
      SCommLook.applyPreset(preset(id), setPrimaryColor: (_) async {});

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    // The store outlives a test.
    await SCommSettings.font.reset();
    SCommPeek.reset();
  });

  test('AMOLED Runic is runes in white on black, in dark mode only', () async {
    await apply('amoled_runic');
    expect(SCommLook.textFontFamily, SCommFonts.runic);
    final dark = SCommLook.adjust(
      ColorScheme.fromSeed(seedColor: Colors.red, brightness: Brightness.dark),
    );
    expect(dark.surface, Colors.black);
    for (final text in [
      dark.onSurface,
      dark.onSurfaceVariant,
      dark.primary,
      dark.onPrimaryContainer,
    ]) {
      expect(text, Colors.white);
    }
    final light = ColorScheme.fromSeed(seedColor: Colors.red);
    expect(SCommLook.adjust(light), light);
    expect(
      SCommLook.exactText?.fontFamily,
      SCommFonts.jetBrainsMono,
      reason: 'keys and passwords need upper and lower case',
    );
  });

  testWidgets('th is one thorn, even in spaced out text', (tester) async {
    await tester.runAsync(
      () =>
          (FontLoader(SCommFonts.runic)..addFont(
                rootBundle.load('assets/fonts/SCommRunic-Regular.ttf'),
              ))
              .load(),
    );
    double width(String text, double spacing) {
      final painter = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: SCommFonts.runic,
            fontSize: 100,
            letterSpacing: spacing,
          ),
        ),
      )..layout();
      return painter.width;
    }

    for (final th in ['th', 'Th', 'TH']) {
      expect(width(th, 0), width('þ', 0));
      expect(width(th, 0.5), lessThan(width('t', 0) + width('h', 0) - 10));
    }
    expect(width('ht', 0), greaterThan(width('th', 0) + 10));
  });

  testWidgets('F2 and the button show Latin letters for a while', (
    tester,
  ) async {
    HardwareKeyboard.instance.addHandler(SCommPeek.onKey);
    addTearDown(() => HardwareKeyboard.instance.removeHandler(SCommPeek.onKey));
    // Without the runes, F2 is left alone and there is no button.
    expect(await tester.sendKeyDownEvent(SCommPeek.key), isFalse);
    expect(await tester.sendKeyUpEvent(SCommPeek.key), isFalse);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SCommPeekButton())),
    );
    expect(find.byType(IconButton), findsNothing);

    await apply('amoled_runic');
    await tester.pump();
    expect(SCommLook.showsRunes, isTrue);
    expect(await tester.sendKeyDownEvent(SCommPeek.key), isTrue);
    expect(SCommLook.showsRunes, isFalse);
    expect(SCommLook.textFontFamily, isNot(SCommFonts.runic));
    expect(SCommLook.exactFont, SCommFonts.jetBrainsMono);
    await tester.sendKeyUpEvent(SCommPeek.key);
    expect(SCommLook.showsRunes, isTrue);

    await tester.sendKeyDownEvent(SCommPeek.key);
    SCommPeek.release();
    expect(SCommLook.showsRunes, isTrue, reason: 'window lost the focus');
    await tester.sendKeyUpEvent(SCommPeek.key);

    await tester.tap(find.byType(IconButton));
    await tester.pump();
    expect(SCommLook.showsRunes, isFalse);
    await apply('amoled_runic');
    expect(SCommLook.showsRunes, isTrue, reason: 'picked the runes again');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('confirmation dialogs are in Latin letters', (tester) async {
    await apply('amoled_runic');
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: SCommFonts.runic),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Builder(
          builder: (c) {
            context = c;
            return const Text('page');
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    showOkCancelAlertDialog(
      context: context,
      title: 'Leave?',
      message: 'See https://x.org/AbC',
    );
    await tester.pumpAndSettle();
    final fonts = <String?>{};
    for (final text in tester.widgetList<RichText>(
      find.descendant(
        of: find.byWidgetPredicate((w) => w is AlertDialog),
        matching: find.byType(RichText),
      ),
    )) {
      fonts.add(text.text.style?.fontFamily);
    }
    expect(fonts, isNotEmpty);
    expect(fonts, isNot(contains(SCommFonts.runic)));
  });

  test('other presets drop the runes but keep a font chosen by hand', () async {
    await apply('amoled_runic');
    await apply('amoled');
    expect(SCommLook.font, SCommFont.system);
    expect(SCommLook.whiteText(Brightness.dark), isFalse);
    expect(SCommLook.exactText, isNull);

    await SCommSettings.font.setItem(SCommFont.jetBrainsMono.name);
    await apply('signal');
    expect(SCommLook.font, SCommFont.jetBrainsMono);
  });
}
