// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/own_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/fake_matrix_api.dart';

import 'utils/test_client.dart';

void main() {
  test('a rename shows before its member event has synced', () async {
    final client = await prepareTestClient(loggedIn: true);
    addTearDown(() => client.dispose(closeDatabase: true));
    var name = 'Alice Tester';
    FakeMatrixApi
            .currentApi!
            .api['GET']!['/client/v3/profile/%40test%3AfakeServer.notExisting'] =
        (_) => {'displayname': name};
    expect((await client.refetchOwnProfile()).displayName, 'Alice Tester');

    // The server has the new name, but no sync has told the client yet.
    name = 'alice';
    expect((await client.refetchOwnProfile()).displayName, 'alice');
  });
}
