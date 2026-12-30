// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

@JS('ClipboardItem')
extension type _ClipboardItem._(JSObject _) implements JSObject {
  external factory _ClipboardItem(JSObject items);
}

@JS('Blob')
extension type _Blob._(JSObject _) implements JSObject {
  external factory _Blob(JSArray<JSAny> parts, JSObject options);
}

@JS('navigator.clipboard.write')
external JSPromise<JSAny?> _write(JSArray<_ClipboardItem> items);

/// Puts the PNG that [png] gives on the clipboard. Browsers only allow it
/// during the click that asked for it, so the write starts at once with the
/// picture still loading (a ClipboardItem can wait for it), and its result
/// is awaited, so that a refusal isn't reported as copied.
Future<void> sCommCopyPngOnWeb(Future<Uint8List> png) {
  final blob = png.then<JSAny?>((bytes) {
    final options = JSObject()..['type'] = 'image/png'.toJS;
    return _Blob(<JSAny>[bytes.toJS].toJS, options);
  }).toJS;
  final items = JSObject()..['image/png'] = blob;
  return _write(<_ClipboardItem>[_ClipboardItem(items)].toJS).toDart;
}
