// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/call_error.dart';
import 'package:fluffychat/s_comm/call_remote_sfus.dart';
import 'package:fluffychat/s_comm/call_ring.dart';
import 'package:fluffychat/s_comm/rtc_interop.dart';
import 'package:fluffychat/s_comm/screen_share_quality.dart';
import 'package:fluffychat/utils/error_reporter.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call_member.dart';
import 'package:fluffychat/utils/notifications/call_kit_params.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/position_from_build_context.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:just_audio/just_audio.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

class CallViewModelState {
  lk.Room? room;
  lk.LocalVideoTrack? localVideoTrack;
  bool startWithAudio = true;
  bool isLoading = false;
  Object? error;
  String? focusedTrack;
}

class CallViewModel extends ValueNotifier<CallViewModelState> {
  final Room room;
  Timeline? timeline;
  final AudioPlayer _audioPlayer = AudioPlayer(
    handleAudioSessionActivation: false,
  );
  DateTime? startTime;
  StreamSubscription? _onCallEncryptionKeysSub, _onCallMembersChanged;
  Timer? _resendCallMemberState;
  DelayedMatrixRtcLeave? _delayedLeave;
  bool waitForOtherSide = false;
  String? callKitId;

  Set<String> _lastSharedParticipants = {};

  /// s-comm: the last call's leaving, which joining waits for.
  static Future<void> _lastTeardown = Future.value();

  /// s-comm: the SFUs of those from other homeservers, which we listen on.
  SCommRemoteSfus? remoteSfus;

  /// s-comm: who we are on the SFU, which our key is set for: the identity
  /// in the token, and the one older clients assume.
  Set<String> _ownIdentities = {};
  DateTime? _keyCreatedAt;
  Uint8List? _lastKey;

  lk.BaseKeyProvider? _keyProvider;

  /// Completes once the LiveKit room exists. If setting up fails, joining
  /// reports that error instead of running into a missing room.
  late final Future<void> _setUp;
  bool _closed = false, _disposed = false;

  /// Setting up and joining take a while, and may end after hanging up.
  bool get _hungUp => _closed || _disposed;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  CallViewModel({required this.room}) : super(CallViewModelState()) {
    _setUp = init();
    _setUp.then((_) => start()).catchError((Object e, StackTrace s) {
      Logs().e('Unable to set up the call', e, s);
      if (_disposed) return;
      value.error = e;
      notifyListeners();
    });
  }

  /// s-comm: whether the call was joined and then lost the call server.
  bool get _lost =>
      startTime != null &&
      !value.isLoading &&
      !_closed &&
      value.room?.connectionState == lk.ConnectionState.disconnected;

  /// s-comm: what is wrong with the call now, if anything.
  Object? get callError =>
      value.error ??
      (_lost ||
              (startTime != null &&
                  value.room?.connectionState ==
                      lk.ConnectionState.reconnecting)
          ? lk.MediaConnectException()
          : null);

  /// s-comm: whether joining failed or the call was lost, so that it can be
  /// tried again.
  bool get canRetry => value.error != null || _lost;

  /// s-comm: called when a call between two people is over, as the other one
  /// hung up or [declined] it.
  void Function({required bool declined})? onOver;
  StreamSubscription? _onDecline;
  // s-comm: a call never ends by itself once the other one has joined. They
  // may only have crashed or lost the connection, and rejoin.
  bool _hadCompany = false, _declined = false;

  String? _ringId;

  /// Before ringing, as a decline can come before we are connected.
  void _listenForDecline() {
    _declined = false;
    _ringId = null;
    _onDecline?.cancel();
    if (!room.isDirectChat) return;
    _onDecline = SCommCallRing.declines(room, () => _ringId).listen((event) {
      if (event.senderId == room.client.userID ||
          _hadCompany ||
          _closed ||
          _disposed) {
        return;
      }
      _declined = true;
      // Otherwise once connected, as that can't be stopped halfway.
      if (!value.isLoading) onOver?.call(declined: true);
    });
  }

