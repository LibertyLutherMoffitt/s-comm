// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:fluffychat/utils/sign_in_flows/calc_redirect_url.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Offers to sign in to rhysfuller.com, for what needs it.
class SiteSignInPrompt extends StatefulWidget {
  /// What needs it, to start a sentence.
  final String what;

  /// Whether the site takes s-comm's sign-in, as [SiteSignInNeeded] says.
  final bool possible;
  final VoidCallback onSignedIn;

  const SiteSignInPrompt({
    super.key,
    required this.what,
    required this.possible,
    required this.onSignedIn,
  });

  @override
  State<SiteSignInPrompt> createState() => _SiteSignInPromptState();
}

class _SiteSignInPromptState extends State<SiteSignInPrompt> {
  bool _busy = false;
  String? _problem;

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    final (redirectUrl, urlScheme) = calcRedirectUrl();
    String? problem;
    try {
      await SiteAccount.signIn(
        redirectUrl: redirectUrl,
        openBrowser: (url, _) async => Uri.parse(
          await FlutterWebAuth2.authenticate(
            url: url.toString(),
            callbackUrlScheme: urlScheme,
            // Your own browser, where you may already be signed in.
            options: const FlutterWebAuth2Options(useWebview: false),
          ),
        ),
      );
      if (mounted) widget.onSignedIn();
    } on PlatformException catch (e) {
      if (e.code != 'CANCELED') problem = e.message ?? e.code;
    } on SiteSignInException catch (e) {
      problem = e.message;
    } catch (e, s) {
      Logs().w('s-comm: unable to sign in to the site', e, s);
      problem = "That didn't work. Please try again.";
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        Text(
          widget.possible
              ? '${widget.what} needs your rhysfuller.com account. You sign '
                    'in once, in your browser.'
              : "rhysfuller.com can't sign s-comm in for this yet. You can "
                    'use your browser instead.',
          textAlign: TextAlign.center,
        ),
        if (_problem case final problem?)
          Text(
            problem,
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.colorScheme.error),
          ),
        if (widget.possible)
          FilledButton(
            onPressed: _busy ? null : _signIn,
            child: Text(_busy ? 'Signing in…' : 'Sign in'),
          ),
      ],
    );
  }
}

class SiteAccountMenu extends StatelessWidget {
  final VoidCallback onSignOut;

  const SiteAccountMenu({super.key, required this.onSignOut});

  @override
  Widget build(BuildContext context) => PopupMenuButton<void>(
    itemBuilder: (context) => [
      PopupMenuItem(
        onTap: onSignOut,
        child: const Text('Sign out of rhysfuller.com'),
      ),
    ],
  );
}
