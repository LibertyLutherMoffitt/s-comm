// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

@TestOn('linux')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/linux_bundle.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/s_comm_version.dart';
import 'package:fluffychat/s_comm/updater.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// GitHub, with one release, and with [unstable] an unstable build too.
class _GitHub {
  String version = '0.2.1';

  /// An unstable build, listed with the releases (not at `/latest`).
  String? unstable;
  List<int> file = utf8.encode('the new version');
  String? digest;
  bool offline = false;

  /// Cuts the next download short after this many bytes.
  int? cutAfter;
  bool supportsRange = true;
  final List<String?> ranges = [];
  final List<String> apiPaths = [];

  /// Holds downloads back until it completes.
  Completer<void>? hold;

  Map<String, Object?> _release(String version, {bool prerelease = false}) => {
    'tag_name': 'v$version',
    'prerelease': prerelease,
    'draft': false,
    'assets': [
      for (final suffix in [
        '-linux-x64.tar.gz',
        '-web.tar.gz',
        '-windows-x64-setup.exe',
        '.apk',
      ])
        {
          'name': 's-comm-$version$suffix',
          'browser_download_url': 'https://dl.test/$version$suffix',
          'size': file.length,
          'digest': digest ?? 'sha256:${sha256.convert(file)}',
        },
    ],
  };

  late final client = MockClient.streaming((request, _) async {
    if (offline) throw const SocketException('offline');
    if (request.url.host == 'api.github.com') {
      apiPaths.add(request.url.path);
      final unstable = this.unstable;
      final json = request.url.path.endsWith('/latest')
          ? _release(version)
          : [
              // A draft is never offered, even when it's newer.
              {..._release('9.9.9', prerelease: true), 'draft': true},
              _release(version),
              if (unstable != null) _release(unstable, prerelease: true),
            ];
      return _response(utf8.encode(jsonEncode(json)));
    }
    await hold?.future;
    final range = request.headers['Range'];
    ranges.add(range);
    final offset = range == null || !supportsRange
        ? 0
        : int.parse(RegExp(r'\d+').stringMatch(range)!);
    final body = file.sublist(offset);
    final cut = cutAfter;
    cutAfter = null;
    return _response(
      cut == null ? body : body.sublist(0, cut),
      status: offset == 0 ? 200 : 206,
      thenFail: cut != null,
    );
  });

