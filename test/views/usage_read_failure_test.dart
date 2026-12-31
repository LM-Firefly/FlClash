import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/generated/host_api.dart';
import 'package:fl_clash/models/usage.dart';
import 'package:fl_clash/models/usage_period.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/usage.dart';
import 'package:fl_clash/views/usage/usage.dart';
import 'package:fl_clash/views/usage/usage_all.dart';
import 'package:fl_clash/views/usage/usage_detail.dart';
import 'package:fl_clash/views/usage/usage_summary.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';
import '../helpers/host.dart';
import '../helpers/pump_until.dart';
import '../helpers/test_app.dart';

const _unreadable = CoreMethodException(
  code: 'internal',
  message: 'unreadable',
  details: {'kind': 'unavailable', 'target': 'storage'},
);

String get _storageFailed =>
    currentAppLocalizations.storageFailed('unreadable');

bool _shows(Finder finder) => finder.evaluate().isNotEmpty;

class _IdleUsageAction extends UsageAction {
  @override
  Future<void> collect() async {}
}

void main() {
  useTemporaryAppPaths();

  hostWidgets('a period that cannot be read says so and is read again on '
      'retry', (tester) async {
    var fails = true;
    await tester.pumpWidget(
      TestApp(
        overrides: [
          packageIconSourceProvider.overrideWithValue(null),
          usageActionProvider.overrideWith(_IdleUsageAction.new),
          usageBarsProvider.overrideWith(
            (_, range) => Stream.value(
              List.filled(range.barCount, const UsageSum(proxyDown: 1024)),
            ),
          ),
          usageTopProvider.overrideWith(
            (_, _) => fails
                ? Stream.error(StateError('unreadable'))
                : Stream.value((rows: const <UsageRank>[], count: 0)),
          ),
        ],
        child: const UsageView(),
      ),
    );
    final failed = find.text(currentAppLocalizations.readFailed);
    await pumpUntil(tester, () => _shows(failed));
    expect(find.byType(UsageSummary), findsNothing);

    fails = false;
    await tester.tap(find.text(currentAppLocalizations.retry));
    await pumpUntil(tester, () => _shows(find.byType(UsageSummary)));
    expect(failed, findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  hostWidgets('a detail that cannot be read says so', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final noon = DateTime(now.year, now.month, now.day, 12);
    await widgetStore.putUsage([
      UsageSample(
        slot: noon.toUtc(),
        app: 'browser',
        domain: 'browser.example',
        host: 'a.browser.example',
        node: 'HK',
        direct: false,
        up: 1024,
        down: 1024,
      ),
    ]);

    await tester.pumpWidget(
      TestApp(
        overrides: [packageIconSourceProvider.overrideWithValue(null)],
        child: const UsageView(),
      ),
    );
    await pumpUntil(tester, () => _shows(find.text('browser')));
    widgetStore.run.answers['usage.days'] = (_) => throw _unreadable;
    await tester.tap(find.text('browser'));
    final sheet = find.byType(UsageDetailSheet);
    await pumpUntil(
      tester,
      () => _shows(find.descendant(of: sheet, matching: find.text('Error'))),
    );

    expect(
      find.descendant(of: sheet, matching: find.text('Error')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text(_storageFailed)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('browser.example')),
      findsNothing,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  hostWidgets('a list of all names that cannot be read says so', (
    tester,
  ) async {
    widgetStore.run.answers['usage.ranking'] = (_) => throw _unreadable;
    final day = usageDay(DateTime.now());
    await tester.pumpWidget(
      TestApp(
        overrides: [packageIconSourceProvider.overrideWithValue(null)],
        child: UsageAllView(
          dimension: UsageDimension.app,
          scope: 'Today',
          range: UsageRange(UsagePeriod.day, 0, DateTime.now()),
          from: day,
          to: day,
        ),
      ),
    );
    await pumpUntil(tester, () => _shows(find.text('Error')));
    expect(find.text(_storageFailed), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
