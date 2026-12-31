// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:matrix/matrix.dart';
import 'package:mime/mime.dart';
import 'package:native_imaging/native_imaging.dart' as native;

/// Saves what the picture editor made. FluffyChat always makes a PNG, which
/// for a photo is several times as big as the JPEG it was.
abstract class SCommEditedPicture {
  static const _quality = 92;

  /// Formats without loss, or with few colours, where a JPEG would blur the
  /// edges of text: screenshots are PNGs.
  static const _keepsPng = {'image/png', 'image/gif', 'image/bmp'};

  /// [image] as a JPEG if [original] was a photo, and otherwise as a PNG.
  static Future<Uint8List?> encode(ui.Image image, Uint8List original) async {
    final type = lookupMimeType('', headerBytes: original);
    if (!_keepsPng.contains(type)) {
      final data = await image.toByteData();
      final rgba = data?.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      if (rgba != null && await compute(_isOpaque, rgba)) {
        return _jpeg(rgba, image.width, image.height);
      }
    }
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  static Future<Uint8List> _jpeg(Uint8List rgba, int width, int height) async {
    try {
      await native.init();
      final picture = native.Image.fromRGBA(width, height, rgba);
      try {
        return await picture.toJpeg(_quality);
      } finally {
        picture.free();
      }
    } catch (e) {
      Logs().d('No native JPEG encoder here', e);
      return compute(_encodeInDart, (rgba, width, height));
    }
  }

  static bool _isOpaque(Uint8List rgba) {
    for (var i = 3; i < rgba.length; i += 4) {
      if (rgba[i] != 255) return false;
    }
    return true;
  }

  static Uint8List _encodeInDart((Uint8List, int, int) picture) {
    final (rgba, width, height) = picture;
    return img.encodeJpg(
      img.Image.fromBytes(
        width: width,
        height: height,
        bytes: rgba.buffer,
        bytesOffset: rgba.offsetInBytes,
        numChannels: 4,
      ),
      quality: _quality,
    );
  }

  /// The type and file extension of what [encode] made.
  static ({String mimeType, String extension}) typeOf(Uint8List bytes) =>
      lookupMimeType('', headerBytes: bytes) == 'image/jpeg'
      ? (mimeType: 'image/jpeg', extension: 'jpg')
      : (mimeType: 'image/png', extension: 'png');
}
