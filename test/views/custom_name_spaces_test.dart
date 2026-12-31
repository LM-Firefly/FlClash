import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/custom/custom_proxy_edit.dart';
import 'package:fl_clash/views/profiles/custom/groups.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/core_mocks.dart';
import '../helpers/custom_profile_fakes.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _SavedProxyGroups extends EmptyProxyGroups {
  final saved = <ProxyGroup>[];

  @override
  Future<void> put(ProxyGroup proxyGroup) async => saved.add(proxyGroup);
}

void main() {
  setUpAll(() {
    loadAppLocalizations(const Locale('en'));
    registerFallbackValue(<Map<String, dynamic>>[]);
    registerFallbackValue(<String>[]);
  });

  const profileId = 1;
  late _SavedProxyGroups groups;
  late RecordingCustomProxies proxies;

  /// Opens [form] over a page, has [edit] change it, and saves it.
  Future<void> save(
    WidgetTester tester,
    void Function(BuildContext context) form,
    void Function(ProviderContainer form) edit,
  ) async {
    const size = Size(1400, 1000);
    setTestView(tester, size);
    groups = _SavedProxyGroups();
    proxies = RecordingCustomProxies();
    final mocks = coreMocks();
    when(
      () => mocks.api.validateProxies(any()),
    ).thenAnswer((_) async => const {});
    when(
      () => mocks.api.validateFilters(any()),
    ).thenAnswer((_) async => const {});
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        profilesProvider.overrideWith(TestProfiles.new),
        customProxiesProvider.overrideWith(() => proxies),
        customGroupNamesProvider.overrideWith((_) => Stream.value(const {})),
        proxyGroupsProvider.overrideWith2((_) => groups),
        customProfileDataProvider(
          profileId,
        ).overrideWithValue(const CustomProfileData(ruleTargets: {'DIRECT'})),
        setupActionProvider.overrideWith(RecordingSetupAction.new),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = size;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Builder(
            builder: (context) => GestureDetector(
              onTap: () => form(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    edit(
      ProviderScope.containerOf(
        tester.element(find.bySubtype<NestedFormSheet<Object?>>()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(currentAppLocalizations.save));
    await tester.pumpAndSettle();
  }

  testWidgets('a group is saved without the spaces around its name', (
    tester,
  ) async {
    const group = ProxyGroup(
      id: 100,
      profileId: profileId,
      name: 'Group',
      type: GroupType.Selector,
      proxies: ['DIRECT'],
    );
    await save(
      tester,
      (context) => showNestedFormSheet<ProxyGroup>(
        context: context,
        profileId: profileId,
        overrides: [proxyGroupProvider.overrideWithBuild((_, _) => group)],
        currentOf: (ref) => ref.read(proxyGroupProvider),
        formBuilder: (_) => const EditProxyGroupView(),
      ),
      (form) => form
          .read(proxyGroupProvider.notifier)
          .update((group) => group.copyWith(name: ' My Group ')),
    );
    expect(groups.saved.single.name, 'My Group');
  });

  testWidgets('a proxy is saved without the spaces around its name', (
    tester,
  ) async {
    const proxy = CustomProxy(
      id: 1,
      definition: {
        'name': 'Mine',
        'type': 'socks5',
        'server': 'a.example',
        'port': 1080,
      },
    );
    await save(
      tester,
      (context) => showNestedFormSheet<CustomProxy>(
        context: context,
        profileId: null,
        overrides: [customProxyProvider.overrideWithBuild((_, _) => proxy)],
        currentOf: (ref) => ref.read(customProxyProvider),
        formBuilder: (_) => const EditCustomProxyView(),
      ),
      (form) => form.read(customProxyProvider.notifier).value = proxy.copyWith(
        definition: {...proxy.definition, 'name': ' Yours '},
      ),
    );
    expect(proxies.saved.single.name, 'Yours');
  });

  testWidgets('a Cloudflare MASQUE node is saved as it was opened', (
    tester,
  ) async {
    const proxy = CustomProxy(
      id: 1,
      definition: {
        'name': 'Mine',
        'type': 'masque',
        'server': 'a.example',
        'port': 443,
        'private-key': 'device',
        'public-key': 'endpoint',
        'ip': '172.16.0.2',
        'network': 'h3-l4proxy',
        'skip-cert-verify': true,
        'name-cert-verify': 'b.example',
        'x-unknown': [1],
      },
    );
    await save(
      tester,
      (context) => showNestedFormSheet<CustomProxy>(
        context: context,
        profileId: null,
        overrides: [customProxyProvider.overrideWithBuild((_, _) => proxy)],
        currentOf: (ref) => ref.read(customProxyProvider),
        formBuilder: (_) => const EditCustomProxyView(),
      ),
      (_) {},
    );
    expect(proxies.saved.single.definition, proxy.definition);
  });

  testWidgets('a VMess node is saved without an alterId', (tester) async {
    const proxy = CustomProxy(
      id: 1,
      definition: {
        'name': 'Mine',
        'type': 'vmess',
        'server': 'a.example',
        'port': 443,
        'uuid': '11111111-2222-3333-4444-555555555555',
        'cipher': 'auto',
        'alterId': 0,
      },
    );
    await save(
      tester,
      (context) => showNestedFormSheet<CustomProxy>(
        context: context,
        profileId: null,
        overrides: [customProxyProvider.overrideWithBuild((_, _) => proxy)],
        currentOf: (ref) => ref.read(customProxyProvider),
        formBuilder: (_) => const EditCustomProxyView(),
      ),
      (form) => form
          .read(customProxyProvider.notifier)
          .update((proxy) => proxy.withField(ProxyField.alterId, null)),
    );
    final saved = proxies.saved.single;
    expect(saved.definition, {...proxy.definition}..remove('alterId'));
    expect(saved.requiredKeys, {'server', 'port', 'uuid', 'cipher'});
  });
}
