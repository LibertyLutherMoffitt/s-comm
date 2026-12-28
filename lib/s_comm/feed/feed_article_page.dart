// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/s_comm/feed/feed_actions.dart';
import 'package:fluffychat/s_comm/feed_share/feed_article.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:fluffychat/s_comm/game_cards/site_sign_in.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Reads one article of the Feed.
class FeedArticlePage extends StatefulWidget {
  final FeedArticle article;

  /// Called when you star or save it.
  final ValueChanged<FeedArticle> onChanged;

  const FeedArticlePage({
    super.key,
    required this.article,
    required this.onChanged,
  });

  @override
  State<FeedArticlePage> createState() => _FeedArticlePageState();
}

class _FeedArticlePageState extends State<FeedArticlePage> {
  late FeedArticle _article = widget.article;
  String? _text;
  Object? _problem;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _problem = null;
    });
    String? text;
    Object? problem;
    try {
      text = await _article.read();
    } catch (e, s) {
      Logs().w('Unable to load an article', e, s);
      problem = e;
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _text = text;
      _problem = problem;
    });
  }

  void _changed(FeedArticle article) {
    widget.onChanged(article);
    if (mounted) setState(() => _article = article);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = _text;
    final problem = _problem;
    return Scaffold(
      appBar: AppBar(
        leading: const Center(child: BackButton()),
        actions: [
          for (final action in FeedAction.values)
            IconButton(
              tooltip: action.label(_article),
              icon: Icon(action.icon(_article)),
              onPressed: () => action.run(context, _article, _changed),
            ),
        ],
      ),
      body: SelectionArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            for (final part in [
              Text(_article.title, style: theme.textTheme.headlineSmall),
              Text(
                feedDetails(context, _article),
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
              if (FeedPicture.shows(_article))
                FeedPicture(article: _article, height: 240),
              if (_loading)
                const Center(child: CircularProgressIndicator())
              else if (text != null)
                for (final paragraph in text.split('\n'))
                  if (paragraph.trim().isNotEmpty)
                    Text(
                      paragraph.trim(),
                      style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
                    )
                  else
                    const SizedBox.shrink()
              else ...[
                if (_article.summary.isNotEmpty)
                  Text(
                    _article.summary,
                    style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
                  ),
                if (problem is SiteSignInNeeded && problem.possible)
                  SiteSignInPrompt(
                    what: 'Your Feed',
                    possible: true,
                    onSignedIn: _load,
                  )
                else
                  _NoText(
                    problem: problem == null
                        ? "The full text isn't available here."
                        : feedProblem(problem),
                    onRetry: problem == null || problem is SiteSignInNeeded
                        ? null
                        : _load,
                    onOpen: () =>
                        FeedAction.browser.run(context, _article, _changed),
                  ),
              ],
            ])
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: FluffyThemes.maxTimelineWidth,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: SizedBox(width: double.infinity, child: part),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Where an article is from, when, and how long it takes to read.
String feedDetails(BuildContext context, FeedArticle article) => [
  if (article.source.isNotEmpty) article.source,
  ?article.published?.localizedTimeShort(context),
  if (article.readingMinutes case final minutes?) '$minutes min',
].join(' · ');

class _NoText extends StatelessWidget {
  final String problem;
  final VoidCallback? onRetry;
  final VoidCallback onOpen;

  const _NoText({
    required this.problem,
    required this.onRetry,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) => Column(
    spacing: 12,
    children: [
      Text(
        problem,
        textAlign: TextAlign.center,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      FilledButton.icon(
        onPressed: onOpen,
        icon: const Icon(Icons.open_in_new_outlined),
        label: const Text('Read in your browser'),
      ),
      if (onRetry != null)
        TextButton(onPressed: onRetry, child: const Text('Try again')),
    ],
  );
}
