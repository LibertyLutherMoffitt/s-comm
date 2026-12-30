// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:dynamic_color/dynamic_color.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/look/fonts.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/look/look_settings.dart';
import 'package:fluffychat/s_comm/look/peek.dart';
import 'package:fluffychat/s_comm/look/shared_theme.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/theme_builder.dart';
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
    await SCommSettings.runes.reset();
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

  test('runes turned on by hand stay with every look', () async {
    await SCommSettings.font.setItem(SCommFont.jetBrainsMono.name);
    await SCommLook.setRunes(true);
    for (final id in ['signal', 'amoled_runic', 'discord']) {
      await apply(id);
      expect(SCommLook.showsRunes, isTrue, reason: id);
      expect(SCommSettings.themePreset.value, id);
    }
    await SCommLook.setFont(SCommFont.jetBrainsMono);
    expect(SCommLook.showsRunes, isTrue);
    SCommPeek.toggle();
    expect(SCommLook.textFontFamily, SCommFonts.jetBrainsMono);
    SCommPeek.toggle();
    await SCommLook.setRunes(false);
    expect(SCommLook.textFontFamily, SCommFonts.jetBrainsMono);
    expect(SCommLook.exactText, isNull);
  });

  test('the switch also turns off runes that came with a look', () async {
    await apply('amoled_runic');
    expect(SCommLook.runes, isTrue);
    await SCommLook.setRunes(false);
    expect(SCommLook.showsRunes, isFalse);
    expect(SCommLook.amoled, isTrue);

    // Picking a font keeps them.
    await apply('amoled_runic');
    await SCommLook.setFont(SCommFont.jetBrainsMono);
    expect(SCommLook.showsRunes, isTrue);
  });

  test('a shared theme has the runes, also for an older s-comm', () async {
    Object? font() =>
        (SCommSharedTheme.current('x')['settings'] as Map)['font'];
    expect(font(), 'system');
    await SCommLook.setRunes(true);
    expect(font(), 'runic');
  });

  testWidgets('Settings > Style has a switch for the runes', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(600, 3000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ThemeBuilder(
        builder: (context, mode, color) => const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: SCommLookSettings()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final runes = find.widgetWithText(SwitchListTile, 'Rune letters');
    await tester.tap(runes);
    await tester.pumpAndSettle();
    expect(SCommLook.showsRunes, isTrue);
    expect(tester.widget<SwitchListTile>(runes).value, isTrue);
    await tester.tap(find.text('Signal'));
    await tester.pumpAndSettle();
    expect(SCommLook.showsRunes, isTrue);
    await tester.tap(runes);
    await tester.pumpAndSettle();
    expect(SCommLook.showsRunes, isFalse);
  });

  testWidgets('picking a look updates the switches beside it', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(600, 3000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ThemeBuilder(
        builder: (context, mode, color) => const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: SCommLookSettings()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    bool isOn(String title) => tester
        .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, title))
        .value;
    for (final id in ['amoled_runic', SCommLook.defaultPresetId]) {
      final look = preset(id);
      await tester.tap(find.widgetWithText(ChoiceChip, look.name));
      await tester.pumpAndSettle();
      expect(isOn('AMOLED black'), look.amoled);
      expect(isOn('White text'), look.whiteText);
    }
  });

  testWidgets("the default is brass, not the system's colour", (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      DynamicColorPlugin.channel,
      (call) async => call.method == DynamicColorPlugin.accentColorMethodName
          ? 0xFF0000FF
          : null,
    );
    addTearDown(
      () =>
          messenger.setMockMethodCallHandler(DynamicColorPlugin.channel, null),
    );
    Color? system;
    Color? seed;
    await tester.pumpWidget(
      ThemeBuilder(
        builder: (context, mode, color) {
          seed = color;
          return DynamicColorBuilder(
            builder: (light, _) {
              system = light?.primary;
              return const SizedBox.shrink();
            },
          );
        },
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(system, isNotNull, reason: 'the system has a colour to offer');
    expect(
      seed ?? Color(AppSettings.colorSchemeSeedInt.value),
      SCommLook.brass,
    );
  });
}
