import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/dashboard.dart';
import 'package:fl_clash/views/dashboard/widgets/service_faults.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/host_scaffold.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

const _portTaken = ServiceFault(
  service: FaultService.mixed,
  address: '127.0.0.1:7890',
  reason: FaultReason.addressInUse,
  message: 'Address already in use (os error 48)',
);

const _dnsFailed = ServiceFault(
  service: FaultService.dns,
  address: '0.0.0.0:1053',
  reason: FaultReason.other,
  message: 'Start DNS server error: unsupported',
);

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  Future<void> pumpBadge(WidgetTester tester) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(
          locale: Locale('en'),
          child: HostScaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: ServiceFaultsButton([_portTaken, _dnsFailed]),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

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
    String label(FaultService service, [String address = '']) => ServiceFault(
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
        FaultService.unknown: 'Other',
      },
    );
    expect(label(FaultService.dns, '0.0.0.0:53'), 'DNS server 0.0.0.0:53');
    expect(label(FaultService.parse('mesh')), 'Tailscale');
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

  testWidgets('counts the faults and explains them on a tap', (tester) async {
    await pumpBadge(tester);

    expect(find.text('2'), findsOneWidget);

    await tester.tap(find.text('2'));
    await tester.pumpAndSettle();

    for (final text in [
      'Mixed port 127.0.0.1:7890',
      'The address is already in use.',
      'DNS server 0.0.0.0:1053',
      _dnsFailed.message,
    ]) {
      expect(find.textContaining(text, findRichText: true), findsOneWidget);
    }
    expect(
      find.textContaining(_portTaken.message, findRichText: true),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the dashboard bar holds the badge only while a service is '
      'down, and keeps its edit button otherwise', (tester) async {
    await pumpDashboard(tester);

    expect(find.byTooltip('Services not started'), findsNothing);
    expect(find.byTooltip('Edit'), findsOneWidget);

    report(const [_portTaken]);
    await tester.pump();
    expect(find.byTooltip('Services not started'), findsOneWidget);

    report(const []);
    await tester.pump();
    expect(find.byTooltip('Services not started'), findsNothing);
    expect(find.byTooltip('Edit'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
