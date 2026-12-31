import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/usage.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/cli_and_ai.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';

const _path = '/usr/local/bin/flc';

JsonMap _found(String state, {String path = _path, bool unlisted = false}) => {
  'state': state,
  'path': path,
  'unlisted': unlisted,
};

void main() {
  late ProviderContainer container;

  Future<void> pump(WidgetTester tester, JsonMap found) async {
    tester.view
      ..physicalSize = const Size(800, 1200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    widgetStore.run.answers['cli.check'] = (_) => found;
    container = ProviderContainer(
      overrides: [
        appSettingProvider.overrideWithBuild((_, _) => const AppSettingProps()),
        mcpCallsProvider.overrideWith((_) => const Stream.empty()),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(800, 1200);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: HostScaffold(body: CliAndAiView())),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  void expectOnly(List<String> shown, List<String> hidden) {
    for (final text in shown) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    for (final text in hidden) {
      expect(find.text(text), findsNothing, reason: text);
    }
  }

  hostWidgets('it is installed and removed once that is agreed to', (
    tester,
  ) async {
    widgetStore.run.answers['cli.install'] = (_) => _found('installed');
    widgetStore.run.answers['cli.remove'] = (_) => _found('absent');
    await pump(tester, _found('absent'));
    final l = currentAppLocalizations;
    await tap(tester, 'CLI');
    expectOnly([l.cliInstallTip(_path)], [l.cliAddToPath]);
    await tap(tester, l.cancel);
    expectOnly([l.notInstalled], [l.installed]);
    await tap(tester, 'CLI');
    await tap(tester, l.install);
    expectOnly([l.installed], [l.notInstalled, l.cliAddToPath]);
    await tap(tester, 'CLI');
    expectOnly([l.cliRemoveTip(_path)], [l.cliAddToPath]);
    await tap(tester, l.remove);
    expectOnly([l.notInstalled], [l.installed]);
  });

  hostWidgets('a failed install is told and can be tried again', (
    tester,
  ) async {
    widgetStore.run.answers['cli.install'] = (_) =>
        throw const CoreMethodException(code: 'cli_failed', message: 'denied');
    await pump(tester, _found('absent'));
    final l = currentAppLocalizations;
    await tap(tester, 'CLI');
    await tap(tester, l.install);
    expect(find.text('denied'), findsOneWidget);
    await tap(tester, l.confirm);
    await tap(tester, 'CLI');
    expectOnly([l.cliInstallTip(_path), l.install], [l.remove]);
  });

  hostWidgets('what the user cannot change offers nothing', (tester) async {
    await pump(tester, _found('packaged', path: '/usr/bin/flc'));
    final l = currentAppLocalizations;
    await tap(tester, 'CLI');
    expectOnly([l.cliPackaged('/usr/bin/flc')], [l.install, l.remove]);
    await tester.pumpWidget(const SizedBox.shrink());
    await pump(tester, _found('taken'));
    await tap(tester, 'CLI');
    expectOnly([l.cliNameTaken(_path)], [l.install, l.remove]);
  });

  hostWidgets('the line for PATH is given after the install and later', (
    tester,
  ) async {
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    widgetStore.run.answers['cli.install'] = (_) =>
        _found('installed', unlisted: true);
    await pump(tester, _found('absent'));
    final l = currentAppLocalizations;
    await tap(tester, 'CLI');
    await tap(tester, l.install);
    expectOnly([l.cliAddToPath], [l.remove]);
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.tooltip == l.copy,
      ),
    );
    await tester.pumpAndSettle();
    expect(copied, [r'export PATH="$HOME/.local/bin:$PATH"']);
    await tap(tester, l.confirm);
    await tap(tester, 'CLI');
    expectOnly([l.cliAddToPath, l.remove], []);
    await tester.pump(const Duration(seconds: 10));
  });

  hostWidgets('beside it a desktop has MCP, off until it is turned on', (
    tester,
  ) async {
    await pump(tester, _found('absent'));
    final l = currentAppLocalizations;
    expectOnly(['CLI', 'MCP', l.trustedSource], [l.token, l.mcpConnect]);
  });
}
