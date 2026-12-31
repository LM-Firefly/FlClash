import 'dart:io';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/proxies/card.dart';
import 'package:fl_clash/views/proxies/common.dart';
import 'package:fl_clash/views/proxies/path_mark.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

const _testUrl = 'https://example.com/generate_204';

typedef _Delay = ({int? delay, DelayTestPhase? phase});

const _Delay _untested = (delay: null, phase: null);

class _DelayNotifier extends Notifier<_Delay> {
  @override
  _Delay build() => _untested;

  void set(_Delay value) => state = value;
}

final _delayProvider = NotifierProvider<_DelayNotifier, _Delay>(
  _DelayNotifier.new,
);

class _RecordingProxiesAction extends ProxiesAction {
  static final List<String> calls = [];

  @override
  Future<void> proxyDelayTest(Proxy proxy, [String? testUrl]) async {
    calls.add('test');
  }

  @override
  Future<void> changeProxy({
    required String groupName,
    required String proxyName,
  }) async {
    calls.add('pick');
  }
}

final _badge = find.byWidgetPredicate(
  (widget) => widget is PressSurface && widget.shape == AppShape.full,
);

final _typeText = find.text('Shadowsocks', findRichText: true).first;

PathStatus? _mark;

/// A name of its own, as files run in one isolate share the fonts loaded.
const _roboto = 'ProxyCardRoboto';

Future<void> _loadRoboto() {
  final bytes = File(
    '${Platform.environment['FLUTTER_ROOT']}'
    '/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
  ).readAsBytesSync();
  final font = Future.value(ByteData.sublistView(bytes));
  return (FontLoader(_roboto)..addFont(font)).load();
}

