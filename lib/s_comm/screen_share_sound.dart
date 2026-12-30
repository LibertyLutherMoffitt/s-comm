// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show WebRTC;
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'screen_share_sound_stream.dart'
    if (dart.library.js_interop) 'screen_share_sound_stream_web.dart';

/// An app that plays sound now, which a screen share can take the sound of.
class SCommSoundApp {
  /// Its program (like `firefox`), or its name where the sound server
  /// doesn't say.
  final String id;
  final String name;

  const SCommSoundApp(this.id, this.name);
}

/// Screen sharing with the sound of one app, on Linux.
///
/// Only that app's sound is sent, never everything the speakers play, so the
/// others don't hear their own voices back. The recording is native code in
/// s-comm's Nix build of flutter_webrtc (nix/flutter_webrtc-app-audio.patch).
/// Other builds don't have it, and share without sound as before.
abstract class SCommScreenShareSound {
  static const _lastAppKey = 'top.ws42.scomm.call.share_sound_app';

  static bool get _linux =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

  /// The apps playing sound now, other than s-comm. null where sharing sound
  /// isn't possible.
  static Future<List<SCommSoundApp>?> apps() async {
    if (!_linux) return null;
    try {
      final list = await WebRTC.invokeMethod<List<Object?>, Object?>(
        'sCommAudioApps',
      );
      return [
        for (final app in (list ?? const []).whereType<Map<Object?, Object?>>())
          SCommSoundApp(app['id'] as String, app['name'] as String),
      ];
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      Logs().w('Unable to list the apps playing sound', e);
      return null;
    }
  }

  /// A track with the sound of the app with this [appId].
  static Future<lk.LocalAudioTrack> track(String appId) async {
    final response = await WebRTC.invokeMethod<Map<Object?, Object?>, Object?>(
      'sCommAppAudio',
      {'app': appId},
    );
    if (response == null) throw Exception('No sound track');
    final stream = localStreamFromMap(response);
    // Made the way livekit_client makes a screen share's sound track.
    // ignore: invalid_use_of_internal_member
    return lk.LocalAudioTrack(
      lk.TrackSource.screenShareAudio,
      stream,
      stream.getAudioTracks().first,
      const lk.AudioCaptureOptions(),
    );
  }

  /// Starts or stops sharing the screen. Starting on Linux first asks whose
  /// sound to send with it, when an app plays any.
  static Future<void> toggle(
    BuildContext context,
    lk.LocalParticipant participant,
    bool sharing,
  ) async {
    // Stopping the screen share also stops its sound.
    if (sharing) {
      await participant.setScreenShareEnabled(false);
      return;
    }
    final apps = await SCommScreenShareSound.apps();
    String? appId;
    if (apps != null && apps.isNotEmpty) {
      if (!context.mounted) return;
      final choice = await _ask(context, apps);
      if (choice == null) return;
      appId = choice.isEmpty ? null : choice;
      await AppSettings.store.setString(_lastAppKey, choice);
    }
    final publication = await participant.setScreenShareEnabled(true);
    if (publication == null || appId == null) return;
    try {
      final sound = await track(appId);
      // A share can also end without the button, from the desktop's own
      // controls: its sound then goes with it.
      final listener = participant.createListener();
      listener.on<lk.LocalTrackUnpublishedEvent>((event) async {
        if (event.publication.source != lk.TrackSource.screenShareVideo) {
          return;
        }
        await listener.dispose();
        final publication = participant.getTrackPublicationBySource(
          lk.TrackSource.screenShareAudio,
        );
        if (publication != null) {
          await participant.removePublishedTrack(publication.sid);
        }
      });
      await participant.publishAudioTrack(
        sound,
        publishOptions: const lk.AudioPublishOptions(
          name: 'screen_share_audio',
          encoding: lk.AudioEncoding.presetMusicHighQuality,
          dtx: false,
          red: false,
        ),
      );
    } catch (e, s) {
      Logs().w('Unable to share the sound of $appId', e, s);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Your screen is shared, but its sound isn\'t'),
          ),
        );
      }
    }
  }

  /// '' for no sound, null when cancelled.
  static Future<String?> _ask(BuildContext context, List<SCommSoundApp> apps) {
    final last = AppSettings.store.getString(_lastAppKey);
    // The one picked last time comes first.
    final sorted = [...apps]
      ..sort((a, b) => (b.id == last ? 1 : 0) - (a.id == last ? 1 : 0));
    return showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Share sound too?'),
        children: [
          for (final app in sorted)
            ListTile(
              leading: const Icon(Icons.volume_up_outlined),
              title: Text(app.name),
              subtitle: app.name.toLowerCase() == app.id.toLowerCase()
                  ? null
                  : Text(app.id),
              selected: app.id == last,
              onTap: () => Navigator.of(context).pop(app.id),
            ),
          ListTile(
            leading: const Icon(Icons.volume_off_outlined),
            title: const Text('No sound'),
            selected: last == '',
            onTap: () => Navigator.of(context).pop(''),
          ),
        ],
      ),
    );
  }
}
