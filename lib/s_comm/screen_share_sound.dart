// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/screen_share_quality.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart'
    as rtc
    show DesktopCapturerSource, SourceType;
import 'package:flutter_webrtc/flutter_webrtc.dart' show WebRTC;
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'screen_share_sound_stream.dart'
    if (dart.library.js_interop) 'screen_share_sound_stream_web.dart';

/// An app that plays sound now, which a screen share can take the sound of.
class SCommSoundApp {
  /// Its program (like `firefox`), or its name where the sound server
  /// doesn't say. A program that runs another has it after a colon, like
  /// `java:Minecraft`. [all] is every app but s-comm.
  final String id;
  final String name;

  /// What its streams are called and which program it is, if that says
  /// more than [name].
  final String detail;

  const SCommSoundApp(this.id, this.name, [this.detail = '']);

  static const all = '*';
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
          SCommSoundApp(
            app['id'] as String,
            app['name'] as String,
            app['detail'] as String? ?? '',
          ),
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
  /// sound to send with it, when an app plays any. On Windows it first asks
  /// what to share, which nothing else does there, and whether with sound.
  /// What goes wrong is said, as the button would otherwise do nothing.
  static Future<void> toggle(
    BuildContext context,
    lk.LocalParticipant participant,
    bool sharing,
  ) async {
    try {
      await _toggle(context, participant, sharing);
    } catch (e, s) {
      Logs().w('Unable to share the screen', e, s);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to share your screen: $e')),
        );
      }
    }
  }

  static bool get _windows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  static Future<void> _toggle(
    BuildContext context,
    lk.LocalParticipant participant,
    bool sharing,
  ) async {
    // Stopping the screen share also stops its sound.
    if (sharing) {
      await participant.setScreenShareEnabled(false);
      return;
    }
    if (_windows) return _startOnWindows(context, participant);
    final apps = await SCommScreenShareSound.apps();
    String? appId;
    // Also when none plays yet: "Every sound" takes the ones that start.
    if (apps != null) {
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
      await participant.publishAudioTrack(sound, publishOptions: _soundOptions);
    } catch (e, s) {
      Logs().w('Unable to share the sound of $appId', e, s);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Your screen is shared, but its sound isn't"),
          ),
        );
      }
    }
  }

  static const _soundOptions = lk.AudioPublishOptions(
    name: 'screen_share_audio',
    encoding: lk.AudioEncoding.presetMusicHighQuality,
    dtx: false,
    red: false,
  );

  static const _windowsSoundKey = 'top.ws42.scomm.call.share_sound_windows';

  /// flutter_webrtc on Windows shares nothing without a screen or window,
  /// and records the sound of a window's app, or of everything but s-comm
  /// for a screen.
  static Future<void> _startOnWindows(
    BuildContext context,
    lk.LocalParticipant participant,
  ) async {
    final source = await showDialog<rtc.DesktopCapturerSource>(
      context: context,
      builder: (context) => lk.ScreenSelectDialog(),
    );
    if (source == null || !context.mounted) return;
    final window = source.type == rtc.SourceType.Window;
    final last = AppSettings.store.getBool(_windowsSoundKey) ?? true;
    final withSound = await showDialog<bool>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Share sound too?'),
        children: [
          ListTile(
            leading: const Icon(Icons.volume_up_outlined),
            title: Text(window ? 'The sound of ${source.name}' : 'Every sound'),
            subtitle: Text(
              window
                  ? 'Only what that app plays'
                  : 'All that plays, but not this call',
            ),
            selected: last,
            onTap: () => Navigator.of(context).pop(true),
          ),
          ListTile(
            leading: const Icon(Icons.volume_off_outlined),
            title: const Text('No sound'),
            selected: !last,
            onTap: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );
    if (withSound == null) return;
    await AppSettings.store.setBool(_windowsSoundKey, withSound);
    // As the call's own default (call_view_model.dart), with the source.
    final options = lk.ScreenShareCaptureOptions(
      sourceId: source.id,
      captureScreenAudio: withSound,
      maxFrameRate: SCommScreenShareQuality.full.encoding!.maxFramerate
          .toDouble(),
      params: SCommScreenShareQuality.full,
    );
    final tracks = withSound
        ? await lk.LocalVideoTrack.createScreenShareTracksWithAudio(options)
        : [await lk.LocalVideoTrack.createScreenShareTrack(options)];
    for (final track in tracks) {
      if (track is lk.LocalVideoTrack) {
        await participant.publishVideoTrack(track);
      } else if (track is lk.LocalAudioTrack) {
        await participant.publishAudioTrack(
          track,
          publishOptions: _soundOptions,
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
              subtitle: app.detail.isEmpty ? null : Text(app.detail),
              selected: app.id == last,
              onTap: () => Navigator.of(context).pop(app.id),
            ),
          ListTile(
            leading: const Icon(Icons.surround_sound_outlined),
            title: const Text('Every sound'),
            subtitle: const Text('All apps, but not this call'),
            selected: last == SCommSoundApp.all,
            onTap: () => Navigator.of(context).pop(SCommSoundApp.all),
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
