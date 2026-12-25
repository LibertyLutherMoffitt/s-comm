// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/refresh_lock_io.dart'
    if (dart.library.js_interop) 'package:fluffychat/s_comm/refresh_lock_web.dart';
import 'package:matrix/matrix.dart';

/// Refreshes the login of [client], one browser tab at a time.
///
/// Tabs share one login, so it expires in all of them at once. If two refreshed
/// it together, the server would cancel the first new login when it gives out
/// the second, and the app would sign itself out. In turn, each starts from
/// what the one before it stored.
Future<void> sCommRefreshLogin(Client client) => oneTabAtATime(
  's-comm refresh ${client.clientName}',
  client.refreshAccessToken,
);
