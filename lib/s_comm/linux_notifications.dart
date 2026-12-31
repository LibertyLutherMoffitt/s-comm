// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:matrix/matrix.dart';

/// [text] for the body of a notification. Most Linux desktops read that as
/// HTML, so a typed `<b>` would be bold there and "a < b" could end early.
Future<String> sCommNotificationBody(String text) async {
  if (!PlatformInfos.isLinux || !text.contains(RegExp('[&<>]'))) return text;
  try {
    final capabilities = await FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<
          LinuxFlutterLocalNotificationsPlugin
        >()
        ?.getCapabilities();
    if (capabilities?.bodyMarkup != true) return text;
  } catch (e, s) {
    Logs().w("Unable to ask what the desktop's notifications can do", e, s);
    return text;
  }
  return const HtmlEscape(HtmlEscapeMode.element).convert(text);
}
