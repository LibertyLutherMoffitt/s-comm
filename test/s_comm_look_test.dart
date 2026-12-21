// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/look/fonts.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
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
