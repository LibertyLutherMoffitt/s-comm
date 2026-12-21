// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:ui';

abstract class AppConfig {
  static const Color primaryColor = Color(0xFF261386);

  static const Color chatColor = primaryColor;
  static const double messageFontSize = 16.0;
  static const bool allowOtherHomeservers = true;
  static const bool enableRegistration = true;
  static const bool hideTypingUsernames = false;

  static const String inviteLinkPrefix = 'https://matrix.to/#/';
  static const String deepLinkPrefix = 's-comm://chat/';
  static const String schemePrefix = 'matrix:';
  static const String pushNotificationsChannelId = 'fluffychat_push';
  // Pushers register as `<this>.<device ID>`; our Sygnal serves
  // `top.ws42.scomm.*`. Must match the Firebase Android app's package name.
  static const String pushNotificationsAppId = 'top.ws42.scomm';
  static const double borderRadius = 18.0;
  static const double spaceBorderRadius = 11.0;
  static const double columnWidth = 360.0;

  static const String enablePushTutorial =
      'https://ko-fi.com/post/How-can-I-get-Push-Notifications-without-Google-N7Q825URG6?fromEditor=true';
  static const String encryptionTutorial =
      'https://ko-fi.com/post/How-to-use-end-to-end-encryption-in-FluffyChat-A5O725WDR5';
  static const String howDoIGetStickersTutorial =
      'https://ko-fi.com/post/How-to-add-a-sticker-pack-to-FluffyChat-N4N01OXATI';
  // Windows AppUserModelID for notifications. Must differ from FluffyChat's
  // `im.fluffychat.app` so both can be installed side by side.
  static const String appId = 'top.ws42.scomm';
  static const String appOpenUrlScheme = 's-comm';
  // Name that secure-storage keys were created with before the rebrand. Keep
  // it, or existing installs lose their session backup.
  static const String legacyStorageName = 'FluffyChat';
  // Login redirect (SSO) on Android, iOS and macOS. Must differ from
  // FluffyChat's `im.fluffychat.auth`, or the phone may finish the login in
  // the wrong app. Keep in step with the CallbackActivity in
  // android/app/src/main/AndroidManifest.xml.
  static const String appSsoUrlScheme = 's-comm';
  // Identifies the notification activation callback on Windows. Never change
  // it again! s-comm uses its own, so it doesn't clash with FluffyChat's.
  static const String windowsNotificationGuid =
      'b6f1e8c2-5a3d-4f7e-9c21-3d8a4e6b0f52';

  static const String sourceCodeUrl =
      'https://github.com/LibertyLutherMoffitt/s-comm';
  static const String supportUrl =
      'https://github.com/LibertyLutherMoffitt/s-comm/issues';
  static const String changelogUrl =
      'https://github.com/LibertyLutherMoffitt/s-comm/releases';
  // `/latest` skips drafts and pre-releases.
  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/LibertyLutherMoffitt/s-comm/releases/latest';
  static const String helpUrl =
      'https://ko-fi.com/post/How-can-I-support-FluffyChat-J2G325WE6I';

  static const Set<String> defaultReactions = {'👍', '❤️', '😂', '😮', '😢'};

  static final Uri newIssueUrl = Uri(
    scheme: 'https',
    host: 'github.com',
    path: '/LibertyLutherMoffitt/s-comm/issues/new',
  );

  static final Uri homeserverList = Uri(
    scheme: 'https',
    host: 'raw.githubusercontent.com',
    path: 'krille-chan/fluffychat/refs/heads/main/recommended_homeservers.json',
  );

  static final Uri crashReportEndpoint = Uri(
    scheme: 'https',
    host: 'crash.fluffy.chat',
  );

  static const String mainIsolatePortName = 'main_isolate';
  static const String pushIsolatePortName = 'push_isolate';
  static const String pushHelperCrashReportKey = 'push_helper_crash_report';

  static const String vodozemacVersion = '0.10.0';
}
