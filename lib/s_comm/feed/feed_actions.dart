// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/feed_share/feed_article.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/utils/show_scaffold_dialog.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:fluffychat/widgets/share_scaffold_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// An article on its way to a chat, sent like from the composer's + menu.
class FeedShareItem extends ShareItem {
  final FeedArticle article;

  FeedShareItem(this.article);
}

/// What you can do with an article, in the list and while reading it.
enum FeedAction {
  send,
  star,
  save,
  browser;

  String label(FeedArticle article) => switch (this) {
    send => 'Send to a chat',
    // The site shows it to the others.
    star => article.isStarred ? 'Remove star' : 'Star (others see it)',
    save => article.isSaved ? 'Remove from Read later' : 'Read later',
    browser => 'Open in browser',
  };

  IconData icon(FeedArticle article) => switch (this) {
    send => Icons.send_outlined,
    star => article.isStarred ? Icons.star : Icons.star_outline,
    save => article.isSaved ? Icons.bookmark : Icons.bookmark_outline,
    browser => Icons.open_in_new_outlined,
  };

  /// Does it, and calls [onChanged] if that changed the article.
  Future<void> run(
    BuildContext context,
    FeedArticle article,
    ValueChanged<FeedArticle> onChanged,
  ) async {
    switch (this) {
      case send:
        await showScaffoldDialog<void>(
          context: context,
          builder: (context) =>
              ShareScaffoldDialog(items: [FeedShareItem(article)]),
        );
      case browser:
        await UrlLauncher(context, '${article.link}').launchUrl();
      case star || save:
        final messenger = ScaffoldMessenger.of(context);
        try {
          onChanged(
            await (this == star ? article.toggleStar() : article.toggleSaved()),
          );
        } catch (e, s) {
          Logs().w('Unable to change an article', e, s);
          messenger.showSnackBar(SnackBar(content: Text(feedProblem(e))));
        }
    }
  }
}

/// [error] from the site in words.
String feedProblem(Object error) => switch (error) {
  SiteSignInNeeded(possible: true) => 'Sign in to rhysfuller.com again.',
  SiteSignInNeeded() => "rhysfuller.com doesn't let s-comm do this yet.",
  GameApiException(:final status, :final message) when status < 500 => message,
  _ => "Couldn't reach your Feed. Try again.",
};

/// An article's picture, if those are on and it loads.
class FeedPicture extends StatelessWidget {
  final FeedArticle article;
  final double? width;
  final double height;

  const FeedPicture({
    super.key,
    required this.article,
    this.width,
    required this.height,
  });

  static bool shows(FeedArticle article) =>
      SCommSettings.feedPictures.value && article.picture != null;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(8),
    child: Image.network(
      '${article.picture}',
      width: width ?? double.infinity,
      height: height,
      fit: BoxFit.cover,
      // Enough for either use, without keeping huge pictures in memory.
      cacheHeight: (height * MediaQuery.devicePixelRatioOf(context)).round(),
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    ),
  );
}