  void setFocusedTrack(String trackId) {
    Logs().d('Set focus on', trackId);
    if (value.focusedTrack == trackId) {
      value.focusedTrack = null;
    } else {
      value.focusedTrack = trackId;
    }
    notifyListeners();
  }

  Future<void> _onCallEncryptionKeys(SCommCallKey callKeys) async {
    final keyProvider = _keyProvider;
    if (keyProvider == null) {
      ErrorReporter(
        null,
        'Received a new key but the keyProvider is not ready yet!',
      ).onErrorCallback(Exception(), StackTrace.current);
      return;
    }
    final knownCallId = room.ownMatrixRtcMembership?.callId;
    if (callKeys.roomId != room.id ||
        (knownCallId != null &&
            callKeys.callId != null &&
            callKeys.callId != knownCallId)) {
      Logs().d('Received call key for wrong group call.');
      return;
    }

    // s-comm: libwebrtc keeps keys 0 to 254, and Element Call counts to 255.
    if (callKeys.index >= 255) {
      Logs().w('Unable to use call key ${callKeys.index}, the next one works');
      return;
    }
    // s-comm: for each identity the sender can have on the SFU, as Element
    // Call's is a hash of its member ID.
    for (final participantId in callKeys.identities(room)) {
      await keyProvider.setRawKey(
        callKeys.key,
        participantId: participantId,
        keyIndex: callKeys.index,
      );
    }
  }

  Future<void> _createKeyAndShare() async {
    final liveKitRoom = value.room;
    // s-comm: a call in an unencrypted room isn't encrypted (see init).
    if (liveKitRoom == null || liveKitRoom.roomOptions.encryption == null) {
      return;
    }

    final ownMemberId = '${room.client.userID}:${room.client.deviceID}';

    // s-comm: also those that don't say their member ID.
    final currentParticipants =
        room
            .getActiveMatrixRtcMembers()
            .map(SCommRtc.memberIdOf)
            .where((id) => id.startsWith('@'))
            .toSet()
          ..remove(ownMemberId);

    if (setEquals(currentParticipants, _lastSharedParticipants) &&
        currentParticipants.isNotEmpty) {
      Logs().d(
        'Participant list has not changed. No need to share keys again!',
      );
      return;
    }

    var index = liveKitRoom.roomOptions.encryption!.keyProvider.getLatestIndex(
      ownMemberId,
    );

    final keyCreatedAt = _keyCreatedAt;
    final canJustForwardToNewUsers =
        keyCreatedAt != null &&
        DateTime.now().difference(keyCreatedAt).inSeconds < 15 &&
        _lastSharedParticipants.difference(currentParticipants).isEmpty;

    late final Uint8List key;
    if (_lastKey == null || !canJustForwardToNewUsers) {
      // Key generation
      final rng = Random.secure();
      key = Uint8List(16);
      key.setAll(0, Iterable.generate(key.length, (i) => rng.nextInt(256)));
      // s-comm: libwebrtc keeps 255 keys, so 255 is no index.
      if (_lastKey != null) index = (index + 1) % 255;

      // s-comm: also for the identity the homeserver gave us on the SFU.
      for (final participantId in _ownIdentities) {
        await liveKitRoom.roomOptions.encryption!.keyProvider.setRawKey(
          key,
          keyIndex: index,
          participantId: participantId,
        );
      }
      _keyCreatedAt = DateTime.now();
      _lastKey = key;
      if (_lastKey != null) {
        for (final participantId in _ownIdentities) {
          await liveKitRoom.e2eeManager?.setKeyIndex(
            index,
            participantIdentity: participantId,
          );
        }
      }
    } else {
      key = _lastKey!;
    }

    final forwardParticipants = canJustForwardToNewUsers
        ? currentParticipants.difference(_lastSharedParticipants)
        : currentParticipants;
    _lastSharedParticipants = currentParticipants;
    unawaited(_shareKey(key, index, ownMemberId, forwardParticipants));
  }

