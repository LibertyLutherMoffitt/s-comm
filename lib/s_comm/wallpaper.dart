// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:async/async.dart' show StreamGroup;
import 'package:fluffychat/utils/client_download_content_extension.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/encryption/ssss.dart';
import 'package:matrix/matrix.dart';

/// A wallpaper for one chat, over the one for all of them. Only you see it.
///
/// It's in the room's account data, so it follows the account. The picture is
/// uploaded encrypted. Its key can't be in there as it is, as the homeserver
/// could read it, so it is encrypted with the key of the chat backup, which
/// each verified device has and the homeserver doesn't.
class SCommWallpaper {
  static const accountDataKey = 'top.ws42.scomm.wallpaper';
  static const defaultOpacity = 0.5;

  /// The bigger side of the picture.
  static const _maxDimension = 1920;

  final Uri url;
  final double opacity;
  final double blur;
  final Map<String, Object?> _key;

  const SCommWallpaper._(this.url, this.opacity, this.blur, this._key);

  static SCommWallpaper? of(Room room) {
    final content = room.roomAccountData[accountDataKey]?.content;
    final url = Uri.tryParse(content?.tryGet<String>('url') ?? '');
    final key = content?.tryGetMap<String, Object?>('key');
    if (content == null || url == null || !url.isScheme('mxc') || key == null) {
      return null;
    }
    double number(String name, double fallback, double max) {
      final value = content.tryGet<num>(name)?.toDouble() ?? fallback;
      return value.isFinite ? value.clamp(0, max) : fallback;
    }

    return SCommWallpaper._(
      url,
      number('opacity', defaultOpacity, 1),
      number('blur', 0, 10),
      key,
    );
  }

  static final _changed = StreamController<Room>.broadcast();

  /// The key of the chat backup, or null if this device doesn't have it.
  static Future<Uint8List?> _backupKey(Client client) async {
    final key = await client.encryption?.ssss.getCached(
      EventTypes.MegolmBackup,
    );
    return key == null ? null : base64.decode(base64.normalize(key));
  }

  /// Whether this device can set and read wallpapers.
  static Future<bool> isAvailable(Client client) async =>
      await _backupKey(client) != null;

  /// The pictures that were shown last, by address.
  static final _pictures = <Uri, Uint8List>{};

  static void _remember(Uri url, Uint8List picture) {
    _pictures
      ..remove(url)
      ..[url] = picture;
    if (_pictures.length > 4) _pictures.remove(_pictures.keys.first);
  }

  @visibleForTesting
  static void forget() => _pictures.clear();

  /// The picture if it's at hand, to show it at once.
  Uint8List? get cached => _pictures[url];

  Future<Uint8List> load(Client client) async {
    final cached = this.cached;
    if (cached != null) return cached;
    final backupKey = await _backupKey(client);
    if (backupKey == null) throw Exception('No chat backup on this device');
    final key = jsonDecode(
      await SSSS.decryptAes(
        EncryptedContent(
          iv: _key.tryGet<String>('iv') ?? '',
          ciphertext: _key.tryGet<String>('ciphertext') ?? '',
          mac: _key.tryGet<String>('mac') ?? '',
        ),
        backupKey,
        accountDataKey,
      ),
    );
    if (key case {
      'k': final String k,
      'iv': final String iv,
      'sha256': final String sha256,
    }) {
      final picture = await client.nativeImplementations.decryptFile(
        EncryptedFile(
          data: await client.downloadMxcCached(url),
          k: k,
          iv: iv,
          sha256: sha256,
        ),
      );
      if (picture == null) throw Exception('The wallpaper is damaged');
      _remember(url, picture);
      return picture;
    }
    throw const FormatException('Not the key of a wallpaper');
  }

