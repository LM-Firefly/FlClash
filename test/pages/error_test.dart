import 'dart:convert';
import 'dart:io';

import 'package:bridge/bridge.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/core/tunnel/host.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/main.dart';
import 'package:fl_clash/pages/error.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import '../helpers/test_app.dart';

final _stack = StackTrace.fromString('#0 boot (package:fl_clash/main.dart:1)');

Widget _screen({
  Object? error,
  ThemeData? theme,
  bool? resetKeepsProfiles,
  AsyncCallback? onResetSettings,
  AsyncCallback? onClearData,
  AsyncCallback? onExit,
}) {
  return HostApp(
    theme: theme,
    home: InitErrorScreen(
      error: error ?? StateError('boot failed'),
      stack: _stack,
      resetKeepsProfiles: resetKeepsProfiles,
      onResetSettings: onResetSettings ?? () async {},
      onClearData: onClearData ?? () async {},
      onExit: onExit ?? () async {},
    ),
  );
}

void main() {
  testWidgets('shows the error and its stack trace', (tester) async {
    await tester.pumpWidget(_screen());
    await tester.pump();

    expect(find.text('Startup failed'), findsOneWidget);
    expect(find.text('Error details'), findsOneWidget);
    expect(find.text('Stack trace'), findsOneWidget);
    expect(
      find.text(StateError('boot failed').toString()),
      findsOneWidget,
      reason: 'the raw error must stay readable when nothing else works',
    );
    expect(find.text(_stack.toString()), findsOneWidget);
  });

  testWidgets('a portable copy that cannot start says why and clears nothing', (
    tester,
  ) async {
    const error = HostFailure(
      fault: HostFault.notWritable,
      reason: 'F: denied',
    );
    await tester.pumpWidget(_screen(error: error));
    await tester.pump();

    expect(find.textContaining("can't write"), findsOneWidget);
    expect(find.textContaining('F: denied'), findsOneWidget);
    expect(find.text('Clear data'), findsNothing);
  });

  testWidgets('an app signed without its group says how to sign it', (
    tester,
  ) async {
    await tester.pumpWidget(_screen(error: const NoSharedDirectoryException()));
    await tester.pump();

    expect(find.textContaining('provisioning profiles'), findsOneWidget);
    expect(find.text('Clear data'), findsNothing);
  });

  testWidgets('a disk that takes nothing is no reason to clear the data', (
    tester,
  ) async {
    final sample = File('services/host/tests/wire/unavailable.json');
    final told = json.decode(sample.readAsStringSync()) as Map;
    for (final (target, offers) in [('disk', false), ('storage', true)]) {
      final error = CoreMethodException.fromError({
        'message': 'database: disk full',
        'data': told[target],
      });
      await tester.pumpWidget(_screen(error: error));
      await tester.pump();

      expect(
        find.text('Clear data'),
        offers ? findsOneWidget : findsNothing,
        reason: target,
      );
    }
  });

  testWidgets(
    'settings that an erase could not clear are told with a way out',
    (tester) async {
      final sample = File('services/host/tests/wire/unavailable.json');
      final told = json.decode(sample.readAsStringSync()) as Map;
      final error = CoreMethodException.fromError({
        'message': '~/settings.plist: denied',
        'data': told['erase'],
      });
      await tester.pumpWidget(_screen(error: error));
      await tester.pump();

      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(
        find.text(l10n.settingsNotCleared('~/settings.plist: denied')),
        findsOneWidget,
      );
    },
  );

  testWidgets('originals not put back are named and kept', (tester) async {
    const kept = '/data/a ← /data/temp/replaced/a';
    final error = CoreMethodException.fromError({
      'message': 'disk full\nNot put back:\n$kept',
      'data': {'kind': 'rejected', 'reason': 'not_put_back'},
    });
    await tester.pumpWidget(_screen(error: error));
    await tester.pump();

    expect(find.textContaining(kept), findsWidgets);
    expect(find.text('Clear data'), findsNothing);
  });

  testWidgets('a long copy says what it does and can be left', (tester) async {
    var exits = 0;
    await tester.pumpWidget(CopyingApp(onExit: () => exits++));
    await tester.pump();

    expect(find.textContaining('portable folder'), findsOneWidget);
    await tester.tap(find.text('Exit'));
    expect(exits, 1);
  });

  testWidgets('renders in both brightness modes', (tester) async {
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        _screen(theme: ThemeData(brightness: brightness)),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byType(InitErrorScreen), findsOneWidget);
    }
  });

  testWidgets('the app shell follows the system locale', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    await tester.pumpWidget(
      InitErrorApp(
        error: StateError('boot failed'),
        stack: _stack,
        resetKeepsProfiles: null,
        onResetSettings: () async {},
        onClearData: () async {},
        onExit: () async {},
      ),
    );
    await tester.pump();

    expect(find.text('启动失败'), findsOneWidget);
  });

  testWidgets('copies the error and stack trace to the clipboard', (
    tester,
  ) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.pumpWidget(_screen());
    await tester.pump();
    await tester.tap(find.text('Copy'));
    await tester.pump();

    expect(copied, hasLength(1));
    expect(copied.single, contains('boot failed'));
    expect(copied.single, contains(_stack.toString()));
    expect(find.text('Copied successfully'), findsOneWidget);
  });

  testWidgets('exit leaves through the exit callback', (tester) async {
    var exits = 0;
    await tester.pumpWidget(_screen(onExit: () async => exits++));
    await tester.pump();

    await tester.tap(find.text('Exit'));
    await tester.pump();

    expect(exits, 1);
  });

  for (final (button, calls) in [
    ('Confirm', ['reset', 'exit']),
    ('Cancel', ['exit']),
  ]) {
    testWidgets('damaged settings ask before anything else: $button', (
      tester,
    ) async {
      final made = <String>[];
      await tester.pumpWidget(
        _screen(
          resetKeepsProfiles: true,
          onResetSettings: () async => made.add('reset'),
          onClearData: () async => made.add('clear'),
          onExit: () async => made.add('exit'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('rules and scripts are kept', findRichText: true),
        findsOneWidget,
      );
      expect(made, isEmpty);

      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(made, calls);
    });
  }

  testWidgets('damaged settings that hold the profiles say so', (tester) async {
    await tester.pumpWidget(_screen(resetKeepsProfiles: false));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('all of them and the profiles', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('a failed reset stays on the screen and says why', (
    tester,
  ) async {
    var exits = 0;
    await tester.pumpWidget(
      _screen(
        resetKeepsProfiles: true,
        onResetSettings: () async => throw const FileSystemException('locked'),
        onExit: () async => exits++,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.textContaining("Couldn't reset the settings"), findsOneWidget);
    expect(exits, 0);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('clear data asks first, then clears and exits', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(
      _screen(
        onClearData: () async => calls.add('clear'),
        onExit: () async => calls.add('exit'),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Clear data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);

    await tester.tap(find.text('Clear data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(calls, [
      'clear',
      'exit',
    ], reason: 'the cleared data is only reread on the next launch');
  });

  testWidgets('a held Escape does not dismiss a clear data confirmation '
      'opened under it', (tester) async {
    await tester.pumpWidget(
      guardedRoot(
        InitErrorApp(
          error: StateError('boot failed'),
          stack: _stack,
          resetKeepsProfiles: null,
          onResetSettings: () async {},
          onClearData: () async {},
          onExit: () async {},
        ),
      ),
    );
    await tester.pump();
    const escape = LogicalKeyboardKey.escape;

    await tester.tap(find.text('Clear data'));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(escape);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    await tester.tap(find.text('Clear data'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyRepeatEvent(escape);
      await tester.pumpAndSettle();
    }
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.sendKeyUpEvent(escape);
    await tester.sendKeyEvent(escape);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('a failed clear stays on the screen and says why', (
    tester,
  ) async {
    var exits = 0;
    await tester.pumpWidget(
      _screen(
        onClearData: () async => throw const FileSystemException('locked'),
        onExit: () async => exits++,
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Clear data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(exits, 0);
    expect(find.textContaining("Couldn't clear the data"), findsOneWidget);
    final exitButton = tester.widget<FilledButton>(
      find.ancestor(of: find.text('Exit'), matching: find.byType(FilledButton)),
    );
    expect(exitButton.onPressed, isNotNull);
  });
}