  /// s-comm: joining doesn't wait for this, as the first message to a device
  /// can take a while.
  Future<void> _shareKey(
    Uint8List key,
    int index,
    String ownMemberId,
    Set<String> membershipIds,
  ) async {
    var failed = membershipIds;
    try {
      final (deviceKeys, unknown) = await _deviceKeysOf(membershipIds);
      await room.shareMatrixRtcCallKey(
        key: key,
        index: index,
        memberId: ownMemberId,
        deviceKeys: deviceKeys,
      );
      failed = unknown;
    } catch (e, s) {
      Logs().w('Unable to share the call key', e, s);
    }
    // Tried again with the next change.
    if (failed.isNotEmpty) {
      _lastSharedParticipants = _lastSharedParticipants.difference(failed);
    }
  }

  /// s-comm: the devices with these membership IDs, and the IDs without one.
  /// The devices of others are only known already if we share an encrypted
  /// chat. Without the key they would never see or hear us, so ask for them.
  Future<(List<DeviceKeys>, Set<String>)> _deviceKeysOf(
    Set<String> membershipIds,
  ) async {
    DeviceKeys? find(String membershipId) {
      final colon = membershipId.lastIndexOf(':');
      return room
          .client
          .userDeviceKeys[membershipId.substring(0, colon)]
          ?.deviceKeys[membershipId.substring(colon + 1)];
    }

    final ids = membershipIds.where((id) => id.contains(':'));
    final unknownUsers = ids
        .where((id) => find(id) == null)
        .map((id) => id.substring(0, id.lastIndexOf(':')))
        .toSet();
    if (unknownUsers.isNotEmpty) {
      await room.client.updateUserDeviceKeys(additionalUsers: unknownUsers);
    }
    final unknown = ids.where((id) => find(id) == null).toSet();
    if (unknown.isNotEmpty) Logs().w('No device keys found for $unknown');
    return (ids.map(find).nonNulls.toList(), unknown);
  }

  @protected
  Future<void> init() async {
    _onCallEncryptionKeysSub = room.client.onCallEncryptionKeys.listen(
      _onCallEncryptionKeys,
    );

    try {
      await WakelockPlus.enable();
    } catch (e, s) {
      // Optional. On Linux it needs the xdg-desktop-portal Inhibit interface,
      // which some desktops (e.g. Jay, many wlroots setups) don't provide.
      Logs().w('Unable to keep the screen awake during the call', e, s);
    }
    await lk.LiveKitClient.initialize();

    // kHKDF matches the key derivation used by element-web's LiveKit JS SDK
    final keyProviderOptions = rtc.KeyProviderOptions(
      sharedKey: false,
      ratchetSalt: Uint8List.fromList('LKFrameEncryptionKey'.codeUnits),
      ratchetWindowSize: 0,
      discardFrameWhenCryptorNotReady: true,
      keyDerivationAlgorithm: rtc.KeyDerivationAlgorithm.kHKDF,
      keyRingSize: 255,
    );
    final nativeKeyProvider = await rtc.frameCryptorFactory
        .createDefaultKeyProvider(keyProviderOptions);
    final baseKeyProvider = _keyProvider = lk.BaseKeyProvider(
      nativeKeyProvider,
      keyProviderOptions,
    );

    final liveKitRoom = value.room = lk.Room(
      roomOptions: lk.RoomOptions(
        adaptiveStream: true,
        dynacast: true,
        defaultAudioCaptureOptions: lk.AudioCaptureOptions(
          echoCancellation: true,
          noiseSuppression: true,
          autoGainControl: true,
          highPassFilter: true,
        ),
        defaultScreenShareCaptureOptions: lk.ScreenShareCaptureOptions(
          useiOSBroadcastExtension: PlatformInfos.isIOS,
          maxFrameRate: SCommScreenShareQuality.full.encoding!.maxFramerate
              .toDouble(),
          params: SCommScreenShareQuality.full,
        ),
        // s-comm: screen share as 1080p60 at the bitrate from the settings,
        // with simulcast fallbacks of 1080p30 and 540p15 that the SFU
        // switches viewers to when bandwidth or their tile size calls for
        // it. LiveKit's default is 1080p15 alone.
        defaultVideoPublishOptions: lk.VideoPublishOptions(
          screenShareEncoding: SCommScreenShareQuality.full.encoding,
          screenShareSimulcastLayers: SCommScreenShareQuality.fallbacks,
        ),
        // s-comm: as Element Call, only in an encrypted room. Element Call
        // sends unencrypted media in any other, which this couldn't read.
        encryption: room.encrypted
            ? lk.E2EEOptions(keyProvider: baseKeyProvider)
            : null,
      ),
    );

    liveKitRoom.events.on<lk.ParticipantConnectedEvent>((event) async {
      if (event.participant.identity ==
          liveKitRoom.localParticipant?.identity) {
        return;
      }
      _hadCompany = true;
      if (waitForOtherSide) {
        waitForOtherSide = false;
        await _audioPlayer.stop();
        final callKitId = this.callKitId;
        if (callKitId != null) {
          await FlutterCallkitIncoming.setCallConnected(callKitId);
          // The outgoing Telecom connection may not have existed on connect.
          await _setSpeakerOn(
            lk.AudioManager.instance.isSpeakerOutputPreferred,
            force: true,
          );
        }
      }
      _playJoinSound();
    });

    liveKitRoom.events.on<lk.ParticipantDisconnectedEvent>((event) {
      _playLeaveSound();
    });

    liveKitRoom.events.on<lk.TrackE2EEStateEvent>((event) {
      if (event.state == .kOk || event.state == .kNew) {
        Logs().i(
          'E2EE event from ${event.participant} (${event.publication})',
          event.state,
        );
        return;
      }
      if (event.state == .kMissingKey) {
        Logs().d('Waiting for call key...', event);
        return;
      }
      Logs().e('LiveKit E2EE Error', event);
    });

    if (_disposed) {
      await liveKitRoom.dispose();
      value.room = null;
      return;
    }
    liveKitRoom.addListener(notifyListeners);
  }

