// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:ui' as ui;

import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:pasteboard/pasteboard.dart';

/// Whether [event] is a picture that "Copy image" can put on the clipboard.
bool sCommCanCopyImage(Event event) =>
    !event.redacted &&
    {MessageTypes.Image, MessageTypes.Sticker}.contains(event.messageType) &&
    (kIsWeb ||
        PlatformInfos.isLinux ||
        PlatformInfos.isWindows ||
        PlatformInfos.isAndroid);

/// Linux has its own channel: the pasteboard plugin only reads pictures
/// there. See linux/my_application.cc.
const _linuxClipboard = MethodChannel('top.ws42.scomm/clipboard');

/// Puts the picture of [event] on the clipboard as a PNG, the one picture
/// format every app and browser can paste, and says so.
Future<void> sCommCopyImage(BuildContext context, Event event) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final result = await showFutureLoadingDialog(
    context: context,
    future: () async {
      final file = await event.downloadAndDecryptAttachment();
      await sCommWriteImageToClipboard(await sCommToPng(file.bytes));
    },
  );
  if (result.error == null) {
    messenger?.showSnackBar(const SnackBar(content: Text('Image copied')));
  }
}

/// [bytes] (any picture Flutter can show) as a PNG of its first frame.
Future<Uint8List> sCommToPng(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final frame = await codec.getNextFrame();
    final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    if (png == null) throw Exception('Unable to read the picture');
    return png.buffer.asUint8List();
  } finally {
    codec.dispose();
  }
}

Future<void> sCommWriteImageToClipboard(Uint8List png) async {
  if (!kIsWeb && PlatformInfos.isLinux) {
    await _linuxClipboard.invokeMethod<void>('writeImage', png);
  } else {
    await Pasteboard.writeImage(png);
  }
}
