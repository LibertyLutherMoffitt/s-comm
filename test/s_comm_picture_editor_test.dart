// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cross_file/cross_file.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/send_file_dialog.dart';
import 'package:fluffychat/s_comm/picture_editor/edited_picture.dart';
import 'package:fluffychat/s_comm/picture_editor/editor_tools.dart';
import 'package:fluffychat/s_comm/picture_editor/marks.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'utils/test_client.dart';

/// White, with thin black lines, which hiding has to make unreadable.
img.Image _picture({bool transparent = false}) {
  final picture = img.Image(width: 400, height: 300, numChannels: 4);
  for (final pixel in picture) {
    final dark = pixel.x % 4 == 0;
    pixel.setRgba(
      dark ? 0 : 255,
      dark ? 0 : 255,
      dark ? 0 : 255,
      transparent && pixel.x < 10 ? 0 : 255,
    );
  }
  return picture;
}

void main() {
  test('hiding leaves few enough pixels', () {
    expect(SCommShape.cellsFor(const Size(100, 100)), (4, 4));
    // A line of text.
    expect(SCommShape.cellsFor(const Size(600, 30)), (12, 1));
    expect(SCommShape.cellsFor(const Size(1, 1)), (4, 4));
  });

  testWidgets('a photo stays a JPEG, and others are PNGs', (tester) async {
    await tester.runAsync(() async {
      Future<String> saved(Uint8List original) async {
        final codec = await ui.instantiateImageCodec(original);
        final image = (await codec.getNextFrame()).image;
        final bytes = await SCommEditedPicture.encode(image, original);
        final result = img.decodeImage(bytes!)!;
        expect((result.width, result.height), (400, 300));
        return SCommEditedPicture.typeOf(bytes).extension;
      }

      expect(await saved(img.encodeJpg(_picture())), 'jpg');
      expect(await saved(img.encodePng(_picture())), 'png');
      expect(await saved(img.encodeGif(_picture(transparent: true))), 'png');
    });
  });

  testWidgets('arrows, boxes, hiding and text end up in the picture', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
    late final Client client;
    late final SharedPreferences store;
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      await AppSettings.init(loadWebConfigFile: false);
      store = await SharedPreferences.getInstance();
      client = await prepareTestClient(loggedIn: true);
    });

    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    final original = img.encodePng(_picture());
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        builder: (_, child) =>
            Matrix(clients: [client], store: store, child: child),
        home: Builder(
          builder: (context) => SendFileDialog(
            room: client.rooms.first,
            files: [
              XFile.fromData(original, mimeType: 'image/png', name: 'a.png'),
            ],
            outerContext: context,
            threadLastEventId: null,
            threadRootEventId: null,
          ),
        ),
      ),
    );
    await settle();
    await tester.tap(find.byTooltip('Edit image'));
    await settle();
    await tester.tap(find.text('Draw'));
    await settle();

    final surface = find.byWidgetPredicate(
      (w) => w is AspectRatio && (w.aspectRatio - 4 / 3).abs() < 0.01,
    );
    final area = tester.getRect(surface);
    // From the picture's pixels.
    Offset at(double x, double y) =>
        area.topLeft + Offset(x, y) * (area.width / 400);
    Future<void> draw(String tool, Offset from, Offset to) async {
      await tester.tap(find.byTooltip(tool));
      await tester.pump();
      await tester.dragFrom(from, to - from);
      await tester.pump();
    }

    await draw('Hide with coarse pixels', at(20, 20), at(120, 120));
    await draw('Filled box', at(150, 20), at(200, 70));
    await draw('Arrow', at(220, 30), at(320, 30));
    // Only a tap: nothing to undo.
    await tester.tapAt(at(300, 250));
    await tester.pump();

    await tester.tap(find.byTooltip('Text'));
    await tester.pump();
    await tester.tapAt(at(200, 200));
    await settle();
    await tester.enterText(find.byType(TextField).last, 'Hello');
    await tester.tap(find.text('Ok'));
    await settle();
    SCommTextMark text() =>
        tester.widget<SCommTextLayer>(find.byType(SCommTextLayer)).texts.single;
    expect(text().text, 'Hello');
    expect((text().position - const Offset(200, 200)).distance, lessThan(2));

    // It can be moved, but keeps its size, and is changed with a tap.
    final size = text().bounds.size;
    final one = await tester.startGesture(at(190, 200), pointer: 7);
    final two = await tester.startGesture(at(210, 200), pointer: 8);
    for (var i = 0; i < 10; i++) {
      await one.moveBy(const Offset(-5, 0));
      await two.moveBy(const Offset(5, 0));
    }
    await one.up();
    await two.up();
    await tester.pump(const Duration(milliseconds: 500));
    expect(text().bounds.width, greaterThan(size.width * 1.5));
    expect((text().position - const Offset(200, 200)).distance, lessThan(4));
    text().zoom = 1;
    await tester.pump();
    await tester.timedDragFrom(
      at(200, 200),
      const Offset(0, 40),
      const Duration(milliseconds: 300),
    );
    await tester.pump();
    expect(text().position.dy, closeTo(200 + 40 * 400 / area.width, 2));
    expect(text().bounds.size, size);
    await tester.tapAt(at(text().position.dx, text().position.dy));
    await settle();
    await tester.enterText(find.byType(TextField).last, 'Hi');
    await tester.tap(find.text('Ok'));
    await settle();
    expect(text().text, 'Hi');
    expect(text().bounds.width, lessThan(size.width));

    await tester.tap(find.byTooltip('Save'));
    await settle();
    final shown = tester
        .widgetList<Image>(find.byType(Image))
        .map((i) => i.image)
        .whereType<MemoryImage>()
        .single;
    final result = img.decodeImage(shown.bytes)!;
    expect((result.width, result.height), (400, 300));
    // The lines are gone where they're hidden: next to each other, the same.
    for (var x = 30; x < 38; x++) {
      expect(result.getPixel(x, 50).r, inInclusiveRange(150, 230));
    }
    // Red, in the box and on the arrow's line.
    for (final (x, y) in [(175, 45), (270, 30)]) {
      final pixel = result.getPixel(x, y);
      expect(pixel.r - pixel.g, greaterThan(100), reason: '$x, $y');
    }
    // The lines are still there elsewhere (cropping smooths them a bit).
    expect(result.getPixel(4 * 85, 250).r, lessThan(60));
    expect(result.getPixel(4 * 85 + 2, 250).r, greaterThan(200));

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(client.dispose);
    await tester.pump(const Duration(minutes: 1));
  });

  test('text is upright as the editor turns the picture', () {
    SCommTextMark mark(int turns) => SCommTextMark(
      text: 'A long line',
      color: Colors.red,
      position: const Offset(50, 50),
      brush: 4,
      unit: 1,
      maxWidth: 300,
      quarterTurns: turns,
      mirror: false,
      style: const TextStyle(),
    );
    expect(mark(0).bounds.width, greaterThan(mark(0).bounds.height));
    expect(mark(1).bounds.size, mark(0).bounds.size.flipped);
  });
}
