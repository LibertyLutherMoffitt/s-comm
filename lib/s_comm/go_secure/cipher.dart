// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// Turns text into what looks like an Enigma signal and back.
///
/// Only the look is Enigma's: a real one has been breakable since the 1930s.
/// Underneath is AES-256-GCM with a fresh random nonce for every message.
/// Its output is written as letters A–Z in groups of five, under a header
/// like the ones on real signals: the number of letters, the group that says
/// which key to use, and the message's own start position.
///
///     60 = KVZ QRT =
///     QRTBD WXYHA PLMZC …
///
/// Nothing else is needed to read it, so any Matrix client can carry it as
/// an ordinary text message.
abstract class GoSecureCipher {
  static const keyLength = 32;
  static const _nonceLength = 12;
  static const _tagLength = 16;
  static const _overhead = _nonceLength + _tagLength;

  /// 7 bytes always fit in 12 letters (26^12 > 2^56), so 35 bytes are
  /// exactly 60 letters: twelve full groups.
  static const _byteChunk = 7;
  static const _letterChunk = 12;
  static const _blockLength = 35;

  static const groupLength = 5;

  /// Longer texts could go over Matrix's limit of 64 KiB an event: a reply
  /// carries its own letters twice and the quoted ones twice, and encrypted
  /// rooms add a third.
  static const maxTextBytes = 5000;

  static final _random = Random.secure();

  static Uint8List randomBytes(int length) =>
      Uint8List.fromList(List.generate(length, (_) => _random.nextInt(256)));

  static bool fits(String text) => utf8.encode(text).length <= maxTextBytes;

  /// [context] is what the message is tied to (room, session, sender). It
  /// isn't secret, but opening fails if it differs, so a signal can't be
  /// passed off as somebody else's or replayed in another room.
  static String seal(
    String text, {
    required Uint8List key,
    required String keyGroup,
    required String context,
    bool emote = false,
  }) {
    final plain = _pad(utf8.encode(text), emote: emote);
    final nonce = randomBytes(_nonceLength);
    final sealed = _gcm(true, key, nonce, context).process(plain);
    final letters = bytesToLetters(Uint8List.fromList([...nonce, ...sealed]));
    return '${letters.length} = $keyGroup ${letters.substring(0, 3)} =\n'
        '${groups(letters).join(' ')}';
  }

  /// Null if it isn't a signal, was changed, or was sealed with another key
  /// or [context].
  static GoSecureText? open(
    String signal, {
    required Uint8List key,
    required String context,
  }) {
    final letters = GoSecureSignal.tryParse(signal)?.letters;
    if (letters == null) return null;
    final bytes = lettersToBytes(letters);
    if (bytes == null || bytes.length <= _overhead) return null;
    try {
      final plain = _gcm(
        false,
        key,
        Uint8List.sublistView(bytes, 0, _nonceLength),
        context,
      ).process(Uint8List.sublistView(bytes, _nonceLength));
      return _unpad(plain);
    } on InvalidCipherTextException {
      return null;
    } on ArgumentError {
      return null;
    } on FormatException {
      return null;
    }
  }

  static GCMBlockCipher _gcm(
    bool encrypt,
    Uint8List key,
    Uint8List nonce,
    String context,
  ) => GCMBlockCipher(AESEngine())
    ..init(
      encrypt,
      AEADParameters(
        KeyParameter(key),
        _tagLength * 8,
        nonce,
        utf8.encode(context),
      ),
    );

  /// One byte for the kind of message, the text, a 0x80 marker and zeros up
  /// to a full block, so the length only tells roughly how much was written.
  static Uint8List _pad(List<int> text, {required bool emote}) {
    final length = text.length + 2;
    final blocks = ((length + _overhead) / _blockLength).ceil();
    return Uint8List(blocks * _blockLength - _overhead)
      ..first = emote ? 1 : 0
      ..setRange(1, 1 + text.length, text)
      ..[1 + text.length] = 0x80;
  }

  static GoSecureText? _unpad(Uint8List plain) {
    var end = plain.length - 1;
    while (end > 0 && plain[end] == 0) {
      end--;
    }
    if (end < 1 || plain[end] != 0x80 || plain.first > 1) return null;
    return GoSecureText(
      utf8.decode(Uint8List.sublistView(plain, 1, end)),
      emote: plain.first == 1,
    );
  }

  /// [bytes] must be a multiple of 7 long. Divides byte by byte, because
  /// the numbers don't fit in JavaScript's integers.
  static String bytesToLetters(Uint8List bytes) {
    assert(bytes.length % _byteChunk == 0);
    final out = StringBuffer();
    for (var start = 0; start < bytes.length; start += _byteChunk) {
      final number = bytes.sublist(start, start + _byteChunk);
      final chunk = List.filled(_letterChunk, 0);
      for (var i = _letterChunk - 1; i >= 0; i--) {
        var remainder = 0;
        for (var b = 0; b < _byteChunk; b++) {
          final value = remainder * 256 + number[b];
          number[b] = value ~/ 26;
          remainder = value % 26;
        }
        chunk[i] = 0x41 + remainder;
      }
      out.write(String.fromCharCodes(chunk));
    }
    return out.toString();
  }

  /// Null if [letters] can't have come from [bytesToLetters].
  static Uint8List? lettersToBytes(String letters) {
    if (letters.isEmpty || letters.length % _letterChunk != 0) return null;
    final out = BytesBuilder(copy: false);
    for (var start = 0; start < letters.length; start += _letterChunk) {
      final number = Uint8List(_byteChunk);
      for (var i = 0; i < _letterChunk; i++) {
        var carry = letters.codeUnitAt(start + i) - 0x41;
        if (carry < 0 || carry > 25) return null;
        for (var b = _byteChunk - 1; b >= 0; b--) {
          final value = number[b] * 26 + carry;
          number[b] = value & 0xff;
          carry = value >> 8;
        }
        if (carry != 0) return null;
      }
      out.add(number);
    }
    return out.takeBytes();
  }

  static List<String> groups(String letters) => [
    for (var i = 0; i < letters.length; i += groupLength)
      letters.substring(i, min(i + groupLength, letters.length)),
  ];

  /// The three letters that name a session's key in its signals, like the
  /// Kenngruppe that told Enigma operators which key was in use.
  static String keyGroup(String sessionId) {
    final hash = SHA256Digest().process(utf8.encode('group|$sessionId'));
    return String.fromCharCodes([
      for (var i = 0; i < 3; i++) 0x41 + hash[i] % 26,
    ]);
  }
}

class GoSecureText {
  final String text;

  /// Sent with /me.
  final bool emote;

  const GoSecureText(this.text, {this.emote = false});
}

/// The parts of a signal, as anyone can read them.
class GoSecureSignal {
  final String keyGroup;
  final String startPosition;
  final String letters;

  const GoSecureSignal({
    required this.keyGroup,
    required this.startPosition,
    required this.letters,
  });

  // Anchored at the end only: Matrix clients put "* " before edits and a
  // quote before replies.
  static final _pattern = RegExp(
    r'(\d+) = ([A-Z]{3}) ([A-Z]{3}) =\s+([A-Z]+(?: [A-Z]+)*)\s*$',
  );

  static GoSecureSignal? tryParse(String body) {
    final match = _pattern.firstMatch(body);
    if (match == null) return null;
    final letters = match[4]!.replaceAll(' ', '');
    if (letters.length.toString() != match[1]) return null;
    return GoSecureSignal(
      keyGroup: match[2]!,
      startPosition: match[3]!,
      letters: letters,
    );
  }
}
