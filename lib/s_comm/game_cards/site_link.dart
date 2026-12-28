// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Offers to link your Matrix ID to your rhysfuller.com account, so friends
/// can pick you from a chat and see it's you. Shows nothing when you aren't
/// signed in or have linked one.
class SiteLinkPrompt extends StatefulWidget {
  final Client client;

  const SiteLinkPrompt({super.key, required this.client});

  @override
  State<SiteLinkPrompt> createState() => _SiteLinkPromptState();
}

class _SiteLinkPromptState extends State<SiteLinkPrompt> {
  static const _declined = 'top.ws42.scomm.games.link_declined';

  /// Your name on the site, once it's known that nothing is linked to it.
  String? _account;
  bool _busy = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _look();
  }

  Future<void> _look() async {
    if (AppSettings.store.getBool(_declined) == true) return;
    if (!await SiteAccount.isSignedIn()) return;
    try {
      final me = await SiteAccount.get(GameLink.me);
      if (!mounted || me['matrix_username'] != null) return;
      setState(() => _account = me['username'] as String);
    } catch (e, s) {
      // It's only an offer.
      Logs().w('Unable to see which Matrix name is linked', e, s);
    }
  }

  Future<void> _link() async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    String? problem;
    try {
      await SiteAccount.post(GameLink.me, {
        'matrix_username': '${widget.client.userID}',
      });
    } catch (e, s) {
      Logs().w('Unable to link the Matrix name', e, s);
      problem = e is GameApiException && e.status < 500
          ? e.message
          : "That didn't work. Please try again.";
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
      if (problem == null) _account = null;
    });
  }

  void _decline() {
    AppSettings.store.setBool(_declined, true);
    setState(() => _account = null);
  }

  @override
  Widget build(BuildContext context) {
    final account = _account;
    if (account == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Link ${widget.client.userID} to $account on rhysfuller.com? '
              'Then friends can pick you for a game, and see that it’s you.',
            ),
            if (_problem case final problem?)
              Text(problem, style: TextStyle(color: theme.colorScheme.error)),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _busy ? null : _decline,
                  child: const Text('No thanks'),
                ),
                TextButton(
                  onPressed: _busy ? null : _link,
                  child: const Text('Link'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
