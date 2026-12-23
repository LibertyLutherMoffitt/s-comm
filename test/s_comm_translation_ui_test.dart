// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/translation/android_os_translation_engine.dart';
import 'package:fluffychat/s_comm/translation/libre_translate_engine.dart';
import 'package:fluffychat/s_comm/translation/message_translation.dart';
import 'package:fluffychat/s_comm/translation/translate_dialog.dart';
import 'package:fluffychat/s_comm/translation/translation_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_language.dart';
import 'package:fluffychat/s_comm/translation/translation_server_account.dart';
import 'package:fluffychat/s_comm/translation/translation_service.dart';
import 'package:fluffychat/s_comm/translation/translators.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const nb = TranslationLanguage.norwegian;
const la = TranslationLanguage.latin;
const eo = TranslationLanguage.esperanto;
const en = TranslationLanguage.english;

Widget app(Widget home) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: L10n.localizationsDelegates,
  supportedLocales: L10n.supportedLocales,
  home: Scaffold(body: home),
);

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  group('initialTranslationPair', () {
    test('detected language into the default target', () {
      expect(
        initialTranslationPair(detected: nb, target: en),
        const TranslationPair(nb, en),
      );
    });

    test('text already in the target translates out of it', () {
      final pair = initialTranslationPair(detected: en, target: en);
      expect(pair.source, en);
      expect(pair.target, isNot(en));
    });

    test('nothing detected picks another language as the source', () {
      final pair = initialTranslationPair(detected: null, target: nb);
      expect(pair.target, nb);
      expect(pair.source, isNot(nb));
    });
  });

  group('TranslationStore', () {
    test('loading, put and remove notify listeners', () {
      final store = TranslationStore.instance;
      var notified = 0;
      void listener() => notified++;
      store.addListener(listener);
      addTearDown(() {
        store.removeListener(listener);
        store.remove('\$e');
      });

      store.setLoading('\$e');
      expect(store.isLoading('\$e'), isTrue);
      store.put(
        '\$e',
        const Translation(
          original: 'Hei',
          text: 'Hello',
          pair: TranslationPair(nb, en),
          engineId: 'x',
        ),
      );
      expect(store.isLoading('\$e'), isFalse);
      expect(store.translationOf('\$e')!.text, 'Hello');
      store.remove('\$e');
      expect(store.translationOf('\$e'), isNull);
      store.remove('\$e'); // nothing to remove: no notification
      expect(notified, 3);
    });
  });

  testWidgets('translate dialog shows the pair state and returns the pair', (
    tester,
  ) async {
    TranslationPair? result;
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showTranslateDialog(
              context,
              initial: const TranslationPair(nb, en),
              setup: (
                routes: {
                  const TranslationPair(nb, en): TranslationRoute(
                    AndroidOsTranslationEngine(),
                    PairAvailability.ready,
                  ),
                  const TranslationPair(en, nb): TranslationRoute(
                    AndroidOsTranslationEngine(),
                    PairAvailability.needsDownload,
                  ),
                },
                serverError: null,
                serverSkipped: false,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Norwegian (Bokmål)'), findsOneWidget);
    expect(find.text('Ready'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.swap_vert));
    await tester.pumpAndSettle();
    expect(
      find.text("Needs a download in your phone's translation settings"),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(TextButton, 'Translate'));
    await tester.pumpAndSettle();
    expect(result, const TranslationPair(en, nb));
  });

  testWidgets('offers what would help, then checks again', (tester) async {
    const pair = TranslationPair(nb, en);
    final server = Uri.parse('https://example.org/translate');
    final signIn = TranslationSignInRequired(
      server,
      TranslationSignInInfo.parse({
        'authorize_url': 'https://example.org/o/authorize/',
        'token_url': 'https://example.org/o/token/',
        'client_id': 's-comm',
        'scope': 'translate',
      }, server)!,
    );
    // The phone always wants a download; the server changes along the way.
    TranslationSetup setup({Object? error, bool skipped = false}) => (
      routes: {
        pair: TranslationRoute(
          AndroidOsTranslationEngine(),
          PairAvailability.needsDownload,
        ),
      },
      serverError: error,
      serverSkipped: skipped,
    );
    var next = setup(error: signIn);
    var accept = false;
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showTranslateDialog(
              context,
              initial: pair,
              setup: setup(skipped: true),
              reload: () async => next,
              onAllowServer: () async => true,
              onSignIn: (_) async => accept,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final signInButton = find.text('Sign in to example.org to translate');
    final allowButton = find.text('Use the server in encrypted rooms');
    expect(find.text('Open settings'), findsOneWidget);
    expect(signInButton, findsNothing);

    await tester.tap(allowButton);
    await tester.pumpAndSettle();
    expect(allowButton, findsNothing);

    next = setup(error: const LibreTranslateException('no access'));
    await tester.tap(signInButton); // cancelled: still offered
    await tester.pumpAndSettle();
    expect(signInButton, findsOneWidget);

    accept = true;
    await tester.tap(signInButton); // signed in, but without access
    await tester.pumpAndSettle();
    expect(signInButton, findsNothing);
    expect(find.text("Can't use this server: no access"), findsOneWidget);

    // Back from the phone's settings with the language downloaded.
    next = (
      routes: {
        pair: TranslationRoute(
          AndroidOsTranslationEngine(),
          PairAvailability.ready,
        ),
      },
      serverError: null,
      serverSkipped: false,
    );
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(find.text('Ready'), findsOneWidget);
    expect(find.text('Open settings'), findsNothing);
  });

  testWidgets('picking the other side\'s language swaps them', (tester) async {
    TranslationPair? result;
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showTranslateDialog(
              context,
              initial: const TranslationPair(eo, la),
              setup: (
                routes: const {},
                serverError: null,
                serverSkipped: false,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text("This pair isn't available"), findsOneWidget);

    // Set From to Latin, which is the current Into.
    await tester.tap(find.text('Esperanto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Latin').last);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, 'Translate'));
    await tester.pumpAndSettle();
    expect(result, const TranslationPair(la, eo));
  });

  testWidgets('the several-messages dialog asks only for the target', (
    tester,
  ) async {
    TranslationLanguage? result;
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showTranslateIntoDialog(
              context,
              count: 3,
              initial: en,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Translate 3 messages'), findsOneWidget);
    expect(find.text('From'), findsNothing);

    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Esperanto').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Translate'));
    await tester.pumpAndSettle();
    expect(result, eo);
  });

  testWidgets('message translation shows, and hides on close', (tester) async {
    final store = TranslationStore.instance;
    addTearDown(() => store.remove('\$m'));
    await tester.pumpWidget(
      app(
        MessageTranslation(
          eventId: '\$m',
          currentText: () => 'Salve',
          textColor: Colors.black,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.translate), findsNothing);

    store.setLoading('\$m');
    await tester.pump();
    expect(find.text('Translating…'), findsOneWidget);

    store.put(
      '\$m',
      const Translation(
        original: 'Salve',
        text: 'Hello',
        pair: TranslationPair(la, en),
        engineId: 'x',
      ),
    );
    await tester.pump();
    expect(find.text('Translated from Latin'), findsOneWidget);
    expect(find.text('Hello'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    expect(find.text('Hello'), findsNothing);
  });

  testWidgets('a translation goes when its message is edited or deleted', (
    tester,
  ) async {
    final store = TranslationStore.instance;
    addTearDown(() => store.remove('\$n'));
    store.put(
      '\$n',
      const Translation(
        original: 'Salve',
        text: 'Hello',
        pair: TranslationPair(la, en),
        engineId: 'x',
      ),
    );
    for (final (text, shown) in [
      ('Salve', findsOneWidget),
      ('Vale', findsNothing),
      (null, findsNothing),
    ]) {
      await tester.pumpWidget(
        app(
          MessageTranslation(
            eventId: '\$n',
            currentText: () => text,
            textColor: Colors.black,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Hello'), shown);
    }
  });
}
