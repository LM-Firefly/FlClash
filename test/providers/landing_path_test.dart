import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/generated/host_api.dart' show Moved;
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/host.dart';
import '../helpers/landings.dart';

const _plain = Proxy(name: 'plain', type: 'Shadowsocks');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTemporaryAppPaths();

  Future<ProxyPath Function()> pathOf(
    String name, {
    required bool isGroup,
    required ProfileOverrides overrides,
    required List<Group> groups,
    required List<Landing> Function() landings,
    List<CustomProxy> own = const [homeProxy],
  }) async {
    final container = landingContainer(
      overrides: overrides,
      groups: groups,
      own: own,
      landings: landings,
    );
    addTearDown(container.dispose);
    final path = container.listen(
      proxyPathProvider(name, isGroup: isGroup),
      (_, _) {},
    );
    await pumpEventQueue();
    return path.read;
  }

  test('a front that shares its name with a proxy of the profile is followed '
      'and tested as the one the Core dials', () async {
    final path = await pathOf(
      'exit',
      isGroup: false,
      overrides: const ProfileOverrides(
        dialerProxies: {'exit': LinkedProxy(proxy: 1, name: 'same')},
      ),
      own: const [
        CustomProxy(id: 1, definition: {'name': 'same', 'type': 'socks5'}),
      ],
      groups: [
        landingGroup('G', const [
          Proxy(name: 'exit', type: 'Trojan', dialerProxy: 'same 2'),
          Proxy(name: 'same', type: 'Vmess', dialerProxy: 'plain'),
          _plain,
        ]),
      ],
      landings: () => [landing('same', 'exit', kind: LinkKind.exit)],
    );

    expect(
      [for (final hop in path().hops) (hop.name, hop.tests, hop.type)],
      [('same', 'same 2', 'socks5'), ('exit', 'exit', 'Trojan')],
    );
    expect(path().status, PathStatus.whole);
    expect(path().canTest, isTrue);
  });

  test(
    'a break further along the path cuts all that goes through it',
    () async {
      for (final (name, isGroup) in [('G', true), ('exit', false)]) {
        final path = await pathOf(
          name,
          isGroup: isGroup,
          overrides: const ProfileOverrides(
            landingProxies: {'G': LinkedProxy(proxy: 1, name: 'Home')},
            dialerProxies: {
              'exit': LinkedProxy(name: 'middle'),
              'middle': LinkedProxy(proxy: 9, name: 'lost'),
            },
          ),
          groups: [
            landingGroup('G', const [
              Proxy(name: 'exit', type: 'Trojan', dialerProxy: 'middle'),
              Proxy(name: 'middle', type: 'Vmess', dialerProxy: 'REJECT'),
            ]),
          ],
          landings: () => [
            landing('G', 'Home'),
            landing('middle', 'exit', kind: LinkKind.exit),
            landing(
              'lost',
              'middle',
              kind: LinkKind.exit,
              frontFault: LandingFault.deleted,
            ),
          ],
        );

        expect(path().status, PathStatus.cut, reason: name);
        expect(path().cutAt, 'middle', reason: name);
        expect(path().canTest, isFalse, reason: name);
      }
    },
  );

  test('a path is not tested while the profile cannot be read', () async {
    final path = await pathOf(
      'exit',
      isGroup: false,
      overrides: const ProfileOverrides(
        landingProxies: {'G': LinkedProxy(proxy: 1, name: 'Home')},
      ),
      groups: [
        landingGroup('G', const [
          Proxy(name: 'exit', type: 'Trojan', dialerProxy: 'plain'),
          _plain,
        ]),
      ],
      landings: () => throw const FormatException('unread'),
    );

    expect(path().hops.map((hop) => hop.tests), ['plain', 'exit']);
    expect(path().status, PathStatus.unread);
    expect(path().canTest, isFalse);
  });

  Landing swapped({LandingFault? exitFault}) => landing(
    'A',
    'Home',
    kind: LinkKind.front,
    moved: const Moved(name: 'A (via)', type: 'Shadowsocks', dialerProxy: 'C'),
    exitFault: exitFault,
  );
  const exits = ProfileOverrides(
    proxyExits: {'A': LinkedProxy(proxy: 1, name: 'Home')},
  );
  final around = [
    landingGroup('G', const [
      Proxy(name: 'A', type: 'Socks5', dialerProxy: 'A (via)'),
      Proxy(name: 'B', type: 'Trojan', dialerProxy: 'A (via)'),
      Proxy(name: 'C', type: 'Vmess'),
    ]),
  ];

  test(
    'a proxy that gave its place to an exit is shown by the name it had, and '
    'one that dials through it goes past the exit',
    () async {
      for (final (name, isGroup, hops) in [
        ('G', true, [('C', 'C'), ('A', 'A (via)'), ('Home', 'A')]),
        ('A', false, [('C', 'C'), ('A', 'A (via)'), ('Home', 'A')]),
        ('B', false, [('C', 'C'), ('A', 'A (via)'), ('B', 'B')]),
      ]) {
        final path = await pathOf(
          name,
          isGroup: isGroup,
          overrides: exits,
          groups: around,
          landings: () => [swapped()],
        );
        expect([for (final hop in path().hops) (hop.name, hop.tests)], hops);
        expect(path().status, PathStatus.whole, reason: name);
      }
    },
  );

  test('a proxy whose exit is no more is cut', () async {
    final path = await pathOf(
      'A',
      isGroup: false,
      overrides: exits,
      groups: around,
      landings: () => [swapped(exitFault: LandingFault.deleted)],
    );
    expect(path().status, PathStatus.cut);
    expect(path().cutAt, 'A');
    expect(path().hops.last.fault, LandingFault.deleted);
  });

  test('the landings are asked for again once the script changes', () async {
    final store = await useTestHost();
    Script script(int second) => Script(
      id: 5,
      label: 'Script',
      lastUpdateTime: DateTime.utc(2026, 1, 1, 0, 0, second),
    );
    await store.putScripts([script(0)]);
    await store.putProfiles([
      const Profile(
        id: 1,
        scriptId: 5,
        autoUpdateDuration: Duration.zero,
        overrides: ProfileOverrides(
          landingProxies: {'G': LinkedProxy(proxy: 1, name: 'Home')},
        ),
      ),
    ]);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(landingsProvider(1), (_, _) {});
    container.listen(landingChoicesProvider(1), (_, _) {});
    List<int> asked() => [
      store.given('run.landings').length,
      store.given('run.landing_choices').length,
    ];
    await pumpEventQueue();
    expect(asked(), everyElement(isPositive));

    final before = asked();
    await store.putScripts([script(1)]);
    await pumpEventQueue();
    expect(asked(), [before.first + 1, before.last + 1]);
  });

  test('a group names the type of the proxy it exits by, and its own only as a '
      'front', () async {
    for (final (overrides, types) in [
      (const ProfileOverrides(), ['Shadowsocks', 'Trojan']),
      (
        const ProfileOverrides(
          landingProxies: {'G': LinkedProxy(proxy: 1, name: 'Home')},
        ),
        ['Shadowsocks', 'Selector', 'socks5'],
      ),
    ]) {
      final path = await pathOf(
        'G',
        isGroup: true,
        overrides: overrides,
        groups: [
          landingGroup('G', const [
            Proxy(name: 'exit', type: 'Trojan', dialerProxy: 'plain'),
            _plain,
          ]),
        ],
        landings: () => [
          if (overrides.landingProxies.isNotEmpty) landing('G', 'Home'),
        ],
      );
      expect(path().hops.map((hop) => hop.type), types);
    }
  });

  group('the mark', () {
    ({
      PathStatus? Function(String name, {bool isGroup}) markOf,
      ProviderContainer container,
    })
    marksOf({
      ProfileOverrides overrides = const ProfileOverrides(),
      Landing? made,
      String? dialer,
    }) {
      final container = landingContainer(
        overrides: overrides,
        groups: [
          landingGroup('Outer', const [Proxy(name: 'G', type: 'Selector')]),
          landingGroup('G', [
            Proxy(name: 'exit', type: 'Trojan', dialerProxy: dialer),
            _plain,
          ]),
        ],
        landings: () => [?made],
      );
      addTearDown(container.dispose);
      return (
        markOf: (name, {isGroup = false}) => container
            .listen(ownPathStatusProvider(name, isGroup: isGroup), (_, _) {})
            .read(),
        container: container,
      );
    }

    for (final (from, overrides, made, dialer) in [
      (
        'an exit set for it',
        const ProfileOverrides(
          proxyExits: {'exit': LinkedProxy(proxy: 1, name: 'Home')},
        ),
        landing(
          'exit',
          'Home',
          kind: LinkKind.front,
          moved: const Moved(name: 'exit (via)', type: 'Trojan'),
        ),
        null,
      ),
      (
        'a front set for it',
        const ProfileOverrides(
          dialerProxies: {'exit': LinkedProxy(name: 'plain')},
        ),
        landing('plain', 'exit', kind: LinkKind.exit),
        null,
      ),
      ('a front the profile gave it', const ProfileOverrides(), null, 'plain'),
    ]) {
      test('is on a proxy with $from, and on no group that picked it, itself '
          'or through another', () async {
        final (:markOf, :container) = marksOf(
          overrides: overrides,
          made: made,
          dialer: dialer,
        );
        markOf('exit');
        await pumpEventQueue();

        expect(markOf('exit'), PathStatus.whole);
        expect(markOf('plain'), isNull);
        expect(container.read(hasGroupPathProvider), isFalse);
        for (final group in ['G', 'Outer']) {
          final path = proxyPathProvider(group, isGroup: true);
          expect(markOf(group, isGroup: true), isNull, reason: group);
          expect(container.read(path.exists), isFalse, reason: group);
          expect(container.read(path).status, PathStatus.whole, reason: group);
        }
      });
    }

    test('is on a group with an exit of its own, and neither on what it picked '
        'nor on a group that picked it', () async {
      final (:markOf, :container) = marksOf(
        overrides: const ProfileOverrides(
          landingProxies: {'G': LinkedProxy(proxy: 1, name: 'Home')},
        ),
        made: landing('G', 'Home'),
      );
      container.listen(hasGroupPathProvider, (_, _) {});
      await pumpEventQueue();

      expect(markOf('G', isGroup: true), PathStatus.whole);
      expect(container.read(hasGroupPathProvider), isTrue);
      expect(markOf('Outer', isGroup: true), isNull);
      expect(markOf('exit'), isNull);
    });
  });

  test(
    'a proxy that gave its place to an exit is copied to the local ones, and '
    'named in a notice, by the name it had',
    () async {
      await (await useTestHost()).putProxies([homeProxy]);
      final mocks = coreMocks();
      when(() => mocks.api.proxyDefinition('A (via)')).thenAnswer(
        (_) async => {'name': 'A (via)', 'type': 'ss', 'standalone': true},
      );
      final container = landingContainer(
        overrides: const ProfileOverrides(
          proxyExits: {'A': LinkedProxy(proxy: 1, name: 'Home')},
        ),
        landings: () => [
          landing(
            'A',
            'Home',
            kind: LinkKind.front,
            moved: const Moved(name: 'A (via)', type: 'ss'),
          ),
        ],
        others: [coreHandlerProvider.overrideWithValue(mocks.controller)],
      );
      addTearDown(container.dispose);
      final action = container.read(proxiesActionProvider.notifier);

      await action.addToLocalProxies('A');

      expect((await host.client.customProxies()).last.definition, {
        'name': 'A',
        'type': 'ss',
      });
      expect(await action.knownNameOf('A (via)'), 'A');
      expect(await action.knownNameOf('Home'), 'Home');
    },
  );
}