  /// Joins right away when answering a direct call, otherwise shows the
  /// camera preview. s-comm: after [init], which upstream does it in.
  @protected
  Future<void> start() async {
    if (_hungUp) return;
    if (room.isDirectChat && room.getOtherMatrixRtcMembers().isNotEmpty) {
      await connect();
    } else {
      final track = await _tryCreateCameraTrack();
      if (_disposed) {
        // Or the camera stays on.
        await track?.stop();
        await track?.dispose();
        return;
      }
      value.localVideoTrack = track;
      if (room.getOtherMatrixRtcMembers().firstOrNull?.callIntent == .voice) {
        value.localVideoTrack?.mute();
      }
      value.localVideoTrack?.addListener(notifyListeners);
      notifyListeners();
    }
  }

  Future<void> togglePreviewCamera() async {
    final track = value.localVideoTrack;
    if (track == null) return;
    if (!track.muted) {
      await track.mute();
      return;
    }
    track.removeListener(notifyListeners);
    await track.stop();
    value.localVideoTrack = await _tryCreateCameraTrack();
    value.localVideoTrack?.addListener(notifyListeners);

    notifyListeners();
  }

  void togglePreviewMic() {
    value.startWithAudio = !value.startWithAudio;
    notifyListeners();
  }

  bool participantRaisedHand(String matrixId) {
    final timeline = this.timeline;
    if (timeline == null) return false;
    return room.participantRaisedHandInMatrixRtcCall(matrixId, timeline);
  }

  Future<void> _onNewTimelineEvent(int i) async {
    final event = timeline?.events[i];
    if (event == null) return;
    switch (event.type) {
      case 'io.element.call.reaction':
        Logs().d(
          'Call reactions are not yet handled',
          event.content.tryGet<String>('emoji'),
        );
        // TODO: handle reaction
        break;
      case EventTypes.Reaction:
        final reactedEvent = await timeline!.getEventById(
          event.relationshipEventId!,
        );
        if (reactedEvent != null &&
            reactedEvent.type == MatrixRtcCallMember.eventType &&
            event.senderId == reactedEvent.senderId &&
            event.content
                    .tryGetMap<String, Object?>('m.relates_to')
                    ?.tryGet<String>('key') ==
                '🖐️') {
          Logs().d('User raised hand!');
          _playRaiseHandSound();
          notifyListeners();
        }
        break;
      case EventTypes.Redaction:
        notifyListeners();
        break;
    }
  }

