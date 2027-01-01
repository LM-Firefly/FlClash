import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/manager/core_manager.dart';
import 'package:fl_clash/manager/run_notices.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/run.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/core_mocks.dart';
import '../helpers/preferences.dart';
import '../helpers/record_host.dart';
import '../helpers/shown_run.dart';
import '../helpers/test_app.dart';

class _ToldNotices extends RunNotices {
  @override
  List<RunNotice> build() => const [];

  void tell(RunNotice notice) => state = [...state, notice];
}

void main() {
  setUpAll(() async {
    loadAppLocalizations(const Locale('en'));
    await mockPreferences();
  });

  testWidgets('a Core lost behind other windows has a banner in front, unless '
      'another runs by then', (tester) async {
    void turn(AppLifecycleState state) =>
        tester.binding.handleAppLifecycleStateChanged(state);
    addTearDown(() => turn(AppLifecycleState.resumed));
    turn(AppLifecycleState.resumed);
    RecordHost();
    final mocks = coreMocks();
    stubSilentFeeds(mocks.api);
    final told = _ToldNotices();
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        runStateProvider.overrideWith(ShownRun.new),
        runNoticesProvider.overrideWith(() => told),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: HostApp(
          navigatorKey: globalState.navigatorKey,
          builder: (context, child) {
            globalState.measure = Measure.of(context, 1);
            return BannerHost(stacked: false, topInset: 0, child: child!);
          },
          home: const CoreManager(child: SizedBox()),
        ),
      ),
    );
    for (final (id, core) in [
      (1, CoreStatus.connected),
      (2, CoreStatus.disconnected),
    ]) {
      final loss = RunNotice(
        id: id,
        kind: NoticeKind.coreLost,
        text: '',
        detail: const {'code': 'unexpected_disconnect'},
      );
      final banner = find.text(runNoticeMessage(loss)!);
      turn(AppLifecycleState.inactive);
      container.shownRun.showCore(CoreStatus.connecting);
      told.tell(loss);
      await tester.pump(const Duration(seconds: 1));
      expect(banner, findsNothing);
      container.shownRun.showCore(core);
      turn(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 1));
      final isBack = core == CoreStatus.connected;
      expect(banner, isBack ? findsNothing : findsOneWidget);
    }
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
