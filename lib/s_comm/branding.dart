// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:material_ui/material_ui.dart';

/// Swaps FluffyChat's name for ours in a translated string, so we don't
/// have to edit upstream's translations.
String brand(String text) =>
    text.replaceAll('FluffyChat', AppSettings.applicationName.value);

/// The ws42 watermelon picture behind Element Web's login on ws42.top.
const sCommLoginBackground = DecorationImage(
  image: AssetImage('assets/s-comm/ws42-login.webp'),
  fit: BoxFit.cover,
);
