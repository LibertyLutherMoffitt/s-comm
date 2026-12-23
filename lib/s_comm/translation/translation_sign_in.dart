// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/translation/translation_server_account.dart';
import 'package:fluffychat/s_comm/translation/translators.dart';
import 'package:fluffychat/utils/sign_in_flows/calc_redirect_url.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:material_ui/material_ui.dart';

/// Asks the user to sign in to [server] in the browser. Returns whether they
/// did; when it fails, says why.
Future<bool> showTranslationSignIn(
  BuildContext context,
  Uri server,
  TranslationSignInInfo info,
) async {
  final l10n = L10n.of(context);
  final ok = await showOkCancelAlertDialog(
    context: context,
    title: l10n.translationSignInTo(server.host),
    message: l10n.translationSignInOnce,
    okLabel: l10n.signIn,
    cancelLabel: l10n.cancel,
  );
  if (ok != OkCancelResult.ok) return false;

  final (redirectUrl, urlScheme) = calcRedirectUrl(withAuthHtmlPath: true);
  String reason;
  try {
    await Translators.account.signIn(
      server,
      info,
      redirectUrl: redirectUrl,
      openBrowser: (url, _) async => Uri.parse(
        await FlutterWebAuth2.authenticate(
          url: url.toString(),
          callbackUrlScheme: urlScheme,
          // The user's own browser, where they may already be signed in.
          options: const FlutterWebAuth2Options(useWebview: false),
        ),
      ),
    );
    return true;
  } on PlatformException catch (e) {
    if (e.code == 'CANCELED') return false;
    reason = e.message ?? e.code;
  } on TranslationSignInException catch (e) {
    reason = e.message;
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.translationSignInFailed(reason))),
    );
  }
  return false;
}
