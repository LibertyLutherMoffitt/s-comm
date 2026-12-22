// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:matrix/matrix.dart';

extension OwnProfileExtension on Client {
  /// Our own profile from the server, for right after changing it. The SDK's
  /// cached copy stays valid until a sync brings our new member event, so
  /// asking for the profile before that returns the old name or avatar.
  Future<Profile> refetchOwnProfile() async {
    final userId = userID!;
    await database.markUserProfileAsOutdated(UserId(userId));
    return getProfileFromUserId(userId);
  }
}