  /// Returns null when no camera is available, so calls still work audio-only.
  Future<lk.LocalVideoTrack?> _tryCreateCameraTrack() async {
    try {
      return await lk.LocalVideoTrack.createCameraTrack();
    } on lk.TrackCreateException catch (e) {
      Logs().w('Unable to create camera track', e);
      return null;
    }
  }

  Future<void> connect() async {
    try {
      value.isLoading = true;
      value.error = null;
      _closed = false;
      notifyListeners();
      await _setUp;
      // s-comm: after the last call has left, see dispose.
      await _lastTeardown.timeout(
        const Duration(seconds: 10),
        onTimeout: () {},
      );
      if (_hungUp) return;
      final playWaitingSound =
          room.getOtherMatrixRtcMembers().isEmpty && room.isDirectChat;

      final intent =
          room.getOtherMatrixRtcMembers().firstOrNull?.callIntent ??
          (value.localVideoTrack?.muted == false ? .video : .voice);
      if (PlatformInfos.isMobile) await _setSpeakerOn(intent == .video);

      timeline?.cancelSubscriptions();
      timeline = await room.getTimeline(onInsert: _onNewTimelineEvent);
      // Scheduled before joining, so a crash right after joining still leaves.
      _delayedLeave?.restartTimer.cancel();
      _delayedLeave = await room.scheduleDelayedMatrixRtcLeave().catchError((
        e,
        s,
      ) {
        Logs().w('Unable to schedule delayed leave event', e, s);
        return null;
      });
      if (_hungUp) {
        timeline?.cancelSubscriptions();
        return await _leaveCall();
      }
      _listenForDecline();
      final credentials = await room.joinMatrixRtcCall(
        intent: intent,
        onRing: (eventId) => _ringId = eventId,
      );
      if (_hungUp) {
        timeline?.cancelSubscriptions();
        return await _leaveCall(joined: true);
      }
      _ownIdentities = {
        '${room.client.userID}:${room.client.deviceID}',
        ?credentials.identity,
      };
      _onCallMembersChanged?.cancel();
      _onCallMembersChanged = room.client.onSync.stream
          .where(
            (syncUpdate) => [
              ...?syncUpdate.rooms?.join?[room.id]?.timeline?.events,
              ...?syncUpdate.rooms?.join?[room.id]?.state,
            ].any((event) => event.type == MatrixRtcCallMember.eventType),
          )
          .listen((_) {
            notifyListeners();
            _createKeyAndShare();
            remoteSfus?.update(); // s-comm
            stayListed(intent, credentials.foci);
          });
      await _createKeyAndShare();

      final liveKitRoom = value.room;
      // Call was hung up while we were connecting.
      if (liveKitRoom == null || _hungUp) {
        return await _leaveCall(joined: true);
      }
      final previewTrack = value.localVideoTrack;
      value.localVideoTrack = null;
      previewTrack?.removeListener(notifyListeners);
      final startWithVideo = !(previewTrack?.muted ?? intent == .voice);
      final startWithAudio = value.startWithAudio;
      if (!startWithVideo) {
        await previewTrack?.stop();
        await previewTrack?.dispose();
      }
      await liveKitRoom.connect(
        credentials.url,
        credentials.jwt,
        fastConnectOptions: lk.FastConnectOptions(
          microphone: lk.TrackOption(
            track: startWithAudio ? await lk.LocalAudioTrack.create() : null,
          ),
          camera: lk.TrackOption(
            // Reuse the unmuted preview track so the camera does not restart.
            track: startWithVideo
                ? previewTrack ?? await _tryCreateCameraTrack()
                : null,
          ),
        ),
      );

      _resendCallMemberState?.cancel();
      _resendCallMemberState = Timer.periodic(const Duration(hours: 1), (_) {
        final ownMembership = room.ownMatrixRtcMembership;
        if (ownMembership == null) {
          _resendCallMemberState?.cancel();
          return;
        }
        room.setMatrixRtcMembershipState(
          ownMembership.fociPreferred,
          intent: intent,
          joinedAt: ownMembership.createdAt, // s-comm
        );
      });
      startTime = DateTime.now();
      // s-comm: and listen on the others' SFUs.
      await remoteSfus?.close();
      remoteSfus = SCommRemoteSfus(
        room: room,
        keyProvider: _keyProvider!,
        onChange: notifyListeners,
        ownTransports: {
          credentials.url,
          for (final focus in credentials.foci)
            focus.url.isNotEmpty ? focus.url : focus.livekitServiceUrl,
        },
      );
      unawaited(remoteSfus!.update());
      // Or they were only listed still, and leave that list soon.
      if (liveKitRoom.remoteParticipants.isNotEmpty || !playWaitingSound) {
        _hadCompany = true;
      }
      stayListed(intent, credentials.foci);

      if (PlatformInfos.isMobile) {
        final activeCalls = await FlutterCallkitIncoming.activeCalls();
        callKitId = activeCalls
            .firstWhereOrNull(
              (call) =>
                  call.extra?['roomId'] == room.id &&
                  call.extra?['clientName'] == room.client.clientName,
            )
            ?.id;
        if (callKitId == null) {
          final params = await buildFluffyChatCallKitParams(
            room,
            intent: intent,
          );
          await FlutterCallkitIncoming.startCall(params);
          callKitId = params.id;
        }
        await _setSpeakerOn(intent == .video);
      }
      if (playWaitingSound) {
        waitForOtherSide = true;
        _playWaitingSound();
      } else {
        final callKitId = this.callKitId;
        if (callKitId != null) {
          await FlutterCallkitIncoming.setCallConnected(callKitId);
        }
        _playJoinSound();
      }

      notifyListeners();
    } catch (e, s) {
      Logs().e('Error while connecting', e, s);
      value.error = e;
      // s-comm: a next try shares its key with everyone again.
      _lastSharedParticipants = {};
      // Don't leave a membership behind that others would show as a
      // participant waiting for media.
      await _leaveCall().catchError((e, s) {
        Logs().w('Unable to leave the call after failing to join', e, s);
      });
      // Camera or microphone permission denied by the user.
      if (e is String && e.contains('NotAllowedError')) return;
      // s-comm: the call says so. The dialog would open behind it and show up
      // after hanging up.
      if (SCommCallError.isConnection(e)) return;
      ErrorReporter(null, 'Unable to connect').onErrorCallback(e, s);
    } finally {
      value.isLoading = false;
      notifyListeners();
    }
    if (_declined && !_closed && !_disposed) onOver?.call(declined: true);
  }

