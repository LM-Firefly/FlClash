import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/mitm_trust.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/connection/capture_overview.dart';
import 'package:fl_clash/views/connection/requests.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/core_mocks.dart';
import '../helpers/glyph_finders.dart';
import '../helpers/mitm_fakes.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

const _phone = Size(393, 1180);
final _start = DateTime.utc(2026);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CoreMocks mocks;
  late ProviderContainer container;
  late int reads;
  late int records;

  Mitm mitm() => container.read(patchClashConfigProvider).mitm;

  void configure(Mitm Function(Mitm mitm) change) => container
      .read(patchClashConfigProvider.notifier)
      .update((state) => state.copyWith(mitm: change(state.mitm)));

  void setUpContainer({
    bool decrypts = true,
    bool captures = true,
    MitmTrust trust = MitmTrust.ready,
    MitmCertificate? certificate,
  }) {
    reads = 0;
    records = 3;
    mocks = coreMocks();
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        coreHandlerProvider.overrideWithValue(mocks.controller),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        mitmCaProvider.overrideWithBuild((_, _) async => certificate),
        mitmTrustStateProvider.overrideWithBuild(
          (_, _) async => MitmTrustCheck.byHost(trust),
        ),
      ],
    );
    when(() => mocks.api.mitmQuery(limit: any(named: 'limit'))).thenAnswer(
      (_) async => MitmQueryPage(capturing: true, version: 1, held: records),
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.listen(patchClashConfigProvider, (_, _) {});
    configure(
      (mitm) => mitm.copyWith(
        enable: decrypts,
        capture: captures,
        hostname: ['a.test'],
      ),
    );
    container.read(requestsProvider.notifier).addRequests([
      for (final (id, host) in ['a.test', 'b.test', 'b.test'].indexed)
        TrackerInfo(
          id: id,
          start: _start,
          metadata: Metadata(
            host: host,
            network: 'tcp',
            destinationPort: '443',
          ),
          chains: const ['DIRECT'],
          rule: 'DOMAIN',
          rulePayload: host,
        ),
    ]);
  }

  Future<MitmQueryPage> query({int? before, int? since}) async {
    reads++;
    return MitmQueryPage(
      capturing: true,
      version: 1,
      exchanges: [
        for (var id = records; id > 0; id--)
          MitmExchangeSummary(
            id: id,
            start: _start,
            host: 'a.test',
            path: '/$id',
            method: 'GET',
            status: 200,
          ),
      ],
    );
  }

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = _phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container.read(viewSizeProvider.notifier).update((_) => _phone);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(child: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openOverview(WidgetTester tester) =>
      tap(tester, find.byGlyph(AppGlyphs.target).first);

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  }

  Finder shown(Finder finder) =>
      find.descendant(of: find.byType(CaptureOverview), matching: finder);

  Finder control() => shown(find.byType(Switch));

  Future<int> readsOver(WidgetTester tester) async {
    final before = reads;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    return reads - before;
  }

  Future<void> pickHost(WidgetTester tester, String host) async {
    await tester.drag(find.byType(CaptureOverview), const Offset(0, -900));
    await tester.pumpAndSettle();
    await tap(tester, shown(find.text(host)));
  }

  testWidgets('the card says what keeps capture from recording, the '
      'certificate first', (tester) async {
    setUpContainer(captures: false, trust: MitmTrust.notInstalled);
    await pump(tester, const RequestsView(httpQuery: _none));
    await openOverview(tester);
    final l = currentAppLocalizations;

    void expectShown(String status, [String? hint]) {
      expect(shown(find.text(status)), findsOneWidget);
      for (final text in [l.captureNeedsCertificate, l.captureNeedsHost]) {
        expect(
          shown(find.text(text)),
          text == hint ? findsOneWidget : findsNothing,
        );
      }
    }

    expectShown(l.disabled);
    configure((mitm) => mitm.copyWith(capture: true, hostname: []));
    await tester.pumpAndSettle();
    expectShown(l.captureNotReady, l.captureNeedsCertificate);
    configure((mitm) => mitm.copyWith(decryptUntrusted: true));
    await tester.pumpAndSettle();
    expectShown(l.captureNotReady, l.captureNeedsHost);
    configure((mitm) => mitm.copyWith(hostname: ['a.test']));
    await tester.pumpAndSettle();
    expectShown(l.captureRecording);
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    await tester.pumpAndSettle();
    expectShown(l.captureNotReady);
    await close(tester);
  });

  caWidgets('capture turns HTTPS decryption on with it only once agreed to '
      'and given a certificate', (tester) async {
    setUpContainer(decrypts: false, captures: false);
    await pump(tester, const RequestsView(httpQuery: _none));
    await openOverview(tester);
    final l = currentAppLocalizations;

    await tap(tester, control());
    expect(find.text(l.captureTurnOnTip), findsOneWidget);
    await tap(tester, find.text(l.cancel));
    expect((mitm().enable, mitm().capture), (false, false));

    caMaker.make = () => throw const CoreMethodException(
      code: 'core_error',
      message: 'no certificate',
    );
    await tap(tester, control());
    await tap(tester, find.text(l.turnOn));
    expect((mitm().enable, mitm().capture), (false, false));
    await tap(tester, find.text(l.confirm));

    caMaker.make = () => testMitmCertificate;
    await tap(tester, control());
    await tap(tester, find.text(l.turnOn));
    expect((mitm().enable, mitm().capture), (true, true));
    await close(tester);
  });

  testWidgets('turning capture off asks only where records would go and '
      'leaves HTTPS decryption on', (tester) async {
    setUpContainer();
    await pump(tester, RequestsView(httpQuery: query));
    await tap(tester, find.text('HTTP'));
    await openOverview(tester);
    final l = currentAppLocalizations;

    await tap(tester, control());
    expect(find.text(l.captureTurnOffTip(3)), findsOneWidget);
    await tap(tester, find.text(l.cancel));
    expect(mitm().capture, isTrue);
    await tap(tester, control());
    await tap(tester, find.text(l.turnOff));
    expect((mitm().enable, mitm().capture), (true, false));

    records = 0;
    configure((mitm) => mitm.copyWith(capture: true));
    await tester.pumpAndSettle();
    await tap(tester, control());
    expect((mitm().enable, mitm().capture), (true, false));

    await pickHost(tester, 'b.test');
    expect(find.byType(TrackerInfoItem), findsNWidgets(2));
    await close(tester);
  });

  testWidgets('turning capture off before the list is read still asks', (
    tester,
  ) async {
    setUpContainer();
    final read = Completer<MitmQueryPage>();
    await pump(
      tester,
      RequestsView(httpQuery: ({before, since}) => read.future),
    );
    await openOverview(tester);
    await tap(tester, control());
    expect(
      find.text(currentAppLocalizations.captureTurnOffTip(3)),
      findsOneWidget,
    );
    expect(mitm().capture, isTrue);
    read.complete(const MitmQueryPage(capturing: true, version: 1));
    await close(tester);
  });

  testWidgets('HTTP is read beside the connections only while the overview '
      'shows, and a host picked there filters the list', (tester) async {
    setUpContainer();
    await pump(tester, RequestsView(httpQuery: query));
    expect(await readsOver(tester), 0);
    await openOverview(tester);
    expect(await readsOver(tester), greaterThan(0));
    await pickHost(tester, 'b.test');
    expect(find.byType(CaptureOverview), findsNothing);
    expect(find.byType(TrackerInfoItem), findsNWidgets(2));
    expect(await readsOver(tester), 0);
    await close(tester);
  });

  testWidgets('the overview opened from the requests of the dashboard reads '
      'HTTP too and returns to them', (tester) async {
    setUpContainer();
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showSnapSheet<void>(
            context,
            builder: (_, controller) => NestedPagedSheet(
              builder: (_) =>
                  RequestsView(scrollController: controller, httpQuery: query),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tap(tester, find.text('open'));
    await openOverview(tester);
    expect(await readsOver(tester), greaterThan(0));
    await pickHost(tester, 'b.test');
    expect(find.byType(CaptureOverview), findsNothing);
    expect(find.byType(TrackerInfoItem), findsNWidgets(2));
    await close(tester);
  });

  testWidgets('the overflow menu holds no capture item, and HTTP has none', (
    tester,
  ) async {
    setUpContainer();
    await pump(tester, RequestsView(httpQuery: query));
    final l = currentAppLocalizations;
    final more = find.descendant(
      of: find.byType(AppBar),
      matching: find.byGlyph(AppGlyphs.more),
    );
    Iterable<String> labels() => tester
        .widget<PopupMenu>(find.byType(PopupMenu))
        .items
        .map((item) => item.label);

    await tap(tester, more);
    expect(labels(), [l.closeActiveConnections]);
    await tester.tapAt(const Offset(10, 1000));
    await tester.pumpAndSettle();
    await tap(tester, find.text('HTTP'));
    expect(more, findsNothing);
    await tap(tester, find.text('DNS'));
    await tap(tester, more);
    expect(labels(), [l.clearDnsCache]);
    await close(tester);
  });
}

Future<MitmQueryPage> _none({int? before, int? since}) async =>
    const MitmQueryPage(capturing: true, version: 1, exchanges: []);
