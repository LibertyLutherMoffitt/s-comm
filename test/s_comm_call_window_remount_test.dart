// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/call_window.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

int created = 0, disposed = 0;

class Probe extends StatefulWidget {
  const Probe({super.key});
  @override
  State<Probe> createState() => _P();
}

class _P extends State<Probe> {
  @override
  void initState() {
    super.initState();
    created++;
  }

  @override
  void dispose() {
    disposed++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

Widget app(bool mini) => MaterialApp(
  home: Stack(
    children: [
      SCommCallPositioned(
        mini: mini,
        duration: const Duration(milliseconds: 10),
        curve: Curves.linear,
        top: mini ? 86 : 0,
        left: mini ? null : 0,
        right: mini ? 8 : 0,
        bottom: mini ? null : 0,
        width: mini ? 256 : null,
        height: mini ? 256 : null,
        child: const Probe(),
      ),
    ],
  ),
);

void main() {
  testWidgets(
    'the call stays when switching between full screen and the small window',
    (tester) async {
      await tester.pumpWidget(app(false));
      await tester.pumpAndSettle();
      await tester.pumpWidget(app(true));
      await tester.pumpAndSettle();
      printOnFailure('after minimise: created=$created disposed=$disposed');
      await tester.pumpWidget(app(false));
      await tester.pumpAndSettle();
      printOnFailure('after restore: created=$created disposed=$disposed');
      expect(created, 1);
      expect(disposed, 0);
    },
  );
}