  bool _listingAgain = false;

  /// s-comm: lists us as a member of the call again if we were taken off while
  /// in it. That happens when the leave that was scheduled before a reload or
  /// by a computer that then slept is sent. Without it the others neither see
  /// us nor share their keys.
  @visibleForTesting
  Future<void> stayListed(
    MatrixRtcCallIntent intent,
    List<MatrixRtcFocusPreferred> foci,
  ) async {
    if (room.ownMatrixRtcMembership != null ||
        _listingAgain ||
        _closed ||
        _disposed ||
        startTime == null ||
        canRetry) {
      return;
    }
    _listingAgain = true;
    try {
      Logs().i('We were taken off the call, joining again');
      final delayedLeave = _delayedLeave;
      try {
        if (delayedLeave != null) {
          await room.client.manageDelayedEvent(delayedLeave.delayId, .restart);
        }
      } catch (_) {
        // It was the one that was sent, so the next crash needs a new one.
        delayedLeave?.restartTimer.cancel();
        _delayedLeave = await room.scheduleDelayedMatrixRtcLeave();
      }
      if (_hungUp) return await _leaveCall();
      await room.setMatrixRtcMembershipState(foci, intent: intent);
      // Hung up in the meantime: that found nothing to leave yet.
      if (_hungUp) await _leaveCall(joined: true);
    } catch (e, s) {
      Logs().w('Unable to join the call again', e, s);
    } finally {
      _listingAgain = false;
    }
  }

