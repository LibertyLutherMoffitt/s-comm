// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// ignore_for_file: invalid_use_of_internal_member

import 'dart:async';

import 'package:async/async.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/wait_for_keys.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' hide Result;

class _Database extends Fake implements DatabaseApi {}

class _Client extends Client {
  _Client() : super('test', database: _Database());

  @override
  UserId? get userID => const UserId('@me:example.org');

  final Map<String, DeviceKeysList> keys = {};

  @override
  Map<String, DeviceKeysList> get userDeviceKeys => keys;
}

void main() {
  testWidgets('a loading dialog only closes itself', (tester) async {
    late BuildContext page;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        home: Builder(
          builder: (context) {
            page = context;
            return const Scaffold();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final server = Completer<String>();
    Result<String>? result;
    unawaited(
      showFutureLoadingDialog(
        context: page,
        future: () => server.future,
      ).then((r) => result = r),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(LoadingDialog<String>), findsOneWidget);
    // A long press that began before the dialog was there.
    unawaited(
      showMenu<void>(
        context: page,
        position: RelativeRect.fill,
        items: const [PopupMenuItem(child: Text('Mark as read'))],
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    server.complete('done');
    await tester.pumpAndSettle();
    expect(find.byType(LoadingDialog<String>), findsNothing);
    expect(find.text('Mark as read'), findsOneWidget);
    expect(result?.asValue?.value, 'done');
  });

  testWidgets('the message field comes once the keys are known', (
    tester,
  ) async {
    final client = _Client();
    final room = Room(id: const RoomId('!a:example.org'), client: client);
    void state(String type, Map<String, Object?> content, [String key = '']) =>
        room.setState(
          StrippedStateEvent(
            type: type,
            content: content,
            senderId: const UserId('@me:example.org'),
            stateKey: key,
          ),
        );
    state(EventTypes.Encryption, {'algorithm': 'm.megolm.v1.aes-sha2'});
    state(EventTypes.RoomMember, {'membership': 'invite'}, '@bob:example.org');
    var known = 0;
    await tester.pumpWidget(
      WaitForKeys(room: room, onKnown: () => known++, child: const SizedBox()),
    );
    final finished = SyncStatusUpdate(SyncStatus.finished);
    client.onSyncStatus.add(finished);
    await tester.pump();
    expect(known, 0);

    client.keys['@bob:example.org'] =
        DeviceKeysList(const UserId('@bob:example.org'), client)
          ..deviceKeys['A'] = DeviceKeys.fromJson({
            'user_id': '@bob:example.org',
            'device_id': 'A',
            'algorithms': <String>[],
            'keys': <String, String>{},
            'signatures': <String, Object?>{},
          }, client);
    client.onSyncStatus.add(finished);
    await tester.pump();
    expect(known, 1);

    await tester.pumpWidget(const SizedBox());
    client.onSyncStatus.add(finished);
    await tester.pump();
    expect(known, 1);
  });
}
