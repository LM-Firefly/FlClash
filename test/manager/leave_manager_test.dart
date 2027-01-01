import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/host/window_requests.dart';
import 'package:fl_clash/manager/leave_manager.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../helpers/host.dart';
import '../helpers/test_app.dart';

class _Window extends Mock implements WindowPort {}

const _halfMinute = Duration(seconds: 30);

final class _Desk {
  final WidgetTester tester;
  final shown = ValueNotifier(true);
  final _window = _Window();
  final container = ProviderContainer();
  int ended = 0;

  _Desk(this.tester) {
    when(_window.forceExit).thenAnswer((_) => ended++);
    windowPort = _window;
    globalState.container = container;
    container.read(initProvider.notifier).value = true;
    addTearDown(() => windowPort = null);
    addTearDown(container.dispose);
  }

  Future<void> open({bool stays = false}) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          wrapInProviderScope: false,
          child: LeaveManager(
            shown: shown,
            stays: stays,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<int> endedAfter(Duration time) async {
    ended = 0;
    await tester.pump(time);
    await tester.pump();
    return ended;
  }

  List<String> get asked => [
    for (final (method, _) in widgetStore.channel.calls)
      if (method.startsWith('ui.') && method != 'ui.shown') method,
  ];
}

void main() {
  hostWidgets('the app ends once its window was hidden for a while', (
    tester,
  ) async {
    final desk = _Desk(tester);
    await desk.open();
    expect(await desk.endedAfter(_halfMinute * 4), 0);

    desk.shown.value = false;
    expect(await desk.endedAfter(_halfMinute ~/ 2), 0);
    desk.shown.value = true;
    expect(await desk.endedAfter(_halfMinute * 2), 0);

    desk.container
        .read(currentPageLabelProvider.notifier)
        .toPage(PageLabel.tools);
    desk.shown.value = false;
    expect(await desk.endedAfter(_halfMinute), 1);
    final (_, page) = widgetStore.channel.calls.lastWhere(
      (call) => call.$1 == 'ui.keep',
    );
    expect(page, {'page': 'tools', 'scrolls': isEmpty});
  });

  for (final step in ['settings.flush', 'ui.keep']) {
    hostWidgets('a window shown again during $step stays', (tester) async {
      final desk = _Desk(tester);
      await desk.open();
      desk.shown.value = false;
      final answered = Completer<void>();
      widgetStore.run.answers[step] = (_) => answered.future.then((_) => null);
      expect(await desk.endedAfter(_halfMinute), 0);
      desk.shown.value = true;
      answered.complete();
      expect(await desk.endedAfter(_halfMinute * 2), 0);
      expect(desk.asked, step == 'ui.keep' ? ['ui.keep', 'ui.stay'] : isEmpty);
    });
  }

  hostWidgets('one the host does not let go tries again later', (tester) async {
    final desk = _Desk(tester);
    await desk.open();
    desk.shown.value = false;
    widgetStore.run.answers['ui.keep'] = (_) =>
        throw const CoreMethodException(code: 'conflict', message: 'wanted');
    expect(await desk.endedAfter(_halfMinute), 0);
    widgetStore.run.answers.remove('ui.keep');
    expect(await desk.endedAfter(_halfMinute ~/ 2), 0);
    expect(await desk.endedAfter(_halfMinute), 1);
  });

  hostWidgets('the app stays until an update offered is answered', (
    tester,
  ) async {
    final desk = _Desk(tester);
    await desk.open();
    globalState.packageInfo = PackageInfo(
      appName: 'FlClash',
      packageName: 'com.follow.clash',
      version: '0.8.95',
      buildNumber: '1',
    );
    widgetStore.run.answers['app_update.check'] = (_) => {
      'found': 'release',
      'tag': 'v99.0.0',
      'notes': null,
    };
    unawaited(desk.container.read(updateActionProvider.notifier).checkUpdate());
    await tester.pumpAndSettle();
    desk.shown.value = false;
    expect(await desk.endedAfter(_halfMinute * 3), 0);
    globalState.navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(await desk.endedAfter(_halfMinute), 1);
  });

  late Completer<void> running;
  final busy = <String, (void Function(_Desk), FutureOr<void> Function())>{
    'a form': (
      (_) => unawaited(
        globalState.navigatorKey.currentState!.push(
          HostPageRoute<void>(
            builder: (_) =>
                FormPage(title: 'Form', onSave: () {}, children: const []),
          ),
        ),
      ),
      () => globalState.navigatorKey.currentState!.pop(),
    ),
    'an input dialog': (
      (_) => unawaited(
        dialogs.showCommonDialog<String>(
          child: const InputDialog(title: 'Name', value: ''),
        ),
      ),
      () => globalState.navigatorKey.currentState!.pop(),
    ),
    'work with a loading state': (
      (_) => unawaited(
        globalState.loadingRun(
          () => (running = Completer()).future,
          tag: LoadingTag.profiles,
        ),
      ),
      () => running.complete(),
    ),
  };
  for (final MapEntry(key: what, value: (begin, end)) in busy.entries) {
    hostWidgets('the app stays for $what', (tester) async {
      final desk = _Desk(tester);
      await desk.open();
      begin(desk);
      await tester.pumpAndSettle();
      desk.shown.value = false;
      expect(await desk.endedAfter(_halfMinute * 3), 0);
      await end();
      await tester.pumpAndSettle();
      expect(await desk.endedAfter(_halfMinute), 1);
    });
  }

  hostWidgets('a message left open does not keep the app', (tester) async {
    final desk = _Desk(tester);
    await desk.open();
    unawaited(dialogs.showAlert(message: const TextSpan(text: 'Done')));
    await tester.pumpAndSettle();
    desk.shown.value = false;
    expect(await desk.endedAfter(_halfMinute), 1);
  });

  hostWidgets('an app whose programs go with it stays', (tester) async {
    final desk = _Desk(tester);
    await desk.open(stays: true);
    desk.shown.value = false;
    expect(await desk.endedAfter(_halfMinute * 3), 0);

    expect(isUnpackedImage('/tmp/appimage_extracted_1f/FlClash'), isTrue);
    expect(isUnpackedImage('/tmp/.mount_FlClasX/FlClash'), isFalse);
  });

  testWidgets('the next app opens a page where the last one left it', (
    tester,
  ) async {
    Future<double> offsetOf(KeptScrolls scrolls, {double? scrollTo}) async {
      final controller = ScrollController();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        TestApp(
          child: PageStorage(
            bucket: scrolls,
            child: ListView.builder(
              key: const PageStorageKey<String>('tools'),
              controller: controller,
              itemCount: 100,
              itemExtent: 50,
              itemBuilder: (_, index) => Text('$index'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (scrollTo != null) {
        await tester.drag(find.byType(ListView), Offset(0, -scrollTo));
        await tester.pumpAndSettle();
      }
      return controller.offset;
    }

    final last = KeptScrolls();
    final offset = await offsetOf(last, scrollTo: 700);
    expect(offset, greaterThan(0));
    final page = LeftPage(PageLabel.tools, last.offsets).toJson();
    final left = Left.fromJson({
      'page': page,
      'asked': null,
      'untold': null,
      'first': false,
    });
    expect(left.label, PageLabel.tools);
    final next = KeptScrolls()..offsets.addAll(left.shown!.scrolls);
    expect(await offsetOf(next), offset);
  });

  test('the proxies asked for in the tray go before the page left', () {
    final left = Left.fromJson({
      'page': const LeftPage(PageLabel.tools, {}).toJson(),
      'asked': {'do': 'show_proxies'},
      'untold': 3,
      'first': false,
    });
    expect((left.label, left.untold), (PageLabel.proxies, 3));
  });
}
