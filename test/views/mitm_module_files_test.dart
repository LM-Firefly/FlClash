import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/mitm_modules.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/dialog.dart';

import '../helpers/host.dart';
import '../helpers/module_reads.dart';
import '../helpers/test_app.dart';

const _failed = 'https://example.com/daily.js';
const _others = {
  'https://example.com/ads.js': 'ok',
  'https://example.com/more.js': 'missing',
};

void main() {
  late ProviderContainer container;
  late String state;

  Future<void> pump(WidgetTester tester) async {
    const size = Size(1000, 2000);
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    state = 'failed';
    final module = MitmModule(
      id: 1,
      name: 'Sample',
      url: 'https://example.com/sample.sgmodule',
      lastUpdateTime: DateTime(2026, 10, 24),
      order: 0,
    );
    await widgetStore.putModules([module]);
    container = ProviderContainer(
      overrides: [
        mitmModuleStatusProvider.overrideWith(
          (ref) async => {
            '1': MitmModuleStatus.fromJson({
              'name': '1',
              'inForce': true,
              'resources': [
                for (final MapEntry(key: url, value: state) in _others.entries)
                  {'url': url, 'state': state},
                {
                  'url': _failed,
                  'state': state,
                  'error': {'reason': 'timeout', 'detail': 'past its deadline'},
                },
              ],
            }),
          },
        ),
        mitmModuleContentProvider(1).overrideWithBuild(
          (ref, _) async => moduleDetails('#!name=Sample\n', moduleRead()),
        ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).update((_) => size);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: MitmModuleView(id: 1)),
      ),
    );
    await tester.pumpAndSettle();
  }

  hostWidgets('only a failed file is retried, alone and once agreed to', (
    tester,
  ) async {
    await pump(tester);
    final l10n = currentAppLocalizations;
    Future<void> answer(String button) async {
      await tester.tap(find.text(_failed).hitTestable());
      await tester.pumpAndSettle();
      for (final text in [
        _failed,
        l10n.mitmFetchTimeout,
        'past its deadline',
      ]) {
        final shown = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining(text),
        );
        expect(shown, findsOne, reason: text);
      }
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
    }

    const asked = {'module': 1, 'url': _failed};
    await answer(l10n.cancel);
    expect(widgetStore.given('resources.refetch'), isEmpty);
    await answer(l10n.retry);
    expect(widgetStore.given('resources.refetch'), [asked]);

    await tester.tap(find.text(l10n.mitmAllFiles));
    await tester.pumpAndSettle();
    for (final url in _others.keys) {
      await tester.tap(find.text(url).hitTestable());
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing, reason: url);
    }
    await answer(l10n.retry);
    expect(widgetStore.given('resources.refetch'), [asked, asked]);
  });

  hostWidgets('a file being retried stays on the page and opens nothing', (
    tester,
  ) async {
    await pump(tester);
    state = 'fetching';
    container.invalidate(mitmModuleStatusProvider);
    // The indicator of the row never settles.
    Future<void> frames() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await frames();
    final fetching = find.text(currentAppLocalizations.mitmResourceFetching);
    expect(fetching, findsNWidgets(2), reason: 'its row and the one to all');
    await tester.tap(find.text(_failed));
    await frames();
    expect(find.byType(AlertDialog), findsNothing);
  });
}
