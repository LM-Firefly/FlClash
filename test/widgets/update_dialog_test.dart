import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/host/app_update.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system/system.dart' show PermissionsApi;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:prism_ui/common_button.dart';

import '../helpers/host.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';

const _runningVersion = '0.8.95';

const _payload =
    '{"schemaVersion":2,"versions":[{"version":"0.8.96","tag":"v0.8.96",'
    '"date":"2026-08-16","prerelease":false,"groups":['
    '{"type":"breaking","entries":[{"id":"af20769","text":'
    '"Re-import backups"}]},'
    '{"type":"feat","entries":[{"id":"1a2b3c4","text":'
    '"Override scripts"}]}]}]}';

const _bulletsOnly =
    '<!-- flclash:changelog:begin -->\n'
    '- Override scripts\n'
    '<!-- flclash:changelog:end -->\n';

String _bodyWith(String payload) =>
    '$_bulletsOnly\n<!-- flclash:changelog:json\n$payload\n-->\n';

/// Has the host find a release with these [notes], once [gate] is through.
void _find(String notes, {Future<void>? gate}) =>
    widgetStore.run.answers['app_update.check'] = (_) async {
      await gate;
      return {'found': 'release', 'tag': 'v0.8.96', 'notes': notes};
    };

List<Object?> _asked(String method) => [
  for (final (asked, params) in widgetStore.calls)
    if (asked == method) params,
];

Future<UpdateCheckOutcome> checkUpdate(
  ProviderContainer container, {
  bool user = false,
}) => container.read(updateActionProvider.notifier).checkUpdate(user: user);

class _AndroidUpdateAction extends UpdateAction {
  @override
  PermissionsApi get permissions => PermissionsApi();
}

Future<ProviderContainer> pumpApp(
  WidgetTester tester, {
  Locale? locale,
  bool remote = false,
}) async {
  final container = ProviderContainer(
    overrides: [updateActionProvider.overrideWith(_AndroidUpdateAction.new)],
  );
  addTearDown(container.dispose);
  globalState.container = container;
  // Auto-disposed without a listener, which would drop the edits.
  container.listen(appSettingProvider, (_, _) {}, fireImmediately: true);
  container
      .read(viewSizeProvider.notifier)
      .update((_) => const Size(1200, 800));

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: TestApp(
        locale: locale,
        remoteFocus: remote,
        child: const HostScaffold(body: SizedBox.shrink()),
      ),
    ),
  );
  await tester.pump();
  return container;
}

String? focusedButtonLabel() {
  final button = FocusManager.instance.primaryFocus?.context
      ?.findAncestorWidgetOfExactType<TextButton>();
  if (button == null) return null;
  final label = find.descendant(
    of: find.byWidget(button),
    matching: find.byType(Text),
  );
  return (label.evaluate().single.widget as Text).data;
}

