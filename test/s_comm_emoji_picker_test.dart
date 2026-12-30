// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/s_comm/custom_emoji.dart';
import 'package:fluffychat/s_comm/quick_reactions.dart';
import 'package:fluffychat/s_comm/s_comm_emoji_picker.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter_localizations/flutter_localizations.dart' as legacy;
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
          localizationsDelegates: const [
            // ignore: deprecated_member_use
            legacy.GlobalMaterialLocalizations.delegate,
            legacy.GlobalWidgetsLocalizations.delegate,
          ],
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

  // Picked in the tests before.
  setUp(() => SCommSettings.recentEmojis.setItem([]));

  Future<void> showPicker(
    WidgetTester tester, {
    Room? room,
    List<String>? picked,
  }) async {
    await tester.pumpWidget(
      Provider<MatrixState>.value(
        value: _Matrix(client),
        child: MaterialApp(
          // As the app has them: the picker's package wants Flutter's own.
          localizationsDelegates: const [
            // ignore: deprecated_member_use
            legacy.GlobalMaterialLocalizations.delegate,
            legacy.GlobalWidgetsLocalizations.delegate,
          ],
          home: Scaffold(
            body: SCommEmojiPicker(
              room: room,
              config: const Config(checkPlatformCompatibility: false),
              onEmojiSelected: (_, emoji) => picked?.add(emoji.emoji),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  group('Quick reactions', () {
    const key = SCommQuickReactions.accountDataKey;
    tearDown(() => client.accountData.remove(key));

    testWidgets('are at most five', (tester) async {
      expect(client.quickReactions, hasLength(SCommQuickReactions.max));
      await showPicker(tester);
      await tester.enterText(find.byType(TextField).first, 'fire');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      await tester.longPress(find.text('🔥'));
      await tester.pump();
      expect(find.textContaining('You have 5 quick reactions'), findsOneWidget);
      expect(client.quickReactions, isNot(contains('🔥')));
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('are sorted by dragging them', (tester) async {
      await showPicker(tester);
      final row = find.byType(ReorderableListView);
      List<String> shown() => [
        for (final text in tester.widgetList<Text>(
          find.descendant(of: row, matching: find.byType(Text)),
        ))
          text.data!,
      ];
      expect(shown(), AppConfig.defaultReactions.toList());
      final first = tester.getCenter(
        find.descendant(of: row, matching: find.text('👍')),
      );
      final gesture = await tester.startGesture(first);
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(10, 0));
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(shown().indexOf('👍'), greaterThan(0));
      expect(shown(), hasLength(5));
    });
  });

  group('Custom emojis', () {
    late Room room;

    setUpAll(() {
      room = Room(id: RoomId('!custom:b'), client: client);
      for (final (pack, images) in [
        (
          'frogs',
          {
            'pepe': {'url': 'mxc://b/pepe'},
            'frog_wave': {'url': 'mxc://b/wave'},
          },
        ),
        (
          'more',
          {
            'pepe': {'url': 'mxc://b/other_pepe'},
          },
        ),
      ]) {
        // ignore: invalid_use_of_internal_member
        room.setState(
          StrippedStateEvent(
            type: 'im.ponies.room_emotes',
            stateKey: pack,
            senderId: UserId('@ann:b'),
            content: {'images': images},
          ),
        );
      }
    });

    test('are the packs of the room, each once', () {
      expect(
        [for (final e in SCommCustomEmoji.of(room)) e.mxc],
        unorderedEquals(['mxc://b/pepe', 'mxc://b/wave', 'mxc://b/other_pepe']),
      );
      expect(SCommCustomEmoji.of(null), isEmpty);
    });

    test('are found by their names', () {
      expect(SCommCustomEmoji.search(room, 'wave').map((e) => e.emoji), [
        'mxc://b/wave',
      ]);
      expect(SCommCustomEmoji.search(room, 'frog wave'), hasLength(1));
      expect(SCommCustomEmoji.search(room, 'nothing'), isEmpty);
    });

    test('are typed as their shortcode', () {
      String? typed(String emoji) =>
          SCommCustomEmoji.forMessage(Emoji(emoji, ''), room)?.emoji;
      expect(typed('mxc://b/wave'), ':frog_wave: ');
      // Two packs have a pepe.
      expect(typed('mxc://b/pepe'), ':frogs~pepe: ');
      expect(typed('mxc://b/other_pepe'), ':more~pepe: ');
      expect(typed('🔥'), '🔥');
      expect(typed('mxc://b/not_here'), isNull);
    });

    testWidgets('are in the picker and its search', (tester) async {
      final picked = <String>[];
      await showPicker(tester, room: room, picked: picked);
      expect(find.byIcon(Icons.emoji_emotions_outlined), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'wave');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      await tester.tap(find.byTooltip(RegExp(':frog_wave:')).first);
      await tester.pump();
      expect(picked.first, 'mxc://b/wave');
      // The test has no pictures, which the picker tries to load again.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30));
    });
  });
}
