// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/s_comm/keys/chat_target.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Makes the browser's Back button close an open dialog, menu, picture or page
/// without an address of its own (such as the notification hook editor), as
/// Android's does, instead of changing the page underneath it. The same goes
/// for selected messages, the emoji picker and an open thread.
class SCommBrowserBack with WidgetsBindingObserver {
  SCommBrowserBack._();

  /// Must run before the router starts listening, as the first observer that
  /// handles an address change keeps it from the others.
  static void install() {
    if (kIsWeb) WidgetsBinding.instance.addObserver(SCommBrowserBack._());
  }

  /// What is open on top of the page the address is for, the newest last.
  static final List<Route<Object?>> _popups = [];

  /// An observer for one navigator. Each navigator needs its own.
  static NavigatorObserver observer() => _PopupObserver();

  /// The dialog or menu that is open on top of everything else.
  static PopupRoute<Object?>? get openPopup {
    final newest = _popups.lastOrNull;
    return newest is PopupRoute<Object?> ? newest : null;
  }

  /// Closes the newest of them, if there is one.
  static bool closePopup() {
    final navigator = _popups.lastOrNull?.navigator;
    if (navigator == null) return false;
    unawaited(navigator.maybePop());
    return true;
  }

  /// Leaves whatever the chat page's own back handling (its PopScope) would.
  static bool _stepBackInChat() {
    final chat = SCommChat.active;
    if (chat == null) return false;
    if (chat.selectedEvents.isNotEmpty) {
      chat.clearSelectedEvents();
    } else if (chat.showEmojiPicker) {
      chat.emojiPickerAction();
    } else if (chat.activeThreadId != null) {
      chat.closeThread();
    } else {
      return false;
    }
    return true;
  }

  @override
  Future<bool> didPushRouteInformation(
    RouteInformation routeInformation,
  ) async {
    // Pages visited before come with the state the router saved for them. An
    // address without one was typed or is a bookmark: go there.
    if (routeInformation.state == null) return false;
    if (!closePopup() && !_stepBackInChat()) return false;
    // The browser has already gone back, so put our page's address back.
    final shown = FluffyChatApp.router.routeInformationProvider.value;
    await SystemNavigator.routeInformationUpdated(
      uri: shown.uri,
      state: shown.state,
    );
    return true;
  }
}

class _PopupObserver extends NavigatorObserver {
  void _add(Route<Object?>? route) {
    // The router's own routes come from a [Page]. The first is what an app
    // without a router starts with.
    if (route == null || route.settings is Page || route.isFirst) return;
    SCommBrowserBack._popups.add(route);
  }

  @override
  void didPush(Route<Object?> route, Route<Object?>? previousRoute) =>
      _add(route);

  @override
  void didPop(Route<Object?> route, Route<Object?>? previousRoute) =>
      SCommBrowserBack._popups.remove(route);

  @override
  void didRemove(Route<Object?> route, Route<Object?>? previousRoute) =>
      SCommBrowserBack._popups.remove(route);

  @override
  void didReplace({Route<Object?>? newRoute, Route<Object?>? oldRoute}) {
    SCommBrowserBack._popups.remove(oldRoute);
    _add(newRoute);
  }
}
