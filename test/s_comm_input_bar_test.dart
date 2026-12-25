// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/chat/input_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

void main() {
  late Client client;

  setUpAll(() async => client = await prepareTestClient());

  /// Takes [suggestion] with the cursor where the | is in [text].
  String take(String text, Map<String, String?> suggestion) {
    final controller = TextEditingController.fromValue(
      TextEditingValue(
        text: text.replaceFirst('|', ''),
        selection: TextSelection.collapsed(offset: text.indexOf('|')),
      ),
    );
    addTearDown(controller.dispose);
    return InputBar(
      room: Room(id: RoomId('!r:b'), client: client),
      controller: controller,
      decoration: const InputDecoration(),
      suggestionEmojis: const [],
    ).insertSuggestion(suggestion);
  }

  const alice = {'type': 'user', 'mxid': '@alice:b', 'mention': '@alice:b'};
  const cat = {'type': 'emoji', 'emoji': '🐱', 'current_word': ':3'};

  test('a suggestion keeps what follows the cursor', () {
    expect(take('hi @ali|', alice), 'hi @alice:b ');
    expect(take('hi @ali| there', alice), 'hi @alice:b there');
    expect(take('hi @ali|\nsecond line', alice), 'hi @alice:b \nsecond line');
    expect(take('hi @ali|, hello', alice), 'hi @alice:b , hello');
  });

  test('an emoji replaces only the word at the cursor', () {
    expect(take('at 1:30 :3|', cat), 'at 1:30 🐱 ');
  });

  test('emotes are found by letters other than a to z', () {
    const emote = {'type': 'emote', 'name': 'blåbær', 'pack': 'room'};
    expect(take('mmm :blå|', emote), 'mmm :blåbær: ');
  });
}
