// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:cross_file/cross_file.dart';
import 'package:fluffychat/s_comm/video_size.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:light_compressor_v2/light_compressor_v2.dart';
import 'package:matrix/matrix.dart';
import 'package:mime/mime.dart';

extension ResizeImage on XFile {
  Future<MatrixVideoFile> getVideoInfo({
    bool compress = true,
    // s-comm: the server's upload limit in bytes, to stay under it.
    int? maxUploadSize,
  }) async {
    MediaInfo? mediaInfo;
    String? destinationPath;
    try {
      if (PlatformInfos.isMobile || PlatformInfos.isMacOS) {
        if (compress) {
          final result = await LightCompressor().compressVideo(
            path: path,
            // s-comm: medium/5 MB made phone videos blurry.
            videoQuality: VideoQuality.high,
            android: AndroidConfig(isSharedStorage: false),
            ios: IOSConfig(saveInGallery: false),
            video: Video(
              videoName: name,
              targetSizeMb: sCommVideoTargetMb(maxUploadSize),
            ),
          );
          if (result is OnFailure) {
            Logs().e('Failed to compress video!', result);
          }
          if (result is OnSuccess) {
            destinationPath = result.destinationPath;
          }
        }
        mediaInfo = await LightCompressor().getMediaInfo(
          destinationPath ?? path,
        );
      }
    } catch (e, s) {
      Logs().w('Error while fetching video media info', e, s);
    }

    return MatrixVideoFile(
      bytes: destinationPath != null
          ? await XFile(destinationPath).readAsBytes()
          : await readAsBytes(),
      name: name,
      mimeType: destinationPath != null
          ? lookupMimeType(destinationPath)
          : mimeType,
      width: mediaInfo?.width,
      height: mediaInfo?.height,
      duration: mediaInfo?.duration?.inMilliseconds,
    );
  }

  Future<MatrixImageFile?> getVideoThumbnail() async {
    if (!PlatformInfos.isMobile) return null;

    try {
      final thumbnailPath = await LightCompressor().getVideoThumbnail(path);
      final bytes = await XFile(thumbnailPath).readAsBytes();
      return MatrixImageFile(bytes: bytes, name: name);
    } catch (e, s) {
      Logs().w('Error while compressing video', e, s);
    }
    return null;
  }
}
