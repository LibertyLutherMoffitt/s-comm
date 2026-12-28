// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/pages/chat/trust_user_key_dialog.dart';
import 'package:fluffychat/s_comm/feed_share/feed_article.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:fluffychat/s_comm/game_cards/site_sign_in.dart';
import 'package:fluffychat/s_comm/go_secure/chat_actions.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Picks an article from your rhysfuller.com feed to send.
class FeedShareSheet extends StatefulWidget {
  /// Sends the article. The sheet closes once it's done.
  final Future<void> Function(FeedArticle article) onSend;

  const FeedShareSheet({super.key, required this.onSend});

  static Future<void> open(
    BuildContext context,
    Room room, {
    EventId? threadRootEventId,
  }) async {
    if (!await showTrustUserInRoomDialog(context, room)) return;
    if (!context.mounted ||
        !await goSecureReady(context, room, thread: threadRootEventId)) {
      return;
    }
    if (!context.mounted) return;
    await showAdaptiveBottomSheet<void>(
      context: context,
      builder: (context) => FeedShareSheet(
        onSend: (article) =>
            article.send(room, threadRootEventId: threadRootEventId),
      ),
    );
  }

  @override
  State<FeedShareSheet> createState() => _FeedShareSheetState();
}

class _FeedShareSheetState extends State<FeedShareSheet> {
  final _search = TextEditingController();
  Timer? _typing;
  String _searched = '';

  List<FeedArticle> _articles = [];
  int _asked = 0;
  bool _more = false;

  /// The latest request; answers to older ones are ignored.
  Object? _loading;
  SiteSignInNeeded? _signIn;
  String? _problem;
  FeedArticle? _sending;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    super.dispose();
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

  Future<void> _load({bool more = false}) async {
    final request = Object();
    setState(() {
      _loading = request;
      _problem = null;
      if (!more) {
        _articles = [];
        _asked = 0;
        _more = false;
      }
    });
    try {
      final (found, hasMore) = await FeedArticle.load(
        search: _searched,
        offset: _asked,
      );
      if (!mounted || _loading != request) return;
      // The feed moves on between pages, so one can come twice.
      final known = {for (final article in _articles) article.id};
      setState(() {
        _loading = null;
        _signIn = null;
        _articles = [
          ..._articles,
          for (final article in found)
            if (known.add(article.id)) article,
        ];
        _asked += FeedArticle.pageSize;
        _more = hasMore;
      });
    } catch (e, s) {
      Logs().w('Unable to load the feed', e, s);
      if (!mounted || _loading != request) return;
      setState(() {
        _loading = null;
        _signIn = e is SiteSignInNeeded ? e : null;
        _problem = switch (e) {
          SiteSignInNeeded() => null,
          GameApiException(:final status, :final message) when status < 500 =>
            message,
          _ => "Couldn't load your Feed. Try again.",
        };
      });
    }
  }

  Future<void> _send(FeedArticle article) async {
    setState(() {
      _sending = article;
      _problem = null;
    });
    try {
      await widget.onSend(article);
      if (mounted) Navigator.of(context).pop();
    } catch (e, s) {
      Logs().w('Unable to send an article', e, s);
      if (!mounted) return;
      setState(() {
        _sending = null;
        _problem = e is GoSecureException
            ? describeGoSecureProblem(e)
            : "Couldn't send the article. Try again.";
      });
    }
  }

  Future<void> _signOut() async {
    await SiteAccount.signOut();
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final signIn = _signIn;
    return Scaffold(
      appBar: AppBar(
        leading: CloseButton(onPressed: () => Navigator.of(context).pop()),
        title: const Text('Share an article'),
        actions: [
          if (signIn == null)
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
        child: signIn != null
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: SiteSignInPrompt(
                    what: 'Your Feed',
                    possible: signIn.possible,
                    onSignedIn: _load,
                  ),
                ),
              )
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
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
                  if (_problem case final problem?)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        children: [
                          Text(
                            problem,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                          if (_articles.isEmpty)
                            TextButton(
                              onPressed: _load,
                              child: const Text('Try again'),
                            ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: _articles.length + 1,
                      itemBuilder: (context, i) => i < _articles.length
                          ? _ArticleTile(
                              article: _articles[i],
                              sending: _sending == _articles[i],
                              onSend: _sending == null
                                  ? () => _send(_articles[i])
                                  : null,
                            )
                          : _ListEnd(
                              loading: _loading != null,
                              onMore: _more ? () => _load(more: true) : null,
                              nothing: _articles.isEmpty && _problem == null
                                  ? _searched.isEmpty
                                        ? 'Your Feed is empty'
                                        : 'Nothing found'
                                  : null,
                            ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _ArticleTile extends StatelessWidget {
  final FeedArticle article;
  final bool sending;
  final VoidCallback? onSend;

  const _ArticleTile({
    required this.article,
    required this.sending,
    required this.onSend,
  });

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(article.title, maxLines: 3, overflow: TextOverflow.ellipsis),
    subtitle: Text(
      [
        article.source,
        ?article.published?.localizedTimeShort(context),
      ].join(' · '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    // Reading comes first; sending has its own button.
    onTap: () => UrlLauncher(context, '${article.link}').launchUrl(),
    trailing: sending
        ? const Padding(
            padding: EdgeInsets.all(12),
            child: SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        : IconButton(
            tooltip: 'Send',
            icon: const Icon(Icons.send_outlined),
            onPressed: onSend,
          ),
  );
}

class _ListEnd extends StatelessWidget {
  final bool loading;
  final VoidCallback? onMore;
  final String? nothing;

  const _ListEnd({
    required this.loading,
    required this.onMore,
    required this.nothing,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Center(
      child: loading
          ? const CircularProgressIndicator()
          : onMore != null
          ? TextButton(onPressed: onMore, child: const Text('Show more'))
          : Text(nothing ?? ''),
    ),
  );
}
