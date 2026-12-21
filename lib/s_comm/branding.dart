// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';

/// Swaps FluffyChat's name for ours in a translated string, so we don't
/// have to edit upstream's translations.
String brand(String text) =>
    text.replaceAll('FluffyChat', AppSettings.applicationName.value);
