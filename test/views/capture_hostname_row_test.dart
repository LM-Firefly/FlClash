import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/mitm_trust.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/mitm.dart';
import 'package:fl_clash/views/connection/capture_control.dart';
import 'package:fl_clash/views/connection/requests.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/core_mocks.dart';
import '../helpers/glyph_finders.dart';
import '../helpers/mitm_fakes.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  void configure(Mitm Function(Mitm mitm) change) => container
      .read(patchClashConfigProvider.notifier)
      .update((state) => state.copyWith(mitm: change(state.mitm)));

  Finder shown(String text) => find.descendant(
    of: find.byType(CaptureControl),
    matching: find.text(text),
  );

  Future<void> open(
    WidgetTester tester,
    Size size, {
    required List<String> hostname,
    bool capture = true,
    MitmTrust trust = MitmTrust.ready,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final mocks = coreMocks();
    when(() => mocks.api.validateMitm(any())).thenAnswer((invocation) async {
      final config = invocation.positionalArguments.single as Map;
      final lines = (config['hostname'] as List).cast<String>();
      return {
        'issues': {
          'hostname': [
            for (final (index, line) in lines.indexed)
              if (line.startsWith('bad'))
                {'index': index, 'message': 'unsupported'},
          ],
        },
      };
    });
    container = ProviderContainer(
      overrides: [
        noMitmCertificate,
        profilesProvider.overrideWith(TestProfiles.new),
        coreHandlerProvider.overrideWithValue(mocks.controller),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        mitmTrustStateProvider.overrideWithBuild(
          (_, _) async => MitmTrustCheck.byHost(trust),
        ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.listen(patchClashConfigProvider, (_, _) {});
    configure(
      (mitm) =>
          mitm.copyWith(enable: true, capture: capture, hostname: hostname),
    );
    container.read(viewSizeProvider.notifier).update((_) => size);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: RequestsView(httpQuery: _none)),
      ),
    );
    await tester.pumpAndSettle();
    if (find.byType(CaptureControl).evaluate().isEmpty) {
      await tester.tap(find.byGlyph(AppGlyphs.target).first);
      await tester.pumpAndSettle();
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  }

  for (final (name, size) in const [
    ('phone', Size(393, 1180)),
    ('desktop', Size(1260, 1000)),
  ]) {
    testWidgets('$name: the hostname row counts the list and opens it, with '
        'capture off too', (tester) async {
      await open(
        tester,
        size,
        capture: false,
        hostname: ['a.test', '-b.a.test'],
      );
      final l = currentAppLocalizations;
      expect(shown(l.disabled), findsOneWidget);
      expect(shown(l.itemsCount(2)), findsOneWidget);
      await tester.tap(shown(l.hostname));
      await tester.pumpAndSettle();
      expect(find.byType(MitmHostnameView), findsOneWidget);
      expect(find.text('-b.a.test'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(MitmHostnameView), findsNothing);
      expect(shown(l.hostname), findsOneWidget);
      await close(tester);
    });

    testWidgets('$name: with no host the row is the warning, the one way to '
        'the list', (tester) async {
      await open(tester, size, hostname: []);
      final l = currentAppLocalizations;
      expect(shown(l.captureNotReady), findsOneWidget);
      expect(shown(l.captureNeedsHost), findsOneWidget);
      expect(shown(l.hostname), findsNothing);
      await tester.tap(shown(l.captureNeedsHost));
      await tester.pumpAndSettle();
      expect(find.byType(MitmHostnameView), findsOneWidget);

      await tester.binding.handlePopRoute();
      configure((mitm) => mitm.copyWith(hostname: ['a.test']));
      await tester.pumpAndSettle();
      expect(shown(l.captureNeedsHost), findsNothing);
      expect(shown(l.itemsCount(1)), findsOneWidget);
      await close(tester);
    });

    testWidgets('$name: a missing certificate is asked for above the row, '
        'even with no host', (tester) async {
      await open(tester, size, trust: MitmTrust.notInstalled, hostname: []);
      final l = currentAppLocalizations;
      expect(shown(l.captureNeedsCertificate), findsOneWidget);
      expect(shown(l.captureNeedsHost), findsNothing);
      expect(shown(l.none), findsOneWidget);
      expect(
        tester.getBottomLeft(shown(l.captureNeedsCertificate)).dy,
        lessThan(tester.getTopLeft(shown(l.hostname)).dy),
      );
      await close(tester);
    });

    testWidgets('$name: the row tells how many hosts do not apply', (
      tester,
    ) async {
      await open(tester, size, hostname: ['a.test', 'bad one', 'b.test']);
      expect(
        shown(currentAppLocalizations.invalidOfCount(1, 3)),
        findsOneWidget,
      );
      await close(tester);
    });
  }
}

Future<MitmQueryPage> _none({int? before, int? since}) async =>
    const MitmQueryPage(capturing: true, version: 1, exchanges: []);
