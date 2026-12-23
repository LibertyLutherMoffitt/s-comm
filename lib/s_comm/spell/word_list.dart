// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// A sorted list of lower-case words, kept as one string and the offsets of
/// its words, so a million Norwegian word forms fit in a few megabytes and
/// a lookup is a binary search.
class SCommWordList {
  final String _all;
  final Int32List _starts;

  SCommWordList._(this._all, this._starts);

  int get length => _starts.length - 1;

  String operator [](int i) => _all.substring(_starts[i], _starts[i + 1] - 1);

  /// Reads a list made by assets/s-comm/spell/build_dicts.py: gzipped,
  /// front-coded lines (the first character, chr(48 + n), says how many
  /// leading characters a word shares with the one before).
  static SCommWordList decode(Uint8List gzipped) {
    final text = utf8.decode(GZipDecoder().decodeBytes(gzipped));
    final all = StringBuffer();
    final starts = <int>[0];
    var prev = '';
    var length = 0;
    var lineStart = 0;
    while (lineStart < text.length) {
      var lineEnd = text.indexOf('\n', lineStart);
      if (lineEnd == -1) lineEnd = text.length;
      if (lineEnd > lineStart) {
        final shared = text.codeUnitAt(lineStart) - 48;
        final word =
            prev.substring(0, shared) + text.substring(lineStart + 1, lineEnd);
        all
          ..write(word)
          ..write('\n');
        length += word.length + 1;
        starts.add(length);
        prev = word;
      }
      lineStart = lineEnd + 1;
    }
    return SCommWordList._(all.toString(), Int32List.fromList(starts));
  }

  bool contains(String word) {
    var lo = 0;
    var hi = length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final c = _compareAt(mid, word);
      if (c == 0) return true;
      if (c < 0) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return false;
  }

  /// Compares word [i] with [word] without copying it out.
  int _compareAt(int i, String word) {
    final start = _starts[i];
    final len = _starts[i + 1] - 1 - start;
    final n = min(len, word.length);
    for (var k = 0; k < n; k++) {
      final d = _all.codeUnitAt(start + k) - word.codeUnitAt(k);
      if (d != 0) return d;
    }
    return len - word.length;
  }

  /// The words within [maxDistance] edits of [word] (a typed letter, a
  /// missing one, a wrong one, or two swapped), each with its distance.
  List<(int, String)> near(String word, int maxDistance) {
    final target = word.codeUnits;
    final n = target.length;
    final out = <(int, String)>[];
    var prev = List<int>.filled(n + 1, 0);
    var row = List<int>.filled(n + 1, 0);
    var prevPrev = List<int>.filled(n + 1, 0);
    for (var i = 0; i < length; i++) {
      final start = _starts[i];
      final len = _starts[i + 1] - 1 - start;
      if ((len - n).abs() > maxDistance) continue;
      for (var j = 0; j <= n; j++) {
        prev[j] = j;
      }
      var best = 0;
      var tooFar = false;
      for (var a = 1; a <= len; a++) {
        final ca = _all.codeUnitAt(start + a - 1);
        row.first = a;
        best = a;
        for (var b = 1; b <= n; b++) {
          final cost = ca == target[b - 1] ? 0 : 1;
          var v = min(min(prev[b] + 1, row[b - 1] + 1), prev[b - 1] + cost);
          if (a > 1 &&
              b > 1 &&
              ca == target[b - 2] &&
              _all.codeUnitAt(start + a - 2) == target[b - 1]) {
            v = min(v, prevPrev[b - 2] + 1);
          }
          row[b] = v;
          if (v < best) best = v;
        }
        if (best > maxDistance) {
          tooFar = true;
          break;
        }
        final t = prevPrev;
        prevPrev = prev;
        prev = row;
        row = t;
      }
      if (tooFar) continue;
      final d = prev[n];
      if (d <= maxDistance) out.add((d, _all.substring(start, start + len)));
    }
    return out;
  }
}
