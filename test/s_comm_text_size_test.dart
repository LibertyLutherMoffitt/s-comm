// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/text_size.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('text inside a text is as large as the text around it', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Center(
            child: Column(
              children: [
                const Text('word', key: Key('alone')),
                Text.rich(
                  TextSpan(
                    children: [
                      SCommWidgetSpan(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              SCommWidgetSpan(
                                child: const Text('word', key: Key('nested')),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    double width(String key) => tester.getRect(find.byKey(Key(key))).width;
    expect(width('nested'), moreOrLessEquals(width('alone'), epsilon: 1));
  });
}
