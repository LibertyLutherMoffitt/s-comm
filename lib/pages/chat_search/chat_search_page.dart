// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_search/chat_search_view.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/search/search_field.dart';
import 'package:fluffychat/s_comm/search/search_filter.dart';
import 'package:fluffychat/s_comm/search/search_query.dart';
import 'package:fluffychat/s_comm/search/search_session.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

// s-comm: searches with filters, in more than one room, through
// lib/s_comm/search/. The query is in the router's state, so going back to the
// results works. It isn't in the address: a web browser would keep what was
// searched for in encrypted chats in its history.
class ChatSearchPage extends StatefulWidget {
  /// `null` to search all rooms.
  final String? roomId;
  final String query;

  /// Whether to start with the pictures and videos.
  final bool gallery;
  const ChatSearchPage({
    required this.roomId,
    this.query = '',
    this.gallery = false,
    super.key,
  });

  /// The address of this page.
  static String location({String? roomId}) =>
      Uri(pathSegments: ['', 'rooms', ?roomId, 'search']).toString();

  static void go(BuildContext context, {String? roomId, String query = ''}) =>
      context.go(location(roomId: roomId), extra: query.isEmpty ? null : query);

  /// The query that [go] passed on.
  static String queryOf(Object? extra) => extra is String ? extra : '';

  /// The address of the chat that [uri] shows, without a search of it or
  /// something to do there once, such as joining the call.
  static Uri chatUri(Uri uri) {
    if (uri.pathSegments.length == 3 && uri.pathSegments.last == 'search') {
      return Uri(
        path: uri.path.substring(0, uri.path.length - '/search'.length),
      );
    }
    if (!uri.queryParameters.containsKey('action')) return uri;
    final query = {...uri.queryParameters}..remove('action');
    return Uri(path: uri.path, queryParameters: query.isEmpty ? null : query);
  }

  static ChatSearchController? _open;

  /// Goes to the search field if the search of [roomId] is open.
  static bool focusOpen(String? roomId) {
    final open = _open;
    if (open == null || open.widget.roomId != roomId) return false;
    open.searchFocusNode.requestFocus();
    return true;
  }

  @override
  ChatSearchController createState() => ChatSearchController();
}

class ChatSearchController extends State<ChatSearchPage>
    with SingleTickerProviderStateMixin {
  Client get client => Matrix.of(context).client;

  Room? get room {
    final roomId = widget.roomId;
    return roomId == null ? null : client.getRoomById(RoomId(roomId));
  }

  late final searchController = SearchTextController(text: widget.query);
  final searchFocusNode = FocusNode();
  late final TabController tabController;

  /// The search of each tab, once it was opened.
  final List<SearchSession?> _sessions = [null, null, null];

  /// What was searched for last.
  SearchQuery query = SearchQuery.parse('');
  SearchScope _scope = const SearchScope([]);
  String? _problem;

  SearchSession? session(int tab) => _sessions[tab];

  /// Whether results can be from other rooms than the one this is opened from.
  bool get showsRooms => _scope.rooms.any((r) => r != room);

  String nameOf(Room room) =>
      room.sCommDisplayname(MatrixLocals(L10n.of(context)));

  /// The rooms that the search, as typed so far, is about.
  List<Room> typedRooms() => SearchScope.of(
    client,
    SearchQuery.parse(searchController.text),
    room,
    nameOf,
  ).rooms;

  /// What to tell the user under the search field.
  String? get problem {
    if (_problem != null) return _problem;
    final session = _sessions[tabController.index];
    final error = session?.error;
    if (error != null) {
      return error.toLocalizedString(context);
    }
    return switch (session?.failedRooms ?? 0) {
      0 => null,
      1 => 'One room could not be searched.',
      final count => '$count rooms could not be searched.',
    };
  }

  static const _tabs = <bool Function(Event event)>[
    _isAnything,
    _isInGallery,
    _isFile,
  ];

  static bool _isAnything(Event event) => true;

  static bool _isInGallery(Event event) => const {
    MessageTypes.Image,
    MessageTypes.Video,
  }.contains(event.messageType);

  static bool _isFile(Event event) =>
      event.messageType == MessageTypes.File ||
      (event.messageType == MessageTypes.Audio &&
          !event.content.containsKey('org.matrix.msc3245.voice'));

  /// Searches for what's in the search field.
  void submit() {
    final text = searchController.text.trim();
    if (text == widget.query) {
      _restart();
      return;
    }
    // Comes back through didUpdateWidget.
    ChatSearchPage.go(context, roomId: widget.roomId, query: text);
  }

  void _restart() {
    final parsed = SearchQuery.parse(widget.query);
    final scope = SearchScope.of(client, parsed, room, nameOf);
    setState(() {
      _closeSessions();
      query = parsed;
      _scope = scope;
      _problem = parsed.problem(DateTime.now()) ?? scope.problem;
    });
    _startTab();
  }

  void _closeSessions() {
    for (final (tab, session) in _sessions.indexed) {
      session?.dispose();
      _sessions[tab] = null;
    }
  }

  void _startTab() {
    final tab = tabController.index;
    if (_problem != null || _sessions[tab] != null) return;
    // All messages without a filter are the chat itself.
    if (tab == 0 && query.isEmpty) return;
    final session = SearchSession(
      rooms: _scope.rooms,
      filter: MessageFilter(
        query: query,
        client: client,
        rooms: _scope.rooms,
        now: DateTime.now(),
        tab: _tabs[tab],
      ),
    )..addListener(_onProgress);
    _sessions[tab] = session;
    unawaited(session.more());
  }

  void _onProgress() => setState(() {});

  void startFilter(SearchKey key) =>
      SearchField.startFilter(searchController, searchFocusNode, key);

  void _onTabChanged() {
    // TabController notifies during and after the animation.
    if (tabController.indexIsChanging) return;
    setState(() {});
    _startTab();
  }

  final Set<String> _loadedMembers = {};

  /// Loads the members of the rooms that are searched once someone's name is
  /// needed: at first only those who wrote lately are known.
  Future<void> _loadMembers() async {
    if (!SearchQuery.parse(
      searchController.text,
    ).tokens.any((t) => t.key?.isPerson ?? false)) {
      return;
    }
    for (final room in typedRooms()) {
      if (room.participantListComplete || !_loadedMembers.add(room.id)) {
        continue;
      }
      try {
        await room.requestParticipants(
          const [Membership.join, Membership.invite, Membership.knock],
          true,
          // Otherwise only encrypted rooms remember them.
          true,
        );
      } catch (e, s) {
        Logs().d('Unable to load the members of ${room.id}', e, s);
      }
      if (!mounted) return;
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    ChatSearchPage._open = this;
    tabController = TabController(
      initialIndex: widget.gallery ? 1 : 0,
      length: 3,
      vsync: this,
    );
    tabController.addListener(_onTabChanged);
    searchController.addListener(_loadMembers);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_loadMembers());
      _restart();
    });
  }

  @override
  void didUpdateWidget(ChatSearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.gallery && !oldWidget.gallery) tabController.animateTo(1);
    if (oldWidget.query == widget.query) return;
    if (searchController.text.trim() != widget.query) {
      searchController.text = widget.query;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _restart();
    });
  }

  @override
  void dispose() {
    if (identical(ChatSearchPage._open, this)) ChatSearchPage._open = null;
    _closeSessions();
    tabController.removeListener(_onTabChanged);
    searchController.dispose();
    searchFocusNode.dispose();
    tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ChatSearchView(this);
}
