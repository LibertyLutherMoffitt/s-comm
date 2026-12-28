// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/s_comm/quick_reactions.dart';
import 'package:fluffychat/s_comm/s_comm_emoji_picker.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';

import 'utils/test_client.dart';

class _Matrix extends Fake implements MatrixState {
  @override
  final Client client;

  _Matrix(this.client);

  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) => 'm';
}

void main() {
  late Client client;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    client = await prepareTestClient();
  });

  testWidgets('Enter takes the match for what was typed last', (tester) async {
    final picked = <String>[];
    await tester.pumpWidget(
      Provider<MatrixState>.value(
        value: _Matrix(client),
        child: MaterialApp(
          home: Scaffold(
            body: SCommEmojiPicker(
              config: const Config(checkPlatformCompatibility: false),
              onEmojiSelected: (_, emoji) => picked.add(emoji.emoji),
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'cat');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(picked, isEmpty);

    await tester.enterText(find.byType(TextField).first, 'fire');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump();
    expect(picked, ['🔥']);
    await tester.pump(const Duration(seconds: 1));
  });

  test('removing the last quick reaction does not bring back the first', () {
    const key = SCommQuickReactions.accountDataKey;
    addTearDown(() => client.accountData.remove(key));
    expect(client.quickReactions, AppConfig.defaultReactions.toList());
    client.accountData[key] = BasicEvent(
      type: key,
      content: {'reactions': <String>[]},
    );
    expect(client.quickReactions, isEmpty);
  });
}
