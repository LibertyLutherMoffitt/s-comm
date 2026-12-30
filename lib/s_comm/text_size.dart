// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:flutter/widgets.dart';

/// For people who made text larger in the settings of their device.
abstract class SCommTextSize {
  static double _device(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(16) / 16;

  /// The size of messages: our own setting on top of the one of the device,
  /// instead of replacing it.
  static TextScaler messages(BuildContext context) =>
      TextScaler.linear(_device(context) * AppSettings.fontSizeFactor.value);

  /// Whether text and a control no longer fit beside each other on a phone.
  static bool isLarge(BuildContext context) => _device(context) >= 1.5;

  /// [height], and what [lines] of text of [fontSize] need on top of it.
  static double height(
    BuildContext context,
    double height, {
    double fontSize = 14,
    int lines = 1,
  }) {
    final more = MediaQuery.textScalerOf(context).scale(fontSize) - fontSize;
    return height + (more > 0 ? more * 1.5 * lines : 0);
  }
}

/// One line of text that gets smaller rather than broken or cut off.
class SCommFittedText extends StatelessWidget {
  final String text;
  final TextStyle? style;

  const SCommFittedText(this.text, {super.key, this.style});

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: .scaleDown,
    child: Text(text, maxLines: 1, style: style),
  );
}

/// Something in the middle of a text. Flutter already makes all of it as large
/// as the text around it, so text inside it must not grow once more.
class SCommWidgetSpan extends WidgetSpan {
  SCommWidgetSpan({required Widget child, super.alignment, super.baseline})
    : super(child: MediaQuery.withNoTextScaling(child: child));
}
