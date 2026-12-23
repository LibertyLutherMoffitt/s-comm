// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/widgets/theme_builder.dart';
import 'package:material_ui/material_ui.dart';

/// Swaps FluffyChat's name and website for ours in a translated string, so we
/// don't have to edit upstream's translations. The website becomes our
/// releases page, as the strings that mention it say to install the app there.
String brand(String text) => text
    .replaceAll('https://fluffychat.im', AppConfig.changelogUrl)
    .replaceAll('fluffychat.im', AppConfig.changelogUrl)
    .replaceAll('FluffyChat', AppSettings.applicationName.value);

/// An invite from [template], branded before the name and link go in, so
/// neither of those gets rewritten.
String brandInvite(
  String Function(String username, String link) template,
  String username,
  String link,
) => brand(
  template('\u0001', '\u0002'),
).replaceAll('\u0002', link).replaceAll('\u0001', username);

/// The ws42 watermelon picture behind Element Web's login on ws42.top.
const sCommLoginBackground = DecorationImage(
  image: AssetImage('assets/s-comm/ws42-login.webp'),
  fit: BoxFit.cover,
);

/// The sign-in card: dark and see-through, so more of the picture shows.
const sCommLoginCardColor = Color(0xA6101214);

/// Sign-in pages are always dark, whatever the app's own theme, with
/// see-through scaffolds and app bars so the card colour shows.
class SCommLoginTheme extends StatelessWidget {
  final Widget child;
  const SCommLoginTheme({super.key, required this.child});

  /// The theme itself, for pages that pick colours above the `LoginScaffold`
  /// they return, where `Theme.of` is still the app's own theme.
  static ThemeData of(BuildContext context) {
    final dark = FluffyThemes.buildTheme(
      context,
      Brightness.dark,
      ThemeController.of(context).primaryColor,
    );
    return dark.copyWith(
      scaffoldBackgroundColor: Colors.transparent,
      appBarTheme: dark.appBarTheme.copyWith(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(data: of(context), child: child);
}

/// FluffyChat's "Support FluffyChat" menu item is hidden in s-comm. A getter,
/// not a constant, so the upstream code stays compiled and its text in use.
bool get sCommShowsUpstreamDonation => false;
