// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/start_push_foreground_service.dart';
import 'package:flutter/widgets.dart';

/// Keeps s-comm running on Android while it handles a push in the
/// background.
///
/// Without it, Android may freeze the app moments after a push wakes it,
/// in the middle of fetching and decrypting the message. Its time limits
/// then run out while it is frozen, and the notification says only that
/// there is a new message. Upstream FluffyChat only does this for the first
/// push after a cold start, so the next pushes of a burst went unprotected.
///
/// A high-priority push lets an app in the background start this short
/// foreground service. Holds can overlap; the service stops with the last.
abstract class SCommPushAwake {
  static const _service = 'push_awake';
  static var _holds = 0;
  static var _started = false;

  /// Call [release] once for each hold, also when the work failed.
  static Future<void> hold() async {
    _holds++;
    if (_started || !PlatformInfos.isAndroid) return;
    // On screen, Android doesn't freeze it. A later hold starts the service
    // if the app has left the screen by then.
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      return;
    }
    _started = true;
    await ForegroundServices.startService(_service);
  }

  static Future<void> release() async {
    if (_holds == 0) return;
    _holds--;
    if (_holds > 0 || !_started) return;
    _started = false;
    await ForegroundServices.stopService(_service);
  }

  /// Holds while [work] runs.
  static Future<T> during<T>(Future<T> Function() work) async {
    await hold();
    try {
      return await work();
    } finally {
      await release();
    }
  }
}