({double top, double baseline}) _lineOf(WidgetTester tester, Finder text) {
  final line = tester.renderObject<RenderParagraph>(text);
  final top = line.localToGlobal(Offset.zero).dy;
  return (
    top: top,
    baseline:
        top + line.getDryBaseline(line.constraints, TextBaseline.alphabetic)!,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  setUp(() {
    _RecordingProxiesAction.calls.clear();
    _mark = null;
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        coreHasConfigProvider.overrideWith((_) => true),
        proxiesActionProvider.overrideWith(_RecordingProxiesAction.new),
        delayProvider(
          proxyName: 'node',
          testUrl: _testUrl,
        ).overrideWith((ref) => ref.watch(_delayProvider).delay),
        delayTestPhaseProvider(
          proxyName: 'node',
          testUrl: _testUrl,
        ).overrideWith((ref) => ref.watch(_delayProvider).phase),
        ownPathStatusProvider(
          'node',
          isGroup: false,
        ).overrideWith((_) => _mark),
      ],
    );
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(900, 600);
  });

  tearDown(() => container.dispose());

  Future<void> pumpCard(
    WidgetTester tester, {
    ProxyCardType type = ProxyCardType.standard,
    double width = 176,
    bool fillsDelay = true,
    Locale? locale,
    ThemeData? theme,
  }) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: locale,
          theme: theme,
          homeBuilder: (child) => HostScaffold(body: child),
          child: Center(
            child: Builder(
              builder: (_) => SizedBox(
                width: width,
                height: getItemHeight(type),
                child: ProxyCard(
                  groupName: 'group',
                  testUrl: _testUrl,
                  proxy: const Proxy(name: 'node', type: 'Shadowsocks'),
                  groupType: GroupType.Selector,
                  type: type,
                  fillsDelay: fillsDelay,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> show(WidgetTester tester, _Delay delay) async {
    container.read(_delayProvider.notifier).set(delay);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  for (final type in ProxyCardType.values) {
    testWidgets('a ${type.name} card shows a result in a capsule and anything '
        'else in a circle', (tester) async {
      await pumpCard(tester, type: type);
      for (final (delay, isCapsule) in <(_Delay, bool)>[
        (_untested, false),
        ((delay: null, phase: DelayTestPhase.queued), false),
        ((delay: 86, phase: DelayTestPhase.running), false),
        ((delay: 86, phase: null), true),
        ((delay: 1204, phase: null), true),
        ((delay: -1, phase: null), true),
      ]) {
        await show(tester, delay);
        final size = tester.getSize(_badge);
        expect(
          size.width,
          isCapsule ? greaterThan(size.height) : size.height,
          reason: '$delay',
        );
        final card = tester.getRect(find.byType(ProxyCard));
        final badge = tester.getRect(_badge);
        if (type == ProxyCardType.loose) {
          expect(badge.bottomLeft, card.bottomLeft + const Offset(7, -10));
          expect(badge.top, greaterThan(tester.getRect(_typeText).bottom));
        } else {
          expect(badge.bottomRight, card.bottomRight - const Offset(10, 10));
        }
      }
    });
  }

  for (final fillsDelay in [true, false]) {
    testWidgets('a loose card starts its name, type and delay on one line, '
        'fill $fillsDelay', (tester) async {
      await pumpCard(tester, type: ProxyCardType.loose, fillsDelay: fillsDelay);
      await show(tester, (delay: 1204, phase: null));
      final left = tester.getRect(find.text('1204 ms')).left;
      expect(left, tester.getRect(_typeText).left);
      expect(
        left,
        tester.getRect(find.text('node', findRichText: true).first).left,
      );
    });
  }

  for (final scale in [1.0, 1.4]) {
    testWidgets('the delay stands on the baseline of the type and in the '
        'middle of its fill in $scale text', (tester) async {
      await tester.runAsync(_loadRoboto);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final type in [ProxyCardType.standard, ProxyCardType.compact]) {
        for (final fillsDelay in [true, false]) {
          await pumpCard(
            tester,
            type: type,
            fillsDelay: fillsDelay,
            locale: const Locale('zh'),
            theme: ThemeData(fontFamily: _roboto),
          );
          for (final (delay, text) in [(86, '86 ms'), (-1, '超时')]) {
            await show(tester, (delay: delay, phase: null));
            final typeLine = _lineOf(tester, _typeText);
            final label = find.text(text);
            final delayLine = _lineOf(tester, label);
            // Drawn baselines round alike only on lines that start level.
            for (final (actual, expected) in [
              (delayLine.baseline, typeLine.baseline),
              (delayLine.top, typeLine.top),
              (tester.getCenter(label).dy, tester.getCenter(_badge).dy),
            ]) {
              expect(
                actual,
                moreOrLessEquals(expected, epsilon: 0.01),
                reason: '$type fill $fillsDelay $text',
              );
            }
          }
        }
      }
    });
  }

  testWidgets('a narrow card shows the delay with no fill', (tester) async {
    expect(fillsProxyDelay(358, 2), isTrue);
    expect(fillsProxyDelay(358, 3), isFalse);
    for (final type in ProxyCardType.values) {
      await pumpCard(tester, type: type, width: 114, fillsDelay: false);
      for (final delay in <_Delay>[
        _untested,
        (delay: null, phase: DelayTestPhase.running),
        (delay: 86, phase: null),
      ]) {
        await show(tester, delay);
        expect(
          tester.widget<PressSurface>(_badge).fill.a,
          0,
          reason: '$type $delay',
        );
      }
    }
  });

  for (final fillsDelay in [true, false]) {
    testWidgets('the delay takes taps past its shape to the edge of the card, '
        'fill $fillsDelay', (tester) async {
      for (final type in ProxyCardType.values) {
        await pumpCard(tester, type: type, fillsDelay: fillsDelay);
        for (final delay in <_Delay>[
          _untested,
          (delay: 86, phase: null),
          (delay: 1204, phase: null),
        ]) {
          await show(tester, delay);
          final card = tester.getRect(find.byType(ProxyCard));
          final badge = tester.getRect(_badge);
          final top = card.bottom - 35;
          final inner = type == ProxyCardType.loose
              ? badge.right + 13
              : badge.left - 13;
          for (final at in [
            Offset(inner, top),
            Offset(inner, card.bottom - 1),
            Offset(badge.center.dx, top),
            Offset(badge.center.dx, card.bottom - 1),
          ]) {
            _RecordingProxiesAction.calls.clear();
            await tester.tapAt(at);
            await tester.pump(const Duration(seconds: 1));
            expect(_RecordingProxiesAction.calls, [
              'test',
            ], reason: '$type $delay ${at - card.topLeft}');
          }
        }
      }
    });
  }

  for (final (width, fillsDelay) in [
    (248.0, true),
    (176.0, true),
    (114.0, false),
  ]) {
    testWidgets('a path mark takes the place of the type and clears the delay '
        'on a $width wide card', (tester) async {
      for (final type in ProxyCardType.values) {
        _mark = null;
        container.invalidate(ownPathStatusProvider);
        await pumpCard(
          tester,
          type: type,
          width: width,
          fillsDelay: fillsDelay,
        );
        await show(tester, (delay: 1204, phase: null));
        final typeRect = tester.getRect(_typeText);

        _mark = PathStatus.whole;
        container.invalidate(ownPathStatusProvider);
        await tester.pump(const Duration(seconds: 1));
        final mark = tester.getRect(
          find.descendant(
            of: find.byType(PathMark),
            matching: find.byType(GlyphIcon),
          ),
        );
        expect(mark.left, moreOrLessEquals(typeRect.left), reason: '$type');
        expect(
          mark.center.dy,
          moreOrLessEquals(typeRect.center.dy),
          reason: '$type',
        );
        expect(
          mark.overlaps(tester.getRect(find.text('1204 ms'))),
          isFalse,
          reason: '$type',
        );
      }
    });
  }

  for (final (width, fillsDelay) in [(176.0, true), (114.0, false)]) {
    for (final scale in [1.0, 1.4]) {
      testWidgets('a tap on the path mark opens the path and one on the delay '
          'tests the node on a $width wide card in $scale text', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        _mark = PathStatus.whole;
        for (final type in ProxyCardType.values) {
          await pumpCard(
            tester,
            type: type,
            width: width,
            fillsDelay: fillsDelay,
          );
          await show(tester, (delay: 86, phase: null));
          _RecordingProxiesAction.calls.clear();
          final mark = tester
              .getRect(
                find.descendant(
                  of: find.byType(PathMark),
                  matching: find.byType(GlyphIcon),
                ),
              )
              .deflate(0.5);
          for (final at in [
            mark.center,
            mark.topLeft,
            mark.topRight,
            mark.bottomLeft,
            mark.bottomRight,
          ]) {
            final gesture = await tester.startGesture(at);
            await tester.pump(const Duration(milliseconds: 200));
            final held = tester.widget<Opacity>(
              find.descendant(
                of: find.byType(PathMark),
                matching: find.byType(Opacity),
              ),
            );
            expect(held.opacity, lessThan(1), reason: '$type $at');
            await gesture.cancel();
            await tester.pump(const Duration(seconds: 1));
          }
          expect(_RecordingProxiesAction.calls, isEmpty, reason: '$type');

          final delay = tester.getRect(find.text('86 ms'));
          for (final at in [
            delay.centerLeft + const Offset(1, 0),
            Offset(delay.center.dx, tester.getRect(_badge).top + 1),
          ]) {
            _RecordingProxiesAction.calls.clear();
            await tester.tapAt(at);
            await tester.pump(const Duration(seconds: 1));
            expect(_RecordingProxiesAction.calls, [
              'test',
            ], reason: '$type $at');
          }
        }
      });
    }
  }

  testWidgets('a tap on or just beside the badge tests the node and leaves '
      'the choice alone', (tester) async {
    await pumpCard(tester);
    for (final delay in <_Delay>[_untested, (delay: 86, phase: null)]) {
      await show(tester, delay);
      final badge = tester.getRect(_badge);
      for (final at in [
        badge.center,
        badge.topCenter - const Offset(0, 5),
        badge.bottomRight + const Offset(4, 4),
      ]) {
        _RecordingProxiesAction.calls.clear();
        await tester.tapAt(at);
        await tester.pump(const Duration(seconds: 1));
        expect(_RecordingProxiesAction.calls, ['test'], reason: '$delay $at');
      }
    }

    _RecordingProxiesAction.calls.clear();
    await tester.tap(find.text('Shadowsocks'));
    await tester.pump(const Duration(seconds: 1));
    expect(_RecordingProxiesAction.calls, ['pick']);
  });

  for (final phase in DelayTestPhase.values) {
    testWidgets('a tap on a ${phase.name} badge does nothing', (tester) async {
      await pumpCard(tester);
      await show(tester, (delay: null, phase: phase));
      await tester.tapAt(tester.getCenter(_badge));
      await tester.pump(const Duration(seconds: 1));
      expect(_RecordingProxiesAction.calls, isEmpty);
      expect(
        tester.getSemantics(_badge),
        isSemantics(
          isButton: true,
          hasEnabledState: true,
          isEnabled: false,
          hasTapAction: false,
        ),
      );
    });

    testWidgets('a press on a ${phase.name} badge or its margin leaves the '
        'card unlit', (tester) async {
      await pumpCard(tester);
      await show(tester, (delay: null, phase: phase));

      Future<double> litBy(Offset at) async {
        final gesture = await tester.startGesture(
          at,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        final card = tester.widget<CardSurface>(find.byType(CardSurface).first);
        final lit = card.pressed.value;
        await gesture.cancel();
        await tester.pump(const Duration(seconds: 1));
        return lit;
      }

      final badge = tester.getRect(_badge);
      expect(await litBy(tester.getCenter(find.text('Shadowsocks'))), 1);
      expect(await litBy(badge.center), 0);
      expect(await litBy(badge.bottomRight + const Offset(4, 4)), 0);
    });
  }

  testWidgets('a tap on the capsule as it shrinks never picks the node', (
    tester,
  ) async {
    await pumpCard(tester);
    await show(tester, (delay: 1288, phase: null));
    container.read(_delayProvider.notifier).set((
      delay: 1288,
      phase: DelayTestPhase.running,
    ));
    await tester.pump();
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.tapAt(
        tester.getRect(_badge).centerLeft + const Offset(1, 0),
      );
    }
    await tester.pump(const Duration(seconds: 1));
    expect(_RecordingProxiesAction.calls, isEmpty);
  });

  for (final grown in const [120, 180]) {
    testWidgets('a badge sent back after $grown ms holds its width until the '
        'number is gone', (tester) async {
      await pumpCard(tester);
      await show(tester, (delay: null, phase: DelayTestPhase.running));
      final circle = tester.getSize(_badge).width;
      double inset() =>
          tester.getRect(find.text('1288 ms')).left -
          tester.getRect(_badge).left;

      container.read(_delayProvider.notifier).set((delay: 1288, phase: null));
      await tester.pump();
      await tester.pump(Duration(milliseconds: grown));
      final reached = tester.getSize(_badge).width;
      expect(reached, greaterThan(circle));

      container.read(_delayProvider.notifier).set((
        delay: 1288,
        phase: DelayTestPhase.running,
      ));
      await tester.pump();
      for (var elapsed = 0; elapsed < 90; elapsed += 15) {
        expect(tester.getSize(_badge).width, reached, reason: '$elapsed');
        if (grown == 180) {
          expect(inset(), greaterThanOrEqualTo(0), reason: '$elapsed');
        }
        await tester.pump(const Duration(milliseconds: 15));
      }
      await tester.pump(const Duration(seconds: 1));
      expect(tester.getSize(_badge).width, circle);
    });
  }

  testWidgets('reduced motion swaps the circle for the capsule at once', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpCard(tester);
    container.read(_delayProvider.notifier).set((delay: 86, phase: null));
    await tester.pump();
    await tester.pump();
    final swapped = tester.getSize(_badge);
    expect(find.byType(GlyphIcon), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getSize(_badge), swapped);
    expect(swapped.width, greaterThan(swapped.height));
  });

  testWidgets('the narrowest card in large text cuts the type, never the '
      'delay', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpCard(tester, width: 166.5);
    await show(tester, (delay: 1288, phase: null));

    bool isWhole(String text) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(text), matching: find.byType(RichText)),
      );
      return paragraph.size.width >=
          paragraph.getMaxIntrinsicWidth(double.infinity);
    }

    expect(isWhole('1288 ms'), isTrue);
    expect(isWhole('Shadowsocks'), isFalse);
    expect(
      tester.getRect(find.text('Shadowsocks')).right,
      lessThanOrEqualTo(tester.getRect(_badge).left),
    );
  });

  for (final (type, fillsDelay) in const [
    (ProxyCardType.standard, true),
    (ProxyCardType.standard, false),
    (ProxyCardType.loose, true),
  ]) {
    testWidgets('the type of a ${type.name} card is laid out once and never '
        'rebuilt while the badge changes shape, fill $fillsDelay', (
      tester,
    ) async {
      await pumpCard(tester, type: type, fillsDelay: fillsDelay);
      final rebuilt = <String>{};
      final widths = <double>{};
      debugOnRebuildDirtyWidget = (element, _) =>
          rebuilt.add('${element.widget.runtimeType}');
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      container.read(_delayProvider.notifier).set((delay: 1288, phase: null));
      for (var frame = 0; frame < 30; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        widths.add(tester.getSize(_typeText).width);
      }
      debugOnRebuildDirtyWidget = null;

      expect(rebuilt, contains('_DelayBadge'));
      expect(rebuilt, isNot(contains('ProxyCard')));
      expect(rebuilt, isNot(contains('TooltipText')));
      expect(rebuilt, isNot(contains('_ProxyDesc')));
      expect(widths, hasLength(1));
    });
  }
}
