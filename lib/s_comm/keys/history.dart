// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/pages/chat_list/chat_list.dart';
import 'package:fluffychat/pages/chat_list/navigation_rail.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Back and forward through the pages and spaces visited, like a browser's
/// (Alt+Left / Alt+Right). The space is part of it because the router only
/// knows the page: picking a space in the rail doesn't change the address.
abstract class SCommHistory {
  static final visits = SCommVisits();

  static ChatListController? _list;

  static GoRouter get _router => FluffyChatApp.router;

  static ChatListController? get _mountedList =>
      _list?.mounted == true ? _list : null;

  /// Starts recording. Called by the keyboard layer around the app.
  static void start() {
    _router.routerDelegate.addListener(_onRoute);
    _onRoute();
  }

  static void stop() => _router.routerDelegate.removeListener(_onRoute);

  static void _onRoute() {
    final config = _router.routerDelegate.currentConfiguration;
    if (config.isEmpty) return;
    final last = config.last;
    final pushed = last is ImperativeRouteMatch;
    visits.onPage(pushed ? last.matches.uri : config.uri, pushed: pushed);
  }

  /// A room list was created. It starts in [space], whatever the last one
  /// showed.
  static void listOpened(ChatListController list, String? space) {
    _list = list;
    visits.onListOpened(space);
  }

  static void listClosed(ChatListController list) {
    if (identical(_list, list)) _list = null;
  }

  /// Goes [delta] visits back (negative) or forward. Rooms and spaces left
  /// since are skipped.
  static void go(BuildContext context, Client client, int delta) {
    bool joined(String id) {
      final membership = client.getRoomById(RoomId(id))?.membership;
      return membership != null && membership != Membership.leave;
    }

    final visit = visits.step(delta, joined);
    if (visit == null) return;
    // Don't add to the web browser's own history.
    Router.neglect(context, () => _show(visit));
  }

  /// Shows a space, or all chats, next to the open chat if there is room.
  static void openSpace(
    BuildContext context,
    String? space, {
    bool keepChat = true,
  }) {
    final page = visits.current?.page;
    final visit = SCommVisit(
      keepChat &&
              page != null &&
              _mountedList != null &&
              FluffyThemes.isColumnMode(context)
          ? page
          : '/rooms',
      space,
    );
    visits.add(visit);
    _show(visit);
  }

  /// Opens the space [delta] places further down the rail, where "all
  /// chats" comes first.
  static void switchSpaceBy(BuildContext context, Client client, int delta) {
    final spaces = SpacesNavigationRail.topLevelSpaces(client);
    if (spaces.isEmpty) return;
    final active = _mountedList?.wantedSpaceId;
    var index = 0;
    if (active != null) {
      index = 1 + spaces.indexWhere((s) => s.id == active);
      // A space inside another one isn't in the rail: go on from its parent.
      if (index == 0) {
        index =
            1 +
            spaces.indexWhere(
              (s) => s.spaceChildren.any((c) => c.roomId == active),
            );
      }
    }
    final next = (index + delta) % (spaces.length + 1);
    openSpace(context, next == 0 ? null : spaces[next - 1].id);
  }

  static void _show(SCommVisit visit) {
    final list = _mountedList;
    final space = visit.space;
    if (list == null) {
      // The list is created with the page, and takes the space from it.
      final uri = Uri.parse(visit.page);
      _router.go(
        space == null
            ? visit.page
            : uri
                  .replace(
                    queryParameters: {...uri.queryParameters, 'spaceId': space},
                  )
                  .toString(),
      );
      return;
    }
    if (list.wantedSpaceId != space) {
      space == null ? list.clearActiveSpace() : list.setActiveSpace(space);
    }
    final config = _router.routerDelegate.currentConfiguration;
    final last = config.last;
    final shown = last is ImperativeRouteMatch ? last.matches.uri : config.uri;
    if (SCommVisits.pageOf(shown) != visit.page) _router.go(visit.page);
  }
}

@immutable
class SCommVisit {
  final String page;
  final String? space;

  /// Opened on top of the page before it, which its back button returns to.
  final bool pushed;

  const SCommVisit(this.page, this.space, {this.pushed = false});

  bool isSame(SCommVisit? other) =>
      page == other?.page && space == other?.space;
}

/// The list of visits behind [SCommHistory].
class SCommVisits {
  static const _max = 100;

  final List<SCommVisit> _visits = [];
  int _index = -1;
  String? _space;

  SCommVisit? get current => _index == -1 ? null : _visits[_index];

  /// The address to come back to: without what only applies once (starting a
  /// call, text to share) and without the space, which is kept separately.
  static String pageOf(Uri uri) {
    final query = {
      for (final key in const ['event', 'space_id', 'q'])
        if (uri.queryParameters[key] != null) key: uri.queryParameters[key]!,
    };
    return Uri(
      path: uri.path,
      queryParameters: query.isEmpty ? null : query,
      fragment: uri.fragment.isEmpty ? null : uri.fragment,
    ).toString();
  }

  void onPage(Uri uri, {bool pushed = false}) {
    // Sign-in pages can't be opened again on their own.
    if (uri.pathSegments.firstOrNull != 'rooms' ||
        uri.pathSegments.contains('addaccount')) {
      return;
    }
    _space = uri.queryParameters['spaceId'] ?? _space;
    final visit = SCommVisit(pageOf(uri), _space, pushed: pushed);
    // Closing a page that was on top of another one is going back.
    if (!pushed &&
        current?.pushed == true &&
        _index > 0 &&
        visit.isSame(_visits[_index - 1])) {
      _index--;
      return;
    }
    add(visit);
  }

  void onSpace(String? space) {
    _space = space;
    final page = current?.page;
    if (page != null) add(SCommVisit(page, space, pushed: current!.pushed));
  }

  void onListOpened(String? space) {
    _space = space;
    final visit = current;
    if (visit == null) return;
    _visits[_index] = SCommVisit(visit.page, space, pushed: visit.pushed);
  }

  /// Adds a visit after the current one, and forgets those that followed.
  void add(SCommVisit visit) {
    _space = visit.space;
    if (visit.isSame(current)) return;
    _visits.removeRange(_index + 1, _visits.length);
    _visits.add(visit);
    if (_visits.length > _max) _visits.removeAt(0);
    _index = _visits.length - 1;
  }

  /// Moves [delta] visits, over those whose room or space isn't [joined].
  SCommVisit? step(int delta, bool Function(String id) joined) {
    for (var i = _index + delta; i >= 0 && i < _visits.length; i += delta) {
      final visit = _visits[i];
      final space = visit.space;
      final room = Uri.parse(visit.page).pathSegments.elementAtOrNull(1);
      if (visit.isSame(current)) continue;
      if (space != null && !joined(space)) continue;
      if (room != null && room.startsWith('!') && !joined(room)) continue;
      _index = i;
      _space = space;
      return visit;
    }
    return null;
  }
}
