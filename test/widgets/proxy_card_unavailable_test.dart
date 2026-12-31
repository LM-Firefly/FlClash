import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/proxies/card.dart';
import 'package:fl_clash/views/proxies/common.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/glyph_finders.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

const _testUrl = 'https://example.com/generate_204';
const _reason = 'no such plugin';
const _bad = Proxy(name: 'bad', type: 'Shadowsocks', unavailable: _reason);
const _good = Proxy(name: 'good', type: 'Shadowsocks');
const _pick = Proxy(name: 'pick', type: 'Selector');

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

void main() {
  Future<void> expectReason(WidgetTester tester) async {
    await tester.tap(find.byGlyph(AppGlyphs.error));
    await tester.pump(const Duration(seconds: 1));
    final alert = tester.widget<AlertDialog>(find.byType(AlertDialog));
    expect(alert.title, 'bad');
    expect(find.text(_reason), findsOneWidget);
    expect(find.textContaining('Unavailable'), findsNothing);
    expect(_RecordingProxiesAction.calls, isEmpty);
    await tester.tap(find.text('Confirm'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AlertDialog), findsNothing);
  }

  Future<void> pumpCard(
    WidgetTester tester,
    Proxy proxy,
    ProxyCardType type, {
    bool hasCore = true,
    int delay = 86,
    bool fillsDelay = true,
  }) async {
    _RecordingProxiesAction.calls.clear();
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        coreHasConfigProvider.overrideWith((_) => hasCore),
        proxiesActionProvider.overrideWith(_RecordingProxiesAction.new),
        groupsProvider.overrideWithBuild(
          (_, _) => const [
            Group(
              name: 'group',
              type: GroupType.Selector,
              all: [_bad, _good, _pick],
            ),
            Group(
              name: 'pick',
              type: GroupType.Selector,
              now: 'bad',
              all: [_bad],
            ),
          ],
        ),
        for (final name in ['bad', 'good', 'pick'])
          delayProvider(
            proxyName: name,
            testUrl: _testUrl,
          ).overrideWithValue(delay),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(900, 600);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: const Locale('en'),
          homeBuilder: (child) => HostScaffold(body: child),
          child: Center(
            child: Builder(
              builder: (_) => SizedBox(
                width: 176,
                height: getItemHeight(type),
                child: ProxyCard(
                  groupName: 'group',
                  testUrl: _testUrl,
                  proxy: proxy,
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

  for (final type in ProxyCardType.values) {
    for (final hasCore in [true, false]) {
      testWidgets('a ${type.name} card says its node is unavailable, and why '
          'on a tap, ${hasCore ? 'with' : 'without'} a Core', (tester) async {
        await pumpCard(tester, _bad, type, hasCore: hasCore);
        final mark = find.byGlyph(AppGlyphs.error);
        expect(tester.getSemantics(mark).tooltip, 'Unavailable');
        expect(find.text('Unavailable'), findsNothing);
        expect(find.text('86 ms'), findsNothing);
        expect(find.text('Shadowsocks', findRichText: true), findsWidgets);

        await expectReason(tester);

        await tester.tap(find.text('bad', findRichText: true).first);
        await tester.pump(const Duration(seconds: 1));
        expect(_RecordingProxiesAction.calls, ['pick']);
      });
    }

    for (final fillsDelay in [true, false]) {
      testWidgets('a ${type.name} card marks an unavailable node in the colors '
          'of a timeout, ${fillsDelay ? 'filled' : 'bare'}', (tester) async {
        Color? fillUnder(Finder content) => tester
            .widget<PressSurface>(
              find
                  .ancestor(of: content, matching: find.byType(PressSurface))
                  .first,
            )
            .fill;

        await pumpCard(tester, _good, type, delay: -1, fillsDelay: fillsDelay);
        final timeout = find.text('Timeout');
        final color = tester.widget<Text>(timeout).style!.color;
        final fill = fillUnder(timeout);
        await tester.pumpWidget(const SizedBox.shrink());

        await pumpCard(tester, _bad, type, fillsDelay: fillsDelay);
        final mark = find.byGlyph(AppGlyphs.error);
        expect(tester.widget<GlyphIcon>(mark).color, color);
        expect(fillUnder(mark), fill);
      });
    }

    for (final (delay, text) in [(86, '86 ms'), (-1, 'Timeout')]) {
      testWidgets('a ${type.name} card of a node that can be used says $text '
          'and tests its delay', (tester) async {
        await pumpCard(tester, _good, type, delay: delay);
        expect(find.byGlyph(AppGlyphs.error), findsNothing);
        await tester.tap(find.text(text));
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(AlertDialog), findsNothing);
        expect(_RecordingProxiesAction.calls, ['test']);
      });
    }
  }

  testWidgets('the card of a group says so of the node it picked', (
    tester,
  ) async {
    await pumpCard(tester, _pick, ProxyCardType.standard);
    await expectReason(tester);
  });
}
