import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/run.dart' show ProfilePreview;
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/about.dart';
import 'package:fl_clash/views/config/general.dart';
import 'package:fl_clash/views/config/network.dart';
import 'package:fl_clash/views/profiles/extend/extend.dart';
import 'package:fl_clash/views/profiles/resources.dart';
import 'package:fl_clash/views/tools.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../helpers/host_scaffold.dart';
import '../helpers/mitm_fakes.dart';
import '../helpers/test_app.dart';
import '../helpers/test_database_providers.dart';
import '../helpers/test_profiles.dart';

const _size = Size(1000, 4000);

typedef _Entry = ({
  HostFeature feature,
  String name,
  Widget page,
  List<String> Function(AppLocalizations l) texts,
});

final _entries = <_Entry>[
  (
    feature: HostFeature.tailscale,
    name: 'the Tailscale entry',
    page: const ToolsView(),
    texts: (l) => [l.tailscale],
  ),
  (
    feature: HostFeature.perAppProxy,
    name: 'the per-app proxy entry',
    page: const ToolsView(),
    texts: (l) => [l.accessControl],
  ),
  (
    feature: HostFeature.minimizeOnExit,
    name: 'minimising on exit',
    page: const GeneralView(),
    texts: (l) => [l.minimizeOnExit],
  ),
  (
    feature: HostFeature.processRules,
    name: 'the process lookup',
    page: const GeneralView(),
    texts: (l) => [l.alwaysFindProcess],
  ),
  (
    feature: HostFeature.vpnHttpProxy,
    name: 'the HTTP proxy of the VPN',
    page: const HostScaffold(body: SingleChildScrollView(child: VpnSections())),
    texts: (l) => [l.systemProxy, l.bypassDomain],
  ),
  (
    feature: HostFeature.selfUpdate,
    name: 'updating the app',
    page: const AboutView(),
    texts: (l) => [l.checkUpdate, l.autoCheckUpdate, l.updateChannel],
  ),
];

void main() {
  setUpAll(() {
    globalState.packageInfo = PackageInfo(
      appName: 'FlClash',
      packageName: 'com.follow.clash',
      version: '0.0.0',
      buildNumber: '1',
    );
  });

  Future<void> pump(
    WidgetTester tester,
    Widget page,
    Set<HostFeature> features,
  ) async {
    tester.view.physicalSize = _size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final profile = Profile.normal(label: 'p').copyWith(id: 1);
    final container = ProviderContainer(
      overrides: [
        noMitmCertificate,
        hostFeaturesProvider.overrideWithValue(features),
        profilesProvider.overrideWith(() => TestProfiles([profile])),
        scriptsProvider.overrideWith(
          () => TestScripts([
            Script(id: 1, label: 's', lastUpdateTime: DateTime(2026)),
          ]),
        ),
        globalRulesProvider.overrideWith(TestGlobalRules.new),
        iconSetsProvider.overrideWith(TestIconSets.new),
        clashProvidersProvider.overrideWith(TestClashProviders.new),
        setupActionProvider.overrideWith(_IdleSetupAction.new),
        sourcePreviewProvider(1).overrideWithValue(
          const AsyncData(ProfilePreview(proxies: [], proxyGroups: [])),
        ),
        profileRulesProvider.overrideWith2((_) => _NoProfileRules()),
        profileDisabledRuleIdsProvider.overrideWith2((_) => _NoDisabledRules()),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = _size;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(child: page),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  for (final entry in _entries) {
    testWidgets('${entry.name} shows only where the host has it', (
      tester,
    ) async {
      await pump(tester, entry.page, {entry.feature});
      for (final text in entry.texts(currentAppLocalizations)) {
        expect(find.text(text), findsWidgets, reason: text);
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await pump(
        tester,
        entry.page,
        HostFeature.values.toSet()..remove(entry.feature),
      );
      for (final text in entry.texts(currentAppLocalizations)) {
        expect(find.text(text), findsNothing, reason: text);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('MITM and scripts show on every host', (tester) async {
    final l = currentAppLocalizations;
    for (final (page, text) in [
      (const ToolsView(), l.mitmModules),
      (const ProfileResourcesView(), l.script),
      (const ExtendView(profileId: 1), l.extendScript),
    ]) {
      await pump(tester, page, const {});
      expect(find.text(text), findsWidgets, reason: text);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
}

class _IdleSetupAction extends SetupAction {
  @override
  void build() {}

  @override
  void autoApplyEdits() {}
}

class _NoProfileRules extends ProfileRules {
  @override
  Stream<List<Rule>> build(int profileId) => Stream.value(const []);
}

class _NoDisabledRules extends ProfileDisabledRuleIds {
  @override
  Stream<List<int>> build(int profileId) => Stream.value(const []);
}