/// The dialog blocks until the user answers, so tests must close it before
/// awaiting the call that opened it.
Future<void> tapCancel(WidgetTester tester) async {
  await tester.tap(find.byType(TextButton).first);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    globalState.packageInfo = PackageInfo(
      appName: 'FlClash',
      packageName: 'com.follow.clash',
      version: _runningVersion,
      buildNumber: '1',
    );
  });

  late Future<bool> Function(Uri) launch;
  late List<Uri> launched;

  setUp(() {
    launch = launchReleasePage;
    launched = [];
    launchReleasePage = (uri) async {
      launched.add(uri);
      return true;
    };
  });

  tearDown(() => launchReleasePage = launch);

  hostWidgets('renders the grouped notes carried by the release', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    _find(_bodyWith(_payload));
    final shown = checkUpdate(container);
    await tester.pumpAndSettle();

    expect(find.textContaining('v0.8.96'), findsOneWidget);
    expect(find.textContaining('Re-import backups'), findsOneWidget);
    expect(find.textContaining('Override scripts'), findsOneWidget);
    expect(find.textContaining('Breaking changes'), findsOneWidget);

    await tapCancel(tester);
    await shown;
  });

  hostWidgets('localizes the group titles but not the entries', (tester) async {
    final container = await pumpApp(tester, locale: const Locale('zh', 'CN'));
    _find(_bodyWith(_payload));
    final shown = checkUpdate(container);
    await tester.pumpAndSettle();

    // Entry copy comes from the release payload and is English only; the group
    // headings still follow the app locale.
    expect(find.textContaining('新功能'), findsOneWidget);
    expect(find.textContaining('Override scripts'), findsOneWidget);

    await tapCancel(tester);
    await shown;
  });

  hostWidgets('falls back to the bullets of a release without a payload', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    _find(_bulletsOnly);
    final shown = checkUpdate(container);
    await tester.pumpAndSettle();

    expect(find.textContaining('- Override scripts'), findsOneWidget);

    await tapCancel(tester);
    await shown;
  });

  hostWidgets('stops reminding when an automatic check is dismissed', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    _find(_bodyWith(_payload));
    final shown = checkUpdate(container);
    await tester.pumpAndSettle();
    await tapCancel(tester);
    await shown;

    expect(container.read(appSettingProvider).autoCheckUpdate, isFalse);
  });

  hostWidgets('on a remote, the automatic prompt opens on its confirm action', (
    tester,
  ) async {
    // English labels stack in the test font, which puts confirm first anyway.
    final container = await pumpApp(
      tester,
      locale: const Locale('zh', 'CN'),
      remote: true,
    );
    widgetStore.run.showUpdate({'installable': false});
    _find(_bulletsOnly);
    final shown = checkUpdate(container);
    await tester.pumpAndSettle();

    expect(focusedButtonLabel(), currentAppLocalizations.goDownload);

    await tapCancel(tester);
    await shown;
  });

  group('the update check', () {
    const title = 'New version found';
    const noLongerRemind = "Don't remind me again";

    hostWidgets('serves checks that overlap with one request and one prompt', (
      tester,
    ) async {
      final container = await pumpApp(tester);
      final gate = Completer<void>();
      _find(_bulletsOnly, gate: gate.future);

      final automatic = checkUpdate(container);
      final manual = checkUpdate(container, user: true);
      gate.complete();
      await tester.pumpAndSettle();

      expect(await manual, UpdateCheckOutcome.settled);
      expect(
        await checkUpdate(container, user: true),
        UpdateCheckOutcome.settled,
      );
      expect(_asked('app_update.check'), [
        {'installed': 'v$_runningVersion'},
      ]);
      expect(find.text(title), findsOneWidget);
      expect(find.text(noLongerRemind), findsNothing);

      await tapCancel(tester);
      expect(await automatic, UpdateCheckOutcome.settled);
      expect(container.read(appSettingProvider).autoCheckUpdate, isTrue);
    });

    hostWidgets('prompts again for a check made after the prompt closed', (
      tester,
    ) async {
      final container = await pumpApp(tester);
      _find(_bulletsOnly);

      for (var round = 0; round < 2; round++) {
        final shown = checkUpdate(container, user: true);
        await tester.pumpAndSettle();
        expect(find.text(title), findsOneWidget);
        await tapCancel(tester);
        await shown;
      }
    });

    hostWidgets('asks nothing when automatic checks are off', (tester) async {
      final container = await pumpApp(tester);
      container
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(autoCheckUpdate: false));
      _find(_bulletsOnly);

      expect(await checkUpdate(container), UpdateCheckOutcome.settled);
      await tester.pumpAndSettle();

      expect(_asked('app_update.check'), isEmpty);
      expect(find.text(title), findsNothing);
    });

    for (final download in <JsonMap>[
      {'state': 'downloading', 'tag': 'v0.8.96', 'received': 0, 'total': null},
      {'state': 'ready', 'tag': 'v0.8.96'},
    ]) {
      hostWidgets('shows a person the one that is ${download['state']}', (
        tester,
      ) async {
        final container = await pumpApp(tester);
        widgetStore.run.showUpdate(download);
        await tester.pump();

        expect(
          await checkUpdate(container, user: true),
          UpdateCheckOutcome.downloading,
        );
        expect(await checkUpdate(container), UpdateCheckOutcome.settled);
        expect(_asked('app_update.check'), isEmpty);
      });
    }

    hostWidgets('tells a person that the build is current', (tester) async {
      final container = await pumpApp(tester);
      widgetStore.run.answers['app_update.check'] = (_) => {'found': 'nothing'};

      final shown = checkUpdate(container, user: true);
      await tester.pumpAndSettle();

      expect(find.text('Check for updates'), findsOneWidget);
      expect(find.text('The app is already up to date'), findsOneWidget);

      await tapCancel(tester);
      await shown;
      expect(container.read(appSettingProvider).autoCheckUpdate, isTrue);
    });

    hostWidgets('tells of a failure only a person who asked', (tester) async {
      final container = await pumpApp(tester);
      var gate = Completer<void>();
      widgetStore.run.answers['app_update.check'] = (_) async {
        await gate.future;
        throw const CoreMethodException(
          code: 'request_timeout',
          message: 'offline',
        );
      };

      final automatic = checkUpdate(container);
      gate.complete();
      await tester.pumpAndSettle();
      expect(await automatic, UpdateCheckOutcome.settled);
      expect(find.text('Check for updates'), findsNothing);

      gate = Completer<void>();
      final joined = checkUpdate(container);
      unawaited(checkUpdate(container, user: true));
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Check for updates'), findsOneWidget);
      await tapCancel(tester);
      await joined;
    });
  });

  group('a build that updates itself', () {
    const failed = 'Update failed';
    const ready = {'state': 'ready', 'tag': 'v0.8.96'};
    final page = Uri.https('github.com', '/$repository/releases/tag/v0.8.96');

    JsonMap failure(String reason) => {
      'failure': {
        'tag': 'v0.8.96',
        'error': {
          'code': -32000,
          'message': reason,
          'data': {'kind': 'rejected', 'reason': reason},
        },
      },
    };

    Future<ProviderContainer> follow(
      WidgetTester tester, {
      Locale? locale,
      bool remote = false,
    }) async {
      final container = await pumpApp(tester, locale: locale, remote: remote);
      widgetStore.run.answers['app_update.dismiss'] = (_) {
        widgetStore.run.showUpdate({});
        return null;
      };
      container.read(updateActionProvider.notifier).follow();
      return container;
    }

    hostWidgets('downloads the release it found', (tester) async {
      final container = await follow(tester);
      widgetStore.run
        ..showUpdate({})
        ..answers['app_update.download'] = (_) => null;
      _find(_bulletsOnly);
      final shown = checkUpdate(container, user: true);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Update'));
      await tester.pump();
      await shown;

      expect(_asked('app_update.download'), [
        {'tag': 'v0.8.96'},
      ]);
      expect(launched, isEmpty);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    hostWidgets('a download the host refuses offers the release page', (
      tester,
    ) async {
      final container = await follow(tester);
      widgetStore.run.answers['app_update.download'] = (_) =>
          throw const CoreMethodException(code: 'internal', message: 'gone');
      _find(_bulletsOnly);
      unawaited(container.read(updateActionProvider.notifier).testDownload());
      await tester.pumpAndSettle();

      expect(find.text(failed), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Download'));
      await tester.pumpAndSettle(const Duration(seconds: 5));
      expect(launched, [page]);
    });

    hostWidgets('tells once why an update failed', (tester) async {
      await follow(tester);
      widgetStore.run.showUpdate(failure('update_not_verified'));
      await tester.pumpAndSettle();

      expect(find.text(failed), findsOneWidget);
      expect(
        find.text(currentAppLocalizations.updateNotVerified),
        findsOneWidget,
      );
      expect(_asked('app_update.dismiss'), isEmpty);
      await tapCancel(tester);
      expect(_asked('app_update.dismiss'), hasLength(1));
      expect(find.text(failed), findsNothing);
      expect(launched, isEmpty);
    });

    hostWidgets('opens the release page for a file the release lacks', (
      tester,
    ) async {
      await follow(tester);
      widgetStore.run.showUpdate(failure('update_file_missing'));
      await tester.pump();
      await tester.pump();

      expect(launched, [page]);
      expect(find.text(failed), findsNothing);
      expect(
        find.text(currentAppLocalizations.updateFileMissing),
        findsOneWidget,
      );
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    group('installing', () {
      const permission = 'Permission needed';
      const channel =
          'dev.flutter.pigeon.system.PermissionsApi.openInstallSettings';
      late bool settingsOpen;
      late int opened;

      setUp(() {
        settingsOpen = true;
        opened = 0;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMessageHandler(channel, (_) async {
              opened++;
              return PermissionsApi.pigeonChannelCodec.encodeMessage([
                settingsOpen,
              ]);
            });
      });

      tearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMessageHandler(channel, null),
      );

      Future<ProviderContainer> install(
        WidgetTester tester,
        FutureOr<Object?> Function(JsonMap params) answer, {
        Locale? locale,
        bool remote = false,
      }) async {
        final container = await follow(tester, locale: locale, remote: remote);
        widgetStore.run
          ..showUpdate(ready)
          ..answers['app_update.install'] = answer;
        await tester.pumpAndSettle(const Duration(seconds: 5));
        unawaited(container.read(updateActionProvider.notifier).install());
        await tester.pumpAndSettle();
        return container;
      }

      hostWidgets('asks for the permission and opens the settings', (
        tester,
      ) async {
        final container = await install(tester, (_) => 'needs_permission');
        unawaited(container.read(updateActionProvider.notifier).install());
        await tester.pumpAndSettle();
        expect(find.text(permission), findsOneWidget);
        expect(opened, 0);

        await tester.tap(find.widgetWithText(TextButton, 'Open settings'));
        await tester.pumpAndSettle();
        expect(opened, 1);
        expect(find.text(failed), findsNothing);
        expect(
          container.read(appUpdateStateProvider),
          isA<AppUpdateStateReady>(),
        );
      });

      hostWidgets('a declined permission changes nothing', (tester) async {
        final container = await install(tester, (_) => 'needs_permission');
        await tapCancel(tester);
        expect(opened, 0);
        expect(find.text(failed), findsNothing);
        expect(
          container.read(appUpdateStateProvider),
          isA<AppUpdateStateReady>(),
        );
      });

      hostWidgets('on a remote, both prompts open on their confirm action', (
        tester,
      ) async {
        settingsOpen = false;
        await install(
          tester,
          (_) => 'needs_permission',
          locale: const Locale('zh', 'CN'),
          remote: true,
        );
        final l = currentAppLocalizations;
        expect(focusedButtonLabel(), l.openSettings);

        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();

        expect(opened, 1);
        expect(find.text(l.updateFailed), findsOneWidget);
        expect(focusedButtonLabel(), l.goDownload);
        await tapCancel(tester);
      });

      hostWidgets('says so where it was not started, however late', (
        tester,
      ) async {
        final answer = Completer<Object?>();
        await install(tester, (_) => answer.future);
        await tester.pump(const Duration(minutes: 30));
        expect(find.text(failed), findsNothing);

        answer.complete('not_started');
        await tester.pumpAndSettle();
        expect(find.text(failed), findsOneWidget);
        await tapCancel(tester);
      });

      for (final (name, answer) in <(String, Object? Function(JsonMap))>[
        ('one the user stopped', (_) => 'stopped'),
        ('one the topic tells of', (_) => 'settled'),
        (
          'a second one',
          (_) => throw const CoreMethodException(
            code: 'conflict',
            message: 'the update is being installed',
          ),
        ),
      ]) {
        hostWidgets('says nothing of $name', (tester) async {
          await install(tester, answer);
          expect(_asked('app_update.install'), hasLength(1));
          expect(find.text(failed), findsNothing);
        });
      }
    });
  });
}
