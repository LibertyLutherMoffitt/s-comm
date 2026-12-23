// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/translation/translate_dialog.dart';
import 'package:fluffychat/s_comm/translation/translators.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The text of a message that gets translated, or null once it was deleted.
/// [displayEvent] is the message with its edits applied.
String? translatableText(Event displayEvent) => displayEvent.redacted
    ? null
    : displayEvent.calcUnlocalizedBody(hideReply: true, plaintextBody: true);

/// Shows a received message's translation inside its bubble, under the
/// original. Only on this screen; nothing is sent. Renders nothing when the
/// message hasn't been translated, or was edited or deleted since.
class MessageTranslation extends StatelessWidget {
  const MessageTranslation({
    required this.eventId,
    required this.currentText,
    required this.textColor,
    super.key,
  });

  final String eventId;

  /// The message's [translatableText] now.
  final String? Function() currentText;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    final store = TranslationStore.instance;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final l10n = L10n.of(context);
        var translation = store.translationOf(eventId);
        final loading = store.isLoading(eventId);
        if (translation == null && !loading) return const SizedBox.shrink();
        final text = currentText();
        if (translation?.original != text) translation = null;
        if (text == null || (translation == null && !loading)) {
          return const SizedBox.shrink();
        }

        final faded = textColor.withAlpha(180);
        final labelStyle = TextStyle(color: faded, fontSize: 12);
        return Padding(
          padding: const EdgeInsets.only(left: 16, right: 8, bottom: 8),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .start,
            children: [
              Divider(height: 1, color: faded.withAlpha(60)),
              Row(
                mainAxisSize: .min,
                children: [
                  Icon(Icons.translate, size: 14, color: faded),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      translation == null
                          ? l10n.translating
                          : l10n.translatedFrom(
                              translation.pair.source.localizedName(l10n),
                            ),
                      style: labelStyle,
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    tooltip: l10n.hideTranslation,
                    icon: Icon(Icons.close, color: faded),
                    onPressed: () => store.remove(eventId),
                  ),
                ],
              ),
              if (translation != null)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: SelectableText(
                    translation.text,
                    style: TextStyle(
                      color: textColor,
                      fontSize: AppConfig.messageFontSize,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