  /// Uploads [picture] for [room].
  static Future<void> set(
    Room room,
    Uint8List picture, {
    required double opacity,
    required double blur,
  }) async {
    final client = room.client;
    final backupKey = await _backupKey(client);
    if (backupKey == null) throw Exception('No chat backup on this device');
    final small = (await MatrixImageFile.shrink(
      bytes: picture,
      name: 'wallpaper',
      maxDimension: _maxDimension,
      customImageResizer: client.customImageResizer,
      nativeImplementations: client.nativeImplementations,
    )).bytes;
    final file = await encryptFile(small);
    final url = await client.uploadContent(
      file.data,
      filename: 'file',
      contentType: 'application/octet-stream',
    );
    final key = await SSSS.encryptAes(
      jsonEncode({'k': file.k, 'iv': file.iv, 'sha256': file.sha256}),
      backupKey,
      accountDataKey,
    );
    _remember(url, small);
    await _write(room, {
      'url': url.toString(),
      'opacity': opacity,
      'blur': blur,
      'key': {'iv': key.iv, 'ciphertext': key.ciphertext, 'mac': key.mac},
    });
  }

  /// Keeps the picture.
  Future<void> adjust(
    Room room, {
    required double opacity,
    required double blur,
  }) => _write(room, {
    'url': url.toString(),
    'opacity': opacity,
    'blur': blur,
    'key': _key,
  });

  /// Back to the wallpaper for all chats.
  static Future<void> remove(Room room) => _write(room, {});

  static Future<void> _write(Room room, Map<String, Object?> content) async {
    await room.client.setAccountDataPerRoom(
      room.client.userID!,
      room.id,
      accountDataKey,
      content,
    );
    // Ahead of the sync that brings it.
    room.roomAccountData[accountDataKey] = BasicEvent(
      type: accountDataKey,
      content: content,
    );
    _changed.add(room);
  }
}

extension SCommWallpaperUpdates on Stream<Object?> {
  /// Also tells when [room]'s wallpaper changes.
  Stream<Object?> orSCommWallpaperOf(Room room) => StreamGroup.merge([
    this,
    SCommWallpaper._changed.stream.where((changed) => changed.id == room.id),
    room.client.onSync.stream.where(
      (sync) =>
          sync.rooms?.join?[room.id]?.accountData?.any(
            (e) => e.type == SCommWallpaper.accountDataKey,
          ) ??
          false,
    ),
  ]);
}

/// The wallpaper behind a chat.
class SCommWallpaperView extends StatefulWidget {
  final SCommWallpaper wallpaper;
  final Client client;

  SCommWallpaperView(this.wallpaper, {required this.client})
    : super(key: ValueKey(wallpaper.url));

  @override
  State<SCommWallpaperView> createState() => _SCommWallpaperViewState();
}

class _SCommWallpaperViewState extends State<SCommWallpaperView> {
  late Uint8List? _picture = widget.wallpaper.cached;

  @override
  void initState() {
    super.initState();
    if (_picture == null) _load();
  }

  Future<void> _load() async {
    try {
      final picture = await widget.wallpaper.load(widget.client);
      if (mounted) setState(() => _picture = picture);
    } catch (e, s) {
      Logs().w('Unable to show the wallpaper of a chat', e, s);
    }
  }

  @override
  Widget build(BuildContext context) {
    final picture = _picture;
    if (picture == null) return const SizedBox.shrink();
    final size = MediaQuery.sizeOf(context);
    return SCommWallpaperPicture(
      picture,
      opacity: widget.wallpaper.opacity,
      blur: widget.wallpaper.blur,
      width: size.width,
      height: size.height,
    );
  }
}

class SCommWallpaperPicture extends StatelessWidget {
  final Uint8List picture;
  final double opacity;
  final double blur;
  final double width;
  final double height;

  const SCommWallpaperPicture(
    this.picture, {
    required this.opacity,
    required this.blur,
    required this.width,
    required this.height,
    super.key,
  });

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: opacity,
    child: ImageFiltered(
      imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
      child: Image.memory(
        picture,
        width: width,
        height: height,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    ),
  );
}
