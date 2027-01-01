import 'package:fl_clash/common/app_ports.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/manager/desktop_manager.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/host.dart';

class _Window extends Mock implements WindowPort {}

class _SystemAction extends SystemAction {
  final done = <String>[];

  @override
  Future<void> updateVisible() async => done.add('toggle');

  @override
  Future<void> handleExit([bool needSave = true]) async => done.add('exit');
}

void main() {
  hostWidgets('does what the tray and the hotkeys leave to the app', (
    tester,
  ) async {
    final (system, window) = (_SystemAction(), _Window());
    when(window.show).thenAnswer((_) async => system.done.add('show'));
    windowPort = window;
    addTearDown(() => windowPort = null);
    final container = ProviderContainer(
      overrides: [
        systemActionProvider.overrideWith(() => system),
        loadedLocaleProvider.overrideWithValue(const Locale('zh', 'CN')),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const DesktopManager(child: SizedBox.shrink()),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      widgetStore.channel.calls,
      contains(
        isA<(String, Object?)>()
            .having((call) => call.$1, 'method', 'ui.language')
            .having((call) => call.$2, 'params', {'language': 'zh-CN'}),
      ),
    );

    for (final (request, expected) in [
      ('show_window', ['show']),
      ('toggle_window', ['toggle']),
      ('show_proxies', ['show']),
      ('exit', ['exit']),
    ]) {
      system.done.clear();
      widgetStore.run.askWindow(request);
      await tester.pumpAndSettle();
      expect(system.done, expected, reason: request);
    }
    expect(container.read(currentPageLabelProvider), PageLabel.proxies);
  });
}
