import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/host/run_labels.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/dashboard.dart';
import 'package:fl_clash/views/dashboard/widgets/config_warnings_status.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status.dart';
import 'package:fl_clash/views/dashboard/widgets/unloaded_rule_sets_status.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/core_mocks.dart';
import '../../helpers/host.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

const _portTaken = ServiceFault(
  service: FaultService.mixed,
  address: '127.0.0.1:7890',
  reason: FaultReason.addressInUse,
  message: 'Address already in use (os error 48)',
);

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        mitmModulesToAgreeProvider.overrideWith((ref) => const []),
        coreHostingProvider.overrideWithValue(androidHosting),
      ],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  Future<void> pumpDashboard(WidgetTester tester) async {
    const size = Size(412, 1400);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    container.read(viewSizeProvider.notifier).value = size;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(
          locale: Locale('en'),
          child: DashboardView(platform: SupportPlatform.Android),
        ),
      ),
    );
    await tester.pump();
  }

  void report(List<ServiceFault> faults) {
    container.read(serviceFaultsProvider.notifier).value = faults;
  }

  test('names every service, with the address it failed on', () {
    loadAppLocalizations(const Locale('en'));
    String label(FaultService service, [String? address]) => ServiceFault(
      service: service,
      address: address,
      reason: FaultReason.other,
      message: '',
    ).serviceLabel;

    expect(
      {for (final service in FaultService.values) service: label(service)},
      {
        FaultService.mixed: 'Mixed port',
        FaultService.http: 'HTTP port',
        FaultService.socks: 'SOCKS port',
        FaultService.redir: 'Redir port',
        FaultService.tproxy: 'TProxy port',
        FaultService.tun: 'TUN',
        FaultService.dns: 'DNS server',
        FaultService.mesh: 'Tailscale',
        FaultService.listener: 'Inbound',
      },
    );
    expect(label(FaultService.dns, '0.0.0.0:53'), 'DNS server 0.0.0.0:53');
  });

  test("names a profile's inbound the core could not start", () {
    loadAppLocalizations(const Locale('en'));
    String label(Map<String, Object?> wire) => ServiceFault.fromJson({
      ...wire,
      'reason': 'address_in_use',
      'message': '',
    }).serviceLabel;

    expect(
      label({
        'service': 'listener',
        'name': 'lan-socks',
        'address': '127.0.0.1:1080',
      }),
      'Inbound lan-socks 127.0.0.1:1080',
    );
    expect(
      label({'service': 'listener', 'address': '127.0.0.1:53'}),
      'Inbound 127.0.0.1:53',
    );
  });

  test('Tailscale is the one network a mesh fault can mean', () {
    final schema = json.decode(
      File('concord/schema/api.json').readAsStringSync(),
    );

    expect(
      schema[r'$defs']['MeshNetwork']['enum'],
      ['tailscale'],
      reason: 'a fault names no network, so a second one needs its name there',
    );
  });

  testWidgets('a service that did not start is worn by the one status '
      'button, which counts the config warnings too', (tester) async {
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    await pumpDashboard(tester);
    Finder wears(String label) => find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == label,
    );

    expect(find.byTooltip('Live status'), findsNothing);
    expect(find.byTooltip('Edit'), findsOneWidget);

    container.read(configWarningsStateProvider.notifier).value = const [
      Warning(
        level: 'warning',
        path: 'rules[3]',
        message: 'rule 3 was dropped',
      ),
    ];
    report(const [_portTaken]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byTooltip('Live status'), findsOneWidget);
    expect(find.byTooltip('Services not started'), findsNothing);
    expect(wears('Services not started, 2'), findsOneWidget);

    report(const []);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(wears('Services not started, 2'), findsNothing);
    expect(wears('Config warnings, 1'), findsOneWidget);
    expect(find.byTooltip('Edit'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  hostWidgets('a rule left out is told with what the config lacks for it', (
    tester,
  ) async {
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    container.read(skippedRulesProvider.notifier).value = const [
      SkippedRule(
        rule: 'RULE-SET,ads,REJECT',
        lacking: Lacking.ruleSet,
        name: 'ads',
      ),
    ];
    await pumpDashboard(tester);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.byTooltip('Live status'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final l = currentAppLocalizations;
    expect(find.text(l.skippedRulesDesc), findsOneWidget);
    expect(find.text('RULE-SET,ads,REJECT'), findsOneWidget);
    expect(find.text(l.lacksRuleSet('ads')), findsOneWidget);

    container.read(skippedRulesProvider.notifier).value = const [];
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(l.skippedRules), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  hostWidgets('rule sets that never loaded are named, three at most, behind '
      'the config warnings, and all tried again at once', (tester) async {
    final asked = <Object?>[];
    final landing = Completer<void>();
    widgetStore.run.answers['resources.update_provider'] = (params) async {
      final name = params['name'];
      asked.add(name);
      await landing.future;
      if (name == 'cn') {
        throw const CoreMethodException(code: 'rejected', message: 'no rules');
      }
      return null;
    };
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    container.read(unloadedRuleSetsProvider.notifier).value = const [
      'ads',
      'cn',
      'gfw',
      'private',
    ];
    await pumpDashboard(tester);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.byTooltip('Live status'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final l = currentAppLocalizations;
    expect(find.text(l.unloadedRuleSets), findsOneWidget);
    expect(find.text(l.unloadedRuleSetsDesc('ads, cn, gfw…')), findsOneWidget);
    expect(
      liveStatusSources.indexOf(watchUnloadedRuleSetStatuses),
      greaterThan(liveStatusSources.indexOf(watchConfigWarningStatuses)),
    );

    await tester.tap(find.text(l.retry));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(l.retry), findsNothing);
    await tester.tap(find.text(l.loading));
    landing.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(asked, ['ads', 'cn', 'gfw', 'private']);
    expect(find.text(l.failedItem('cn', 'no rules')), findsOneWidget);
    expect(find.text(l.retry), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