  /// Ends our call membership, if there is one, so other clients don't keep
  /// showing us as a participant waiting for media. With [joined] also if the
  /// membership hasn't come back from the server yet.
  Future<void> _leaveCall({bool joined = false}) async {
    _resendCallMemberState?.cancel();
    final delayedLeave = _delayedLeave;
    _delayedLeave = null;
    if (!joined &&
        delayedLeave == null &&
        room.ownMatrixRtcMembership == null) {
      return;
    }
    await room.leaveMatrixRtcCall(delayedLeave: delayedLeave);
  }

  Future<void> close(BuildContext context) async {
    _closed = true;
    unawaited(remoteSfus?.close()); // s-comm
    _playLeaveSound();
    final liveKitRoom = value.room;
    liveKitRoom?.removeListener(notifyListeners);
    // Also runs when the LiveKit room was never created (setting up the
    // call failed), so hanging up still leaves the call.
    await showFutureLoadingDialog(
      context: context,
      future: () async {
        if (liveKitRoom != null) {
          if (liveKitRoom.connectionState != lk.ConnectionState.disconnected) {
            await liveKitRoom.disconnect();
          }
          await liveKitRoom.dispose();
          value.room = null;
        }
        await _leaveCall();
      },
    );
    if (context.mounted) {
      Matrix.of(context).activeCallRoomId.value = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _onDecline?.cancel();
    _onCallEncryptionKeysSub?.cancel();
    _onCallMembersChanged?.cancel();
    _resendCallMemberState?.cancel();
    _delayedLeave?.restartTimer.cancel();
    timeline?.cancelSubscriptions();
    value.localVideoTrack?.dispose();
    final callKitId = this.callKitId;
    if (callKitId != null) {
      FlutterCallkitIncoming.endCall(callKitId);
    }
    final liveKitRoom = value.room;
    liveKitRoom?.removeListener(notifyListeners);
    // s-comm: the next call waits for this, or our old connection and leave
    // can come after its join and take it off the call.
    final remoteSfus = this.remoteSfus;
    _lastTeardown =
        () async {
          await remoteSfus?.close();
          if (liveKitRoom != null) {
            if (liveKitRoom.connectionState !=
                lk.ConnectionState.disconnected) {
              await liveKitRoom.disconnect();
            }
            await liveKitRoom.dispose();
          }
          if (!_closed) await _leaveCall();
        }().catchError((Object e, StackTrace s) {
          Logs().w('Unable to leave the call', e, s);
        });
    _audioPlayer.dispose();
    WakelockPlus.disable();
    super.dispose();
  }

  Future<void> _playSoundIndex(
    AudioSource audioSource, {
    LoopMode loopMode = .off,
  }) async {
    if (_audioPlayer.playing) await _audioPlayer.stop();
    await _audioPlayer.setAudioSource(audioSource);
    if (_audioPlayer.loopMode != loopMode) {
      await _audioPlayer.setLoopMode(loopMode);
    }
    try {
      await _audioPlayer.play();
    } catch (e) {
      Logs().w('Unable to start audio player. Try again...', e);
      await Future.delayed(const Duration(milliseconds: 300));
      await _audioPlayer.play();
    }
  }

  final _joinSource = AudioSource.asset('assets/sounds/call_join.mp3');
  final _leaveSource = AudioSource.asset('assets/sounds/call_leave.mp3');
  final _raiseHandSource = AudioSource.asset(
    'assets/sounds/call_attention.mp3',
  );
  final _waitSource = AudioSource.asset('assets/sounds/call_wait.mp3');

  Future<void> _playJoinSound() => _playSoundIndex(_joinSource);

  Future<void> _playLeaveSound() => _playSoundIndex(_leaveSource);

  Future<void> _playRaiseHandSound() => _playSoundIndex(_raiseHandSource);

  Future<void> _playWaitingSound() =>
      _playSoundIndex(_waitSource, loopMode: .all);

  Future<lk.MediaDevice?> _selectMediaDevice(
    BuildContext context,
    List<lk.MediaDevice> devices,
    String? activeDeviceId,
  ) async {
    if (!context.mounted) return null;
    return await showMenu<lk.MediaDevice>(
      context: context,
      position: context.position,
      items: devices.isEmpty
          ? [
              PopupMenuItem(
                enabled: false,
                child: Text(L10n.of(context).noDevicesFound),
              ),
            ]
          : devices
                .map(
                  (device) => PopupMenuItem(
                    value: device,
                    child: Row(
                      mainAxisSize: .min,
                      spacing: 12,
                      children: [
                        Icon(
                          device.deviceId == activeDeviceId
                              ? Icons.check_circle_outlined
                              : Icons.circle_outlined,
                        ),
                        Expanded(
                          child: Text(
                            device.label,
                            maxLines: 1,
                            overflow: .ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
                .toList(),
    );
  }

  Future<void> selectCamera(BuildContext context) async {
    final devices = await lk.Hardware.instance.videoInputs();
    if (!context.mounted) return;
    final source = await _selectMediaDevice(
      context,
      devices,
      value.room?.selectedVideoInputDeviceId,
    );
    if (source == null) return;
    await value.room?.setVideoInputDevice(source);
  }

  Future<void> selectMicrophone(BuildContext context) async {
    final devices = await lk.Hardware.instance.audioInputs();
    if (!context.mounted) return;
    final source = await _selectMediaDevice(
      context,
      devices,
      value.room?.selectedAudioInputDeviceId,
    );
    if (source == null) return;
    await value.room?.setAudioInputDevice(source);
  }

  /// On Android, Telecom owns the route of a self-managed call and ignores
  /// LiveKit's routing, so the route must also be set on the Telecom call.
  /// A connected headset wins over the speaker unless [force] is set.
  Future<void> _setSpeakerOn(bool speakerOn, {bool force = false}) async {
    if (speakerOn && !force) {
      // Android lists Bluetooth inputs without BLUETOOTH_CONNECT, unlike the
      // AudioSwitch outputs. Ids are flutter_webrtc's device type names.
      final devices = [
        ...await lk.Hardware.instance.audioInputs(),
        ...await lk.Hardware.instance.audioOutputs(),
      ];
      speakerOn = !devices.any(
        (d) => d.deviceId == 'bluetooth' || d.deviceId == 'wired-headset',
      );
    }
    await lk.AudioManager.instance.setSpeakerOutputPreferred(speakerOn);
    final callKitId = this.callKitId;
    if (!PlatformInfos.isAndroid || callKitId == null) return;
    await FlutterCallkitIncoming.setAudioRoute(
      callKitId,
      speakerOn ? AudioRoute.speaker : AudioRoute.earpiece,
    );
  }

  Future<void> selectSpeaker(BuildContext context) async {
    final devices = await lk.Hardware.instance.audioOutputs();
    if (!context.mounted) return;
    if (devices.isEmpty && PlatformInfos.isMobile) {
      final preferSpeaker = lk.AudioManager.instance.isSpeakerOutputPreferred;
      final toggle = await showMenu<bool>(
        context: context,
        position: context.position,
        items: [
          PopupMenuItem(
            value: true,
            child: Row(
              mainAxisSize: .min,
              spacing: 12,
              children: [
                Icon(
                  preferSpeaker
                      ? Icons.check_circle_outlined
                      : Icons.circle_outlined,
                ),
                Expanded(
                  child: Text(
                    L10n.of(context).preferSpeaker,
                    maxLines: 1,
                    overflow: .ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
      if (toggle == null) return;
      await _setSpeakerOn(!preferSpeaker, force: true);
      return;
    }
    final source = await _selectMediaDevice(
      context,
      devices,
      value.room?.selectedAudioOutputDeviceId,
    );
    if (source == null) return;
    await value.room?.setAudioOutputDevice(source);
  }
}
