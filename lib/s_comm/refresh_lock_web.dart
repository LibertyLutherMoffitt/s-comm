// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:js_interop';

@JS('navigator.locks')
external _LockManager? get _locks;

extension type _LockManager(JSObject _) {
  external JSPromise<JSAny?> request(String name, JSFunction callback);
}

/// Runs [action] once no other tab is running one with the same [name].
Future<void> oneTabAtATime(String name, Future<void> Function() action) async {
  // Browsers have no locks on pages without HTTPS, except on localhost.
  final locks = _locks;
  if (locks == null) return action();
  final result = Completer<void>();
  Future<JSAny?> run() async {
    try {
      await action();
      result.complete();
    } catch (e, s) {
      // Not through the browser, which would turn it into its own error.
      result.completeError(e, s);
    }
    return null;
  }

  unawaited(
    locks
        .request(name, ((JSAny? _) => run().toJS).toJS)
        .toDart
        .then<void>(
          (_) {},
          // The browser refused the lock itself.
          onError: (Object _) => result.isCompleted ? null : run(),
        ),
  );
  return result.future;
}
