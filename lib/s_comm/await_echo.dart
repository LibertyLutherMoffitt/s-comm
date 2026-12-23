// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:matrix/matrix.dart';

/// s-comm: FluffyChat shows some changes right after it sends them, before
/// the server's echo arrives in a sync, so a screen could keep the old
/// value (your display name in Settings, a member's power level).
extension SCommAwaitEcho on Client {
  /// Waits until [done] holds, looking again after each sync, for at most
  /// [timeout]. After that the screen shows whatever it has.
  Future<void> sCommWaitFor(
    bool Function() done, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (done()) return;
    try {
      await onSync.stream.firstWhere((_) => done()).timeout(timeout);
    } on TimeoutException {
      Logs().d('s-comm: no echo within $timeout');
    }
  }

  /// Your own profile, asked of the server: the cached one only changes
  /// when your member event comes back in a sync.
  Future<Profile> sCommFreshOwnProfile() async {
    await database.markUserProfileAsOutdated(userID!);
    return getProfileFromUserId(userID!);
  }
}

extension SCommSetPowerAndWait on User {
  /// [setPower], then waits until the room's state has the new level, so
  /// the member's menu shows it when opened again.
  Future<void> sCommSetPower(int power) async {
    await setPower(power);
    await room.client.sCommWaitFor(
      () => room.getPowerLevelByUserId(id).level == power,
    );
  }
}
