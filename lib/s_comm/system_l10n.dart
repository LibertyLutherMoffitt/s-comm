// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:flutter/widgets.dart';

/// The texts in the system's language, for use without a [BuildContext].
///
/// [lookupL10n] throws for a language the app isn't translated to, which
/// stopped the start of the app and its notifications. This picks one the way
/// the app's own pages do: the user's next language, or else English.
Future<L10n> sCommSystemL10n() => lookupL10n(
  basicLocaleListResolution(
    WidgetsBinding.instance.platformDispatcher.locales,
    L10n.supportedLocales,
  ),
);
