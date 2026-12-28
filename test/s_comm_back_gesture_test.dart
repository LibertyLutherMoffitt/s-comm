// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/page_route.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Like the app: a navigator for the chats inside the app's own one, and a
/// picture opened over everything as a dialog.
class _App extends StatefulWidget {
  final Page<void> Function(String name, Widget child) page;

  const _App(this.page);

  @override
  State<_App> createState() => _AppState();
}

class _AppState extends State<_App> {
  bool inChat = true;

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: ThemeData(platform: TargetPlatform.android),
    home: Navigator(
      pages: [
        widget.page('rooms', const Scaffold(body: Text('rooms'))),
        if (inChat)
          widget.page(
            'chat',
            Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const Text('picture'),
                  ),
                  child: const Text('chat'),
                ),
              ),
            ),
          ),
      ],
      onDidRemovePage: (page) {
        if (page.name == 'chat') setState(() => inChat = false);
      },
    ),
  );
}

Future<void> _backSwipe(WidgetTester tester) async {
  final messenger = tester.binding.defaultBinaryMessenger;
  Future<void> send(MethodCall call) => messenger.handlePlatformMessage(
    'flutter/backgesture',
    const StandardMethodCodec().encodeMethodCall(call),
    (_) {},
  );
  await send(
    const MethodCall('startBackGesture', {
      'touchOffset': [5.0, 300.0],
      'progress': 0.0,
      'swipeEdge': 0,
    }),
  );
  await tester.pump();
  await send(
    const MethodCall('updateBackGestureProgress', {
      'touchOffset': [200.0, 300.0],
      'progress': 0.6,
      'swipeEdge': 0,
    }),
  );
  await tester.pump();
  await send(const MethodCall('commitBackGesture'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a back swipe closes the picture, then leaves the chat', (
    tester,
  ) async {
    await tester.pumpWidget(
      _App(
        (name, child) =>
            SCommMaterialPage(key: ValueKey(name), name: name, child: child),
      ),
    );
    await tester.tap(find.text('chat'));
    await tester.pumpAndSettle();
    expect(find.text('picture'), findsOneWidget);

    await _backSwipe(tester);
    expect(find.text('picture'), findsNothing);
    expect(find.text('chat'), findsOneWidget);

    await _backSwipe(tester);
    expect(find.text('chat'), findsNothing);
    expect(find.text('rooms'), findsOneWidget);
  });

  testWidgets('with a plain MaterialPage the swipe left the chat instead', (
    tester,
  ) async {
    await tester.pumpWidget(
      _App(
        (name, child) =>
            MaterialPage(key: ValueKey(name), name: name, child: child),
      ),
    );
    await tester.tap(find.text('chat'));
    await tester.pumpAndSettle();

    await _backSwipe(tester);
    expect(find.text('rooms'), findsOneWidget);
  });
}
