// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/s_comm/feed/feed_actions.dart';
import 'package:fluffychat/s_comm/feed/feed_article_page.dart';
import 'package:fluffychat/s_comm/feed_share/feed_article.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:fluffychat/s_comm/game_cards/site_sign_in.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Browses your rhysfuller.com feed.
class FeedPage extends StatefulWidget {
  const FeedPage({super.key});

  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _typing;
  String _searched = '';

  FeedView _view = FeedView.forYou;
  String? _category;
  bool _unreadOnly = false;

  /// The categories seen so far, by key.
  final Map<String, String> _categories = {};

  List<FeedArticle> _articles = [];

  /// Where the next page starts, as the site counts.
  int _next = 0;
  bool _more = false;

  /// The latest request; answers to older ones are ignored.
  Object? _loading;
  Object? _problem;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_scrolled);
    _load();
  }

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrolled() {
    if (_more &&
        _loading == null &&
        _problem == null &&
        _scroll.position.extentAfter < 600) {
      _load(more: true);
    }
  }

  void _typed(String _) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 500), _find);
  }

  void _find() {
    _typing?.cancel();
    final search = _search.text.trim();
    if (search == _searched) return;
    _searched = search;
    _load();
  }

  void _show(VoidCallback change) {
    change();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    final request = Object();
    setState(() {
      _loading = request;
      _problem = null;
      if (!more) {
        _articles = [];
        _next = 0;
        _more = false;
      }
    });
    try {
      final (found, hasMore) = await FeedArticle.load(
        search: _searched,
        offset: _next,
        view: _view,
        category: _category,
        unreadOnly: _unreadOnly,
      );
      if (!mounted || _loading != request) return;
      // The feed moves on between pages, so one can come twice.
      final known = {for (final article in _articles) article.id};
      setState(() {
        _loading = null;
        _articles = [
          ..._articles,
          for (final article in found)
            if (known.add(article.id)) article,
        ];
        for (final article in found) {
          if (article.category case (:final key, :final name)) {
            _categories[key] = name;
          }
        }
        _next += FeedArticle.pageSize;
        _more = hasMore;
      });
      // A tall window may not be full yet.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scrolled();
      });
    } catch (e, s) {
      Logs().w('Unable to load the feed', e, s);
      if (!mounted || _loading != request) return;
      setState(() {
        _loading = null;
        _problem = e;
      });
    }
  }

  void _changed(FeedArticle article) {
    if (!mounted) return;
    setState(() {
      _articles = [
        for (final old in _articles) old.id == article.id ? article : old,
      ];
    });
  }

  /// Like [_changed], for a star or Read later. What leaves the Read later
  /// list on the site moves its next page up.
  void _toggled(FeedArticle article) {
    if (_searched.isEmpty && _view == FeedView.readLater) {
      final old = _articles.where((a) => a.id == article.id).firstOrNull;
      if (old != null && old.isSaved != article.isSaved) {
        _next += article.isSaved ? 1 : -1;
      }
    }
    _changed(article);
  }

  Future<void> _open(FeedArticle article) async {
    final read = article.copyWith(isRead: true);
    _changed(read);
    // On phones on top of everything, like the dialog to pick a chat, so
    // that Android's back swipe closes the one on top (SCommMaterialPage).
    unawaited(
      Navigator.of(
        context,
        rootNavigator: !FluffyThemes.isColumnMode(context),
      ).push(
        MaterialPageRoute<void>(
          builder: (_) => FeedArticlePage(article: read, onChanged: _toggled),
        ),
      ),
    );
    if (article.isRead) return;
    final request = _loading;
    final filtered =
        _unreadOnly && _searched.isEmpty && _view == FeedView.forYou;
    final marked = await article.markRead();
    // It left the unread list on the site, so the next page moves up.
    if (marked && filtered && mounted && _loading == request && _next > 0) {
      _next--;
    }
  }

  Future<void> _signOut() async {
    await SiteAccount.signOut();
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    return Scaffold(
      appBar: AppBar(
        leading: Center(
          child: FluffyThemes.isColumnMode(context)
              ? CloseButton(onPressed: () => context.go('/rooms'))
              : BackButton(onPressed: () => context.go('/rooms')),
        ),
        title: const Text('Feed'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_outlined),
            onPressed: _load,
          ),
          if (problem is! SiteSignInNeeded)
            PopupMenuButton<void>(
              itemBuilder: (context) => [
                PopupMenuItem(
                  onTap: _signOut,
                  child: const Text('Sign out of rhysfuller.com'),
                ),
              ],
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: FluffyThemes.maxTimelineWidth,
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: TextField(
                    controller: _search,
                    onChanged: _typed,
                    onSubmitted: (_) => _find(),
                    textInputAction: TextInputAction.search,
                    decoration: const InputDecoration(
                      hintText: 'Search articles',
                      prefixIcon: Icon(Icons.search_outlined),
                    ),
                  ),
                ),
                // A search goes through all articles, whatever is picked.
                if (_searched.isEmpty) ...[
                  _Chips([
                    for (final view in FeedView.values)
                      ChoiceChip(
                        label: Text(view.label),
                        selected: _view == view,
                        onSelected: (_) => _show(() => _view = view),
                      ),
                  ]),
                  if (_view == FeedView.forYou)
                    _Chips([
                      FilterChip(
                        label: const Text('Unread'),
                        selected: _unreadOnly,
                        onSelected: (on) => _show(() => _unreadOnly = on),
                      ),
                      if (_categories.length > 1)
                        for (final MapEntry(:key, value: name)
                            in _categories.entries)
                          FilterChip(
                            label: Text(name),
                            selected: _category == key,
                            onSelected: (on) =>
                                _show(() => _category = on ? key : null),
                          ),
                    ]),
                ],
                Expanded(
                  child: problem is SiteSignInNeeded
                      ? Padding(
                          padding: const EdgeInsets.all(16),
                          child: Center(
                            child: problem.possible
                                ? SiteSignInPrompt(
                                    what: 'Your Feed',
                                    possible: true,
                                    onSignedIn: _load,
                                  )
                                : Text(
                                    feedProblem(problem),
                                    textAlign: TextAlign.center,
                                  ),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.builder(
                            controller: _scroll,
                            physics: const AlwaysScrollableScrollPhysics(),
                            itemCount: _articles.length + 1,
                            itemBuilder: (context, i) => i < _articles.length
                                ? _ArticleTile(
                                    article: _articles[i],
                                    onOpen: () => _open(_articles[i]),
                                    onChanged: _toggled,
                                  )
                                : _end(),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _end() {
    final problem = _problem;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: _loading != null
            ? const CircularProgressIndicator()
            : problem != null
            ? Column(
                children: [
                  Text(
                    feedProblem(problem),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  TextButton(
                    onPressed: () => _load(more: _articles.isNotEmpty),
                    child: const Text('Try again'),
                  ),
                ],
              )
            : Text(
                _articles.isNotEmpty
                    ? ''
                    : _searched.isNotEmpty
                    ? 'Nothing found'
                    : switch (_view) {
                        FeedView.forYou when _unreadOnly || _category != null =>
                          'Nothing here',
                        FeedView.forYou =>
                          'Your Feed is empty. Pick what goes in it at '
                              'rhysfuller.com/feed/algorithm.',
                        FeedView.trending => 'Nothing is trending',
                        FeedView.readLater => 'Nothing saved to read later',
                      },
                textAlign: TextAlign.center,
              ),
      ),
    );
  }
}

/// Chips in one row, which scrolls when they don't fit.
class _Chips extends StatelessWidget {
  final List<Widget> chips;

  const _Chips(this.chips);

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      itemCount: chips.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (_, i) => Center(child: chips[i]),
    ),
  );
}

class _ArticleTile extends StatelessWidget {
  final FeedArticle article;
  final VoidCallback onOpen;
  final ValueChanged<FeedArticle> onChanged;

  const _ArticleTile({
    required this.article,
    required this.onOpen,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final faint = theme.colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    article.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: article.isRead ? faint : null,
                      fontWeight: article.isRead
                          ? FontWeight.normal
                          : FontWeight.bold,
                    ),
                  ),
                  if (article.summary.isNotEmpty)
                    Text(
                      article.summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: faint),
                    ),
                  Row(
                    spacing: 4,
                    children: [
                      if (article.isStarred)
                        Icon(
                          Icons.star,
                          size: 14,
                          color: theme.colorScheme.primary,
                          semanticLabel: 'Starred',
                        ),
                      if (article.isSaved)
                        Icon(
                          Icons.bookmark,
                          size: 14,
                          color: theme.colorScheme.primary,
                          semanticLabel: 'In Read later',
                        ),
                      Flexible(
                        child: Text(
                          [
                            feedDetails(context, article),
                            if (article.starredBy.isNotEmpty)
                              'Starred by ${article.starredBy.join(', ')}',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: faint,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (FeedPicture.shows(article))
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: FeedPicture(article: article, width: 80, height: 80),
              ),
            PopupMenuButton<FeedAction>(
              tooltip: 'More',
              onSelected: (action) => action.run(context, article, onChanged),
              itemBuilder: (context) => [
                for (final action in FeedAction.values)
                  PopupMenuItem(
                    value: action,
                    child: Row(
                      spacing: 12,
                      children: [
                        Icon(action.icon(article)),
                        Flexible(child: Text(action.label(article))),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
