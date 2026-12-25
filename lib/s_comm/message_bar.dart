// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:material_ui/material_ui.dart';

/// Shows [text] at the bottom from outside of the pages, such as from a call.
///
/// Side by side, the columns have a [ScaffoldMessenger] of their own. The one
/// of the app has no page then, and what is given to it is never seen.
void sCommShowMessage(String text, {BuildContext? context}) {
  context ??= FluffyChatApp.router.routerDelegate.navigatorKey.currentContext;
  if (context == null || !context.mounted) return;
  var messenger = ScaffoldMessenger.maybeOf(context);
  void visit(Element element) {
    // The last one is that of the page on top.
    if (element case StatefulElement(
      state: final ScaffoldMessengerState state,
    )) {
      messenger = state;
    }
    element.visitChildElements(visit);
  }

  context.visitChildElements(visit);
  messenger?.showSnackBar(SnackBar(content: Text(text)));
}