  http.StreamedResponse _response(
    List<int> body, {
    int status = 200,
    bool thenFail = false,
  }) => http.StreamedResponse(() async* {
    yield body;
    if (thenFail) throw const SocketException('connection lost');
  }(), status);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const updates = MethodChannel('top.ws42.scomm/updates');
  late Directory temp;
  late _GitHub gitHub;
  late List<MethodCall> androidCalls;
  late bool metered;
  PlatformException? installError;

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('updater');
    gitHub = _GitHub();
    androidCalls = [];
    metered = false;
    installError = null;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '${temp.path}/cache',
    );
    messenger.setMockMethodCallHandler(updates, (call) async {
      androidCalls.add(call);
      if (call.method == 'isMetered') return metered;
      if (installError != null) throw installError!;
      return null;
    });
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init();
    await AppSettings.checkForUpdates.setItem(true);
    await SCommSettings.unstableUpdates.reset();
    await (await SharedPreferences.getInstance()).remove(
      'dismissed_update_version',
    );
  });
  tearDown(() {
    SCommUpdater.resetForTest();
    temp.deleteSync(recursive: true);
  });

  Future<T> online<T>(Future<T> Function() body) =>
      http.runWithClient(body, () => gitHub.client);

  File downloaded(String name) =>
      File('${temp.path}/cache/s_comm_updates/$name');

  group('download', () {
    SCommRelease release({String version = '0.2.1', String? digest}) =>
        SCommRelease(
          SCommVersion.tryParse(version)!,
          'https://dl.test/$version.apk',
          gitHub.file.length,
          digest ?? sha256.convert(gitHub.file).toString(),
        );
    Future<File> download([SCommRelease? r]) =>
        online(() => SCommUpdater.download(r ?? release(), '.apk'));

    test('once', () async {
      expect((await download()).readAsBytesSync(), gitHub.file);
      await download();
      expect(gitHub.ranges, [null]);
    });

    test('goes on after a lost connection', () async {
      gitHub.cutAfter = 5;
      await expectLater(download(), throwsA(anything));
      expect((await download()).readAsBytesSync(), gitHub.file);
      expect(gitHub.ranges, [null, 'bytes=5-']);
    });

    test('starts again when the server can only send all of it', () async {
      gitHub
        ..cutAfter = 5
        ..supportsRange = false;
      await expectLater(download(), throwsA(anything));
      expect((await download()).readAsBytesSync(), gitHub.file);
    });

    test('refuses and forgets a damaged file', () async {
      await expectLater(
        download(release(digest: '0' * 64)),
        throwsA(isA<FileSystemException>()),
      );
      expect(
        downloaded('').parent.listSync(recursive: true).whereType<File>(),
        isEmpty,
      );
      expect((await download()).readAsBytesSync(), gitHub.file);
    });

    test('does not reuse a file that is not the release', () async {
      final file = await download();
      final fake = List.filled(gitHub.file.length, 0);
      await file.writeAsBytes(fake);
      expect(await (await download()).readAsBytes(), gitHub.file);
    });

    test('keeps only the newest', () async {
      await download();
      await download(release(version: '0.2.2'));
      expect(downloaded('s-comm-0.2.1.apk').existsSync(), isFalse);
      expect(downloaded('s-comm-0.2.2.apk').existsSync(), isTrue);
    });
  });

  group('the banner', () {
    Future<void> pump(WidgetTester tester, String platform) async {
      SCommUpdater.resetForTest(platform: platform, version: '0.2.0');
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(body: SCommCheckForUpdatesButton()),
        ),
      );
      await tester.pumpAndSettle();
    }

    // Files and isolates need real time, which testWidgets fakes.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    Future<void> start(WidgetTester tester) async {
      final context = tester.element(find.byType(SCommCheckForUpdatesButton));
      await tester.runAsync(() => online(() => SCommUpdater.start(context)));
      await settle(tester);
    }

    Future<void> check(WidgetTester tester, {bool byUser = false}) async {
      await tester.runAsync(
        () => online(() => SCommUpdater.check(byUser: byUser)),
      );
      await settle(tester);
    }

    // In the zone with the fake GitHub, like the app's own taps never are.
    Future<void> tap(WidgetTester tester, String label) async {
      final button = tester.widget<TextButton>(
        find.widgetWithText(TextButton, label),
      );
      await tester.runAsync(() => online(() async => button.onPressed!()));
      await settle(tester);
    }

    // Timers must be gone before the test ends, not after.
    void banner(String name, Future<void> Function(WidgetTester) body) =>
        testWidgets(name, (tester) async {
          await body(tester);
          SCommUpdater.resetForTest();
        });

    const ready = 's-comm 0.2.1 is ready to install.';

    banner('Android downloads and installs', (tester) async {
      await pump(tester, 'android');
      await start(tester);
      expect(find.text(ready), findsOneWidget);
      await tap(tester, 'Install');
      expect(androidCalls.last.method, 'installApk');
      expect(
        androidCalls.last.arguments['path'],
        downloaded('s-comm-0.2.1.apk').path,
      );
      // The system asks: the button stays in case the answer is no.
      expect(find.text(ready), findsOneWidget);
    });

    banner('a cancelled install can be tried again', (tester) async {
      await pump(tester, 'android');
      await start(tester);
      installError = PlatformException(code: 'aborted');
      await tap(tester, 'Install');
      expect(find.text(ready), findsOneWidget);
      await tap(tester, 'Install');
      expect(androidCalls.where((c) => c.method == 'installApk').length, 2);
    });

    banner('mobile data asks before downloading', (tester) async {
      metered = true;
      gitHub.file = List.filled(2000000, 1);
      await pump(tester, 'android');
      await start(tester);
      expect(find.text('s-comm 0.2.1 is available (2 MB).'), findsOneWidget);
      expect(gitHub.ranges, isEmpty);
      await tap(tester, 'Download');
      expect(find.text(ready), findsOneWidget);
      expect(gitHub.ranges, [null]);
    });

    banner('a newer release takes the place of the old offer', (tester) async {
      await pump(tester, 'android');
      await start(tester);
      gitHub.version = '0.2.2';
      await check(tester);
      expect(find.byType(MaterialBanner), findsOneWidget);
      expect(find.text(ready), findsNothing);
      await tap(tester, 'Install');
      expect(
        androidCalls.last.arguments['path'],
        downloaded('s-comm-0.2.2.apk').path,
      );
      await tap(tester, 'Later');
      expect(find.byType(MaterialBanner), findsNothing);
    });

    banner('Later is for this version, until asked', (tester) async {
      await pump(tester, 'windows');
      await start(tester);
      await tap(tester, 'Later');
      expect(find.byType(MaterialBanner), findsNothing);
      await check(tester);
      expect(find.byType(MaterialBanner), findsNothing);
      await check(tester, byUser: true);
      expect(find.text('Restart and update'), findsOneWidget);
      await tap(tester, 'Later');
      gitHub.version = '0.2.2';
      await check(tester);
      expect(find.byType(MaterialBanner), findsOneWidget);
    });

    banner("doesn't take down another banner", (tester) async {
      await pump(tester, 'windows');
      final context = tester.element(find.byType(SCommCheckForUpdatesButton));
      ScaffoldMessenger.of(context).showMaterialBanner(
        const MaterialBanner(content: Text('audio'), actions: [SizedBox()]),
      );
      await settle(tester);
      await start(tester);
      expect(find.text('audio'), findsOneWidget);
      ScaffoldMessenger.of(context).removeCurrentMaterialBanner();
      await settle(tester);
      expect(find.text(ready), findsOneWidget);
    });

    banner('a failed download links to it', (tester) async {
      gitHub.digest = 'sha256:${'0' * 64}';
      await pump(tester, 'windows');
      await start(tester);
      expect(find.text('Update 0.2.1 available'), findsOneWidget);
      // Works the next time, in the same banner.
      gitHub.digest = null;
      await check(tester);
      expect(find.text(ready), findsOneWidget);
      expect(find.byType(MaterialBanner), findsOneWidget);
    });

    banner('nothing new, offline, or turned off', (tester) async {
      await pump(tester, 'android');
      gitHub.version = '0.2.0';
      await start(tester);
      expect(find.byType(MaterialBanner), findsNothing);
      await tap(tester, 'Check for updates');
      expect(find.text('s-comm 0.2.0 is up to date.'), findsOneWidget);
      gitHub.offline = true;
      await tap(tester, 's-comm 0.2.0 is up to date.');
      expect(find.text('Unable to check for updates.'), findsOneWidget);

      SCommUpdater.resetForTest(platform: 'android', version: '0.2.0');
      gitHub
        ..offline = false
        ..version = '0.2.1';
      await AppSettings.checkForUpdates.setItem(false);
      await start(tester);
      expect(find.byType(MaterialBanner), findsNothing);
    });

    banner('a dev build never updates', (tester) async {
      await pump(tester, 'android');
      SCommUpdater.resetForTest(platform: 'android');
      expect(SCommUpdater.supported, isFalse);
      await start(tester);
      expect(find.byType(MaterialBanner), findsNothing);
    });

    banner('Linux installs, twice over', (tester) async {
      File pack(String dir, String version) {
        File('${temp.path}/$dir/s-comm')
          ..createSync(recursive: true)
          ..writeAsStringSync(version);
        Directory('${temp.path}/$dir/data').createSync();
        Process.runSync('tar', [
          '-czf',
          '${temp.path}/$dir.tar.gz',
          '-C',
          '${temp.path}/$dir/',
          '.',
        ]);
        return File('${temp.path}/$dir.tar.gz');
      }

      pack('app', 'old');
      String installed() => File('${temp.path}/app/s-comm').readAsStringSync();
      gitHub.file = pack('one', 'one').readAsBytesSync();
      await pump(tester, 'linux');
      SCommUpdater.resetForTest(
        platform: 'linux',
        version: '0.2.0',
        bundle: SCommLinuxBundle('${temp.path}/app/s-comm'),
      );
      await start(tester);
      expect(installed(), 'one');
      expect(
        find.text('s-comm 0.2.1 is installed and starts next time.'),
        findsOneWidget,
      );
      // Not downloaded again.
      await check(tester);
      expect(gitHub.ranges.length, 1);

      gitHub
        ..version = '0.2.2'
        ..file = pack('two', 'two').readAsBytesSync();
      await check(tester);
      expect(installed(), 'two');
      expect(
        find.text('s-comm 0.2.2 is installed and starts next time.'),
        findsOneWidget,
      );
      expect(find.text('Restart now'), findsOneWidget);
    });
  });

  group('the Settings tile', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    Future<void> pump(WidgetTester tester) async {
      SCommUpdater.resetForTest(platform: 'android', version: '0.2.0');
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(body: ListView(children: const [SCommUpdateTile()])),
        ),
      );
      await tester.pumpAndSettle();
      // As the app does when it starts, only with checks turned off, so
      // that only the tile looks.
      await AppSettings.checkForUpdates.setItem(false);
      final context = tester.element(find.byType(SCommUpdateTile));
      await tester.runAsync(() => SCommUpdater.start(context));
      await settle(tester);
    }

    Future<void> tapTile(WidgetTester tester) async {
      final tile = tester.widget<ListTile>(find.byType(ListTile));
      await tester.runAsync(() => online(() async => tile.onTap!()));
      await settle(tester);
    }

    testWidgets('finds an update and installs it', (tester) async {
      await pump(tester);
      expect(find.text('s-comm 0.2.0'), findsOneWidget);
      expect(gitHub.ranges, isEmpty);

      await tapTile(tester);
      // The tile and the banner both say so, and both can install it.
      expect(find.text('s-comm 0.2.1 is ready to install.'), findsNWidgets(2));
      final install = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Install'),
      );
      await tester.runAsync(() async => install.onPressed!());
      await settle(tester);
      expect(androidCalls.last.method, 'installApk');
      SCommUpdater.resetForTest();
    });

    testWidgets('says when there is nothing new', (tester) async {
      gitHub.version = '0.2.0';
      await pump(tester);
      await tapTile(tester);
      expect(find.text('s-comm 0.2.0 is up to date.'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      SCommUpdater.resetForTest();
    });
  });

  group('unstable updates', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    Future<void> pump(WidgetTester tester, {String version = '0.2.0'}) async {
      SCommUpdater.resetForTest(platform: 'android', version: version);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(
            body: ListView(
              children: const [
                SCommCheckForUpdatesButton(),
                SCommUnstableUpdatesTile(),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(SCommUnstableUpdatesTile));
      await tester.runAsync(() => online(() => SCommUpdater.start(context)));
      await settle(tester);
    }

    Future<String?> check(WidgetTester tester) async {
      final result = await tester.runAsync(
        () => online(() => SCommUpdater.check(byUser: true)),
      );
      await settle(tester);
      return result;
    }

    Future<void> flip(WidgetTester tester) async {
      final tile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
      await tester.runAsync(
        () => online(() async => tile.onChanged!(!tile.value)),
      );
      await settle(tester);
    }

    const unstableReady = 's-comm 0.2.1-unstable.2 is ready to install.';

    void unstable(String name, Future<void> Function(WidgetTester) body) =>
        testWidgets(name, (tester) async {
          gitHub
            ..version = '0.2.0'
            ..unstable = '0.2.1-unstable.2';
          await body(tester);
          SCommUpdater.resetForTest();
        });

    unstable('off by default: only releases', (tester) async {
      await pump(tester);
      expect(SCommSettings.unstableUpdates.value, isFalse);
      expect(find.byType(MaterialBanner), findsNothing);
      expect(gitHub.apiPaths, everyElement(endsWith('/releases/latest')));
    });

    unstable('on: the newest unstable build, never a draft', (tester) async {
      await pump(tester);
      await flip(tester);
      expect(SCommSettings.unstableUpdates.value, isTrue);
      expect(gitHub.apiPaths.last, endsWith('/releases'));
      expect(find.text(unstableReady), findsOneWidget);
      expect(downloaded('s-comm-0.2.1-unstable.2.apk').existsSync(), isTrue);
    });

    unstable('on: a release newer than the unstable builds wins', (
      tester,
    ) async {
      gitHub.version = '0.2.1';
      await SCommSettings.unstableUpdates.setItem(true);
      await pump(tester, version: '0.2.1-unstable.1');
      expect(find.text('s-comm 0.2.1 is ready to install.'), findsWidgets);
    });

    unstable('turned on with update checks off: no check', (tester) async {
      await AppSettings.checkForUpdates.setItem(false);
      await pump(tester);
      await flip(tester);
      expect(SCommSettings.unstableUpdates.value, isTrue);
      expect(gitHub.apiPaths, isEmpty);
      expect(find.byType(MaterialBanner), findsNothing);
    });

    unstable('turned off: the waiting build goes', (tester) async {
      await pump(tester);
      await flip(tester);
      expect(find.byType(MaterialBanner), findsOneWidget);
      await flip(tester);
      expect(SCommSettings.unstableUpdates.value, isFalse);
      expect(find.byType(MaterialBanner), findsNothing);
      expect(find.text(unstableReady), findsNothing);
      expect(downloaded('s-comm-0.2.1-unstable.2.apk').existsSync(), isFalse);
    });

    unstable('turned off during the download: not offered', (tester) async {
      await pump(tester);
      gitHub.hold = Completer();
      await flip(tester);
      await flip(tester);
      gitHub.hold!.complete();
      await settle(tester);
      expect(find.byType(MaterialBanner), findsNothing);
      expect(downloaded('s-comm-0.2.1-unstable.2.apk').existsSync(), isFalse);
    });

    unstable('turned off on an unstable build: kept until the release', (
      tester,
    ) async {
      gitHub.unstable = '0.2.1-unstable.3';
      await pump(tester, version: '0.2.1-unstable.2');
      expect(
        find.text('This unstable build stays until the next release.'),
        findsOneWidget,
      );
      expect(await check(tester), 's-comm 0.2.1-unstable.2 is up to date.');
      gitHub.version = '0.2.1';
      await check(tester);
      expect(find.text('s-comm 0.2.1 is ready to install.'), findsWidgets);
    });
  });
}
