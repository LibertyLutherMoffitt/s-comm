// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:material_ui/material_ui.dart';

/// A [MaterialPage] whose back swipe leaves alone what's on top of it.
///
/// The chat is a page in a navigator inside another one, while a picture
/// or a dialog opens in the outer one. Android's predictive back swipe asks
/// every page that is the top one in its own navigator whether it takes the
/// swipe, so the chat said yes under an open picture and the swipe left the
/// chat. This page only takes a swipe while nothing covers the navigator
/// it's in; otherwise the swipe is an ordinary back, like the back button,
/// which closes the picture first.
class SCommMaterialPage<T> extends MaterialPage<T> {
  const SCommMaterialPage({
    required super.child,
    super.maintainState,
    super.fullscreenDialog,
    super.allowSnapshotting,
    super.key,
    super.canPop,
    super.onPopInvoked,
    super.name,
    super.arguments,
    super.restorationId,
  });

  @override
  Route<T> createRoute(BuildContext context) =>
      _SCommPageRoute<T>(page: this, allowSnapshotting: allowSnapshotting);
}

/// Flutter's `_PageBasedMaterialPageRoute`, but for [popGestureEnabled].
class _SCommPageRoute<T> extends PageRoute<T>
    with MaterialRouteTransitionMixin<T> {
  _SCommPageRoute({required MaterialPage<T> page, super.allowSnapshotting})
    : super(settings: page);

  MaterialPage<T> get _page => settings as MaterialPage<T>;

  @override
  Widget buildContent(BuildContext context) => _page.child;

  @override
  bool get maintainState => _page.maintainState;

  @override
  bool get fullscreenDialog => _page.fullscreenDialog;

  @override
  String get debugLabel => '${super.debugLabel}(${_page.name})';

  @override
  bool get popGestureEnabled =>
      super.popGestureEnabled && sCommNothingCovers(navigator);
}

/// Whether [navigator] and the navigators around it are each showing the
/// route that holds the next one in, with nothing (a dialog, a picture, a
/// sheet) on top.
@visibleForTesting
bool sCommNothingCovers(NavigatorState? navigator) {
  while (navigator != null && navigator.mounted) {
    final context = navigator.context;
    // The route of the outer navigator that this navigator is in.
    if (ModalRoute.isCurrentOf(context) == false) return false;
    navigator = context.findAncestorStateOfType<NavigatorState>();
  }
  return true;
}
