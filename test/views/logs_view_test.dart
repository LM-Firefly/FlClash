import 'dart:math';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/views.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/logs.dart';
import '../helpers/page_activity.dart';
import '../helpers/route_cover.dart';
import '../helpers/scrollbar.dart';
import '../helpers/switched_page.dart';
import '../helpers/test_app.dart';

void main() {
  const logCount = 200;

  late ProviderContainer container;

  List<Log> seedLogs() => List.generate(
    logCount,
    (i) => Log(
      payload: 'log $i',
      dateTime: DateTime(2024, 1, 1, 11, 50).add(Duration(seconds: i)),
    ),
  );

  Future<void> pumpLogsView(
    WidgetTester tester, {
    Size size = const Size(1400, 1000),
    Size? viewSize,
    ValueListenable<bool>? active,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    container = ProviderContainer();
    addTearDown(container.dispose);
    globalState.container = container;
    if (viewSize != null) {
      container.read(viewSizeProvider.notifier).value = viewSize;
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: active == null
              ? const LogsView()
              : keptPage(active, const LogsView()),
        ),
      ),
    );
    final notifier = container.read(logsProvider.notifier);
    for (final log in seedLogs()) {
      notifier.add(log);
    }
    await tester.pump(const Duration(milliseconds: 301));
    await tester.pumpAndSettle();
  }

  const hintKey = ValueKey('scrollbarHintPill');

  Finder hintFinder() => find.byKey(hintKey);

  testWidgets('holding the scrollbar thumb floats the time hint beside it', (
    tester,
  ) async {
    await pumpLogsView(tester, size: const Size(390, 844));
    expect(hintFinder(), findsNothing);

    final thumb = await revealScrollbarThumb(tester);
    final gesture = await tester.startGesture(thumb);
    await gesture.moveBy(const Offset(0, -1));
    await tester.pump();

    expect(hintFinder(), findsOneWidget);
    final label = tester.widget<Text>(
      find.descendant(of: find.byKey(hintKey), matching: find.byType(Text)),
    );
    expect(
      seedLogs().map((log) => log.dateTime.showFull),
      contains(label.data),
    );

    final scrollableRect = tester.getRect(find.byType(Scrollable).first);
    // A 48 dp minimum thumb at the newest end centers 24 below the bar's
    // foot, or the header's under it.
    final trackTop = max(
      tester.getRect(find.byType(AppBar)).bottom,
      scrollableRect.top,
    );
    expect(tester.getCenter(find.byKey(hintKey)).dy, closeTo(trackTop + 24, 6));

    await gesture.moveBy(const Offset(0, 2000));
    await tester.pump();
    // Nothing floats over the foot, so the pill follows the thumb all the
    // way down and rests centred on it, the thumb being the track's share of
    // the content, both less the part under the bar.
    final position = tester
        .widget<Scrollable>(find.byType(Scrollable).first)
        .controller!
        .position;
    final underBar = trackTop - scrollableRect.top;
    final thumbExtent = max(
      48.0,
      (scrollableRect.bottom - trackTop) *
          (position.viewportDimension - underBar) /
          (position.maxScrollExtent + position.viewportDimension - underBar),
    );
    expect(
      tester.getCenter(find.byKey(hintKey)).dy,
      closeTo(scrollableRect.bottom - thumbExtent / 2, 2),
    );

    await gesture.up();
    // The pill outlives the gesture briefly so letting go and grabbing again
    // does not blink it.
    await tester.pump(const Duration(milliseconds: 100));
    expect(hintFinder(), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(hintFinder(), findsNothing);
  });

  testWidgets('auto scroll-to-end on new logs keeps the hint hidden', (
    tester,
  ) async {
    await pumpLogsView(tester);
    expect(hintFinder(), findsNothing);

    container
        .read(logsProvider.notifier)
        .add(Log(payload: 'log new', dateTime: DateTime(2024, 1, 1, 12)));
    await tester.pump(const Duration(milliseconds: 301));
    await tester.pumpAndSettle();

    expect(hintFinder(), findsNothing);
  });

  testWidgets('the logs and their filters stand at the list margin', (
    tester,
  ) async {
    await pumpLogsView(tester, viewSize: const Size(1400, 1000));

    final margin = tester.element(find.byType(LogsView)).listInsets.margin;
    expect(margin, isNot(16));
    final view = tester.getRect(find.byType(LogsView));
    final row = tester.getRect(
      find
          .descendant(
            of: find.byType(LogItem).first,
            matching: find.byType(PressSurface),
          )
          .first,
    );
    expect(row.left - view.left, margin);
    expect(view.right - row.right, margin);
  });

  testWidgets('a wide window lays the logs out under column headings', (
    tester,
  ) async {
    await pumpLogsView(tester, viewSize: const Size(1400, 1000));

    expect(find.byType(TableColumnResizer), findsOneWidget);
    final heading = tester.getRect(find.text('Time'));
    final time = tester.getRect(find.text('11:53:19'));
    expect(time.left, closeTo(heading.left, 1));
  });

  testWidgets('a phone has no column headings', (tester) async {
    const phone = Size(390, 844);
    await pumpLogsView(tester, size: phone, viewSize: phone);

    expect(find.byType(TableColumnResizer), findsNothing);
    expect(find.text('11:53:19'), findsOneWidget);
  });

  testWidgets('a wide window narrows the logs to a level from its tab', (
    tester,
  ) async {
    await pumpLogsView(tester, viewSize: const Size(1400, 1000));
    container
        .read(logsProvider.notifier)
        .add(
          Log(
            logLevel: LogLevel.error,
            payload: 'broken',
            dateTime: DateTime(2024, 1, 1, 12, 1),
          ),
        );
    await tester.pump(const Duration(milliseconds: 301));
    await tester.pumpAndSettle();

    expect(find.text('All 201'), findsOneWidget);
    await tester.tap(find.text('error 1'));
    await tester.pumpAndSettle();

    expect(find.byType(LogItem), findsOneWidget);
    expect(find.text('broken'), findsOneWidget);
    final header = tester.getRect(find.byType(TableColumnResizer));
    final row = tester.getRect(find.byType(LogItem));
    expect(row.top - header.bottom, closeTo(2, 1));
  });

  testWidgets('a dragged column edge moves the rows without building them', (
    tester,
  ) async {
    await pumpLogsView(tester, viewSize: const Size(1400, 1000));
    final cells = find.descendant(
      of: find.byType(LogItem),
      matching: find.byType(LayoutId),
    );
    double contentStart() => tester.getTopLeft(cells.at(3)).dx;
    final before = contentStart();
    final resizer = find.byType(TableColumnResizer);
    void drag(double delta) =>
        tester.widget<TableColumnResizer>(resizer).onResize(2, delta);

    final rebuilds = await rebuildsDuring(() async {
      for (var i = 0; i < 5; i++) {
        drag(10);
        await tester.pump();
      }
    });
    expect(rebuilds[LogItem], isNull);
    expect(rebuilds[TableCells], isNull);
    expect(contentStart(), before + 50);

    tester.widget<TableColumnResizer>(resizer).onReset();
    await tester.pump();
    expect(contentStart(), before);
  });

  testWidgets('the menu sets the Core log level', (tester) async {
    await pumpLogsView(tester, size: const Size(390, 844));

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text(LogLevel.error.name), findsOneWidget);
    await tester.tap(find.text('Log level'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(LogLevel.debug.name).last);
    await tester.pumpAndSettle();

    expect(container.read(patchClashConfigProvider).logLevel, LogLevel.debug);
  });

  group('copying a log', () {
    String? copied;

    setUp(() {
      copied = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String?;
            }
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    testWidgets('a phone opens the details to select and copy a log', (
      tester,
    ) async {
      const phone = Size(390, 844);
      await pumpLogsView(tester, size: phone, viewSize: phone);

      expect(find.byType(LogItem), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(LogItem),
          matching: find.byType(SelectableText),
        ),
        findsNothing,
      );

      await tester.tap(find.text('log 199'));
      await tester.pumpAndSettle();

      final message = find.descendant(
        of: find.byType(Navigator),
        matching: find.widgetWithText(SelectableText, 'log 199'),
      );
      expect(message, findsOneWidget);
      expect(find.text('2024-01-01 11:53:19'), findsWidgets);

      await tester.tap(find.byTooltip('Copy'));
      await tester.pump();
      expect(copied, '2024-01-01 11:53:19 [info] log 199');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('a wide window opens the details in a side sheet', (
      tester,
    ) async {
      const wide = Size(1400, 1000);
      await pumpLogsView(tester, viewSize: wide);

      expect(
        find.descendant(
          of: find.byType(LogItem),
          matching: find.byType(SelectableText),
        ),
        findsNothing,
      );

      await tester.tap(find.text('log 199'));
      await tester.pumpAndSettle();

      final message = find.widgetWithText(SelectableText, 'log 199');
      expect(message, findsOneWidget);
      expect(tester.getRect(message).left, greaterThan(wide.width / 2));
      expect(
        tester
            .widgetList<LogItem>(find.byType(LogItem))
            .singleWhere((item) => item.log.payload == 'log 199')
            .selected,
        isTrue,
      );

      await tester.tap(find.byTooltip('Copy'));
      await tester.pump();
      expect(copied, '2024-01-01 11:53:19 [info] log 199');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });
  });

  group('LogFeed', () {
    final logs = seedLogs();

    LogFeed heldFeed() {
      final feed = LogFeed()
        ..offer(logs.sublist(0, 100))
        ..following = false
        ..offer(logs.sublist(10, 110));
      addTearDown(feed.dispose);
      return feed;
    }

    test('keeps trimmed logs while not following', () {
      expect(heldFeed().items, logs.sublist(0, 110));
    });

    test('takes the logs as they are once it follows again', () {
      final feed = heldFeed()
        ..following = true
        ..offer(logs.sublist(20, 120));
      expect(feed.items, logs.sublist(20, 120));
    });
  });

  testWidgets('a full list builds only the log added', (tester) async {
    await pumpLogsView(tester);
    final notifier = container.read(logsProvider.notifier);
    for (var i = logCount; i < maxLogsLength; i++) {
      notifier.add(Log(payload: 'log $i', dateTime: DateTime(2024, 1, 1, 12)));
    }
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    var built = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is LogItem) {
        built++;
      }
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    notifier.add(Log(payload: 'new', dateTime: DateTime(2024, 1, 1, 12)));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    debugOnRebuildDirtyWidget = null;

    expect(built, 1);
  });

  testWidgets('a page off screen leaves the logs until it shows again', (
    tester,
  ) async {
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    await pumpLogsView(tester, active: active);
    active.value = false;
    await tester.pump();

    container
        .read(logsProvider.notifier)
        .add(Log(payload: 'away', dateTime: DateTime(2024, 1, 1, 12)));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('away', skipOffstage: false), findsNothing);

    active.value = true;
    await tester.pump();
    await tester.pump();
    expect(find.text('away'), findsOneWidget);
  });

  testWidgets('a page brought back takes the logs it missed once it is still, '
      'and those that land as it moves with them', (tester) async {
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    await pumpLogsView(tester, active: active);
    final navigator = Navigator.of(tester.element(find.byType(LogsView)));
    void add(String payload) => container
        .read(logsProvider.notifier)
        .add(Log(payload: payload, dateTime: DateTime(2024, 1, 1, 12)));
    active.value = false;
    await tester.pump();
    add('away');
    await tester.pump(const Duration(milliseconds: 400));

    navigator.didStartUserGesture();
    active.value = true;
    await tester.pump();
    add('moving');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('away'), findsNothing);
    expect(find.text('moving'), findsNothing);

    navigator.didStopUserGesture();
    await tester.pumpAndSettle();
    expect(find.text('away'), findsOneWidget);
    expect(find.text('moving'), findsOneWidget);
  });

  testWidgets('a page left with a refresh due drops it, and the next page '
      'waits for none', (tester) async {
    await pumpLogsView(tester);
    final notifier = container.read(logsProvider.notifier);
    notifier.add(Log(payload: 'due', dateTime: DateTime(2024, 1, 1, 12)));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: LogsView()),
      ),
    );
    notifier.add(Log(payload: 'next', dateTime: DateTime(2024, 1, 1, 12)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('next'), findsOneWidget);
  });

  testWidgets('a paused page off screen still takes the logs, so none go '
      'missing', (tester) async {
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    await pumpLogsView(tester, active: active);
    tester.widget<ScrollToEndBox>(find.byType(ScrollToEndBox)).onCancelToEnd!();
    await tester.pump();
    expect(
      tester.widget<ScrollToEndBox>(find.byType(ScrollToEndBox)).enable,
      isFalse,
    );
    active.value = false;
    await tester.pump();

    final notifier = container.read(logsProvider.notifier);
    for (var batch = 0; batch < 3; batch++) {
      for (var i = 0; i < 600; i++) {
        notifier.add(
          Log(
            payload: 'new ${batch * 600 + i}',
            dateTime: DateTime(2024, 1, 1, 12, 1),
          ),
        );
      }
      await tester.pump(const Duration(milliseconds: 400));
    }
    active.value = true;
    await tester.pump();
    await tester.pump();

    final items = tester
        .widget<RecordFeedList<Log>>(find.byType(RecordFeedList<Log>))
        .items;
    expect(items.map((log) => log.payload), contains('new 0'));
  });

  testWidgets('a page switched away and back rebuilds none of its logs', (
    tester,
  ) async {
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    await pumpLogsView(
      tester,
      viewSize: const Size(1400, 1000),
      active: active,
    );
    var built = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is LogItem) {
        built++;
      }
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    active.value = false;
    await tester.pump();
    active.value = true;
    await tester.pump();
    await tester.pump();
    debugOnRebuildDirtyWidget = null;

    expect(built, 0);
  });

  testWidgets('a page pushed over the logs and popped rebuilds none of them', (
    tester,
  ) async {
    await pumpLogsView(tester, viewSize: const Size(1400, 1000));
    expect(find.byType(TableColumnResizer), findsOneWidget);

    expect(
      await rebuildsWhileCovered<LogItem>(tester, find.byType(LogsView)),
      0,
    );
  });
}
