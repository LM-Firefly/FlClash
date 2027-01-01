import 'dart:io';
import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/views/dashboard/widgets/profile_detail.dart';
import 'package:fl_clash/views/dashboard/widgets/profiles.dart';
import 'package:fl_clash/views/profiles/custom/custom.dart';
import 'package:fl_clash/views/profiles/custom/rules.dart';
import 'package:fl_clash/views/profiles/profiles.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/app_paths.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';
import '../../helpers/host_scaffold.dart';
import '../../helpers/shown_run.dart';

const _gib = 1024 * 1024 * 1024;

class _TestProfileRules extends ProfileRules {
  @override
  Stream<List<Rule>> build(int profileId) => Stream.value(const []);
}

class _TestProxyGroups extends ProxyGroups {
  @override
  Stream<List<ProxyGroup>> build(int profileId) => Stream.value(const []);
}

class _IdleSetupAction extends SetupAction {
  @override
  void autoApplyEdits() {}
}

ExternalProvider _provider(String name, String type, int count) =>
    ExternalProvider(
      name: name,
      type: type,
      count: count,
      vehicleType: 'HTTP',
      updateAt: DateTime(2026),
    );

Profile _profile(
  int id, {
  SubscriptionInfo? info,
  ProfileType type = ProfileType.file,
}) => Profile(
  id: id,
  label: 'P$id',
  type: type,
  url: 'https://sub$id.example.com/link',
  autoUpdateDuration: Duration.zero,
  lastUpdateDate: DateTime.now().subtract(const Duration(minutes: 5)),
  subscriptionInfo: info,
);

void main() {
  late ProviderContainer container;

  setUpAll(() async {
    final home = Directory.systemTemp.createTempSync('profiles_card');
    addTearDown(() => home.deleteSync(recursive: true));
    await useAppPaths(home);
  });

  void setUpProfiles(
    List<Profile> profiles, {
    List<Override> overrides = const [],
  }) {
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles(profiles)),
        viewSizeProvider.overrideWithBuild((_, _) => const Size(1200, 1000)),
        runStateProvider.overrideWith(ShownRun.new),
        ...overrides,
      ],
    );
    globalState.container = container;
    container.listen(currentProfileIdProvider, (_, _) {});
    container.read(currentProfileIdProvider.notifier).value =
        profiles.firstOrNull?.id;
    addTearDown(container.dispose);
  }

  Future<void> pumpCard(
    WidgetTester tester, {
    Widget card = const ProfilesCard(),
    double width = 360,
    Locale? locale,
  }) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          locale: locale,
          child: HostScaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: width, child: card),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> pumpDesktopCard(WidgetTester tester) => pumpCard(
    tester,
    card: const DashboardDensityScope(
      density: DashboardDensity.standard,
      scale: 1,
      child: SizedBox(height: 176, child: ProfilesCard()),
    ),
    width: 300,
  );

  Finder label(String text) => find.text(text, findRichText: true);

  testWidgets('offers to add a profile without profiles', (tester) async {
    setUpProfiles([]);
    for (final pump in [
      () => pumpCard(tester),
      () => pumpDesktopCard(tester),
    ]) {
      await pump();

      expect(label('No Profile yet'), findsOneWidget);
      expect(find.byTooltip('Switch profile'), findsNothing);
      await tester.tap(find.widgetWithText(TonalButton, 'Add profile'));
      await tester.pumpAndSettle();
      expect(find.byType(ProfilesView), findsOneWidget);

      Navigator.of(tester.element(find.byType(ProfilesView))).pop();
      await tester.pumpAndSettle();
    }
  });

  SubscriptionInfo quota({int total = 100, bool expires = true}) =>
      SubscriptionInfo(
        upload: _gib,
        download: 41 * _gib,
        total: total * _gib,
        expire: expires
            ? DateTime.now()
                      .add(const Duration(days: 30, hours: 1))
                      .millisecondsSinceEpoch ~/
                  1000
            : 0,
      );

  void expectOnOneRow(WidgetTester tester, Finder start, Finder end) {
    final (from, to) = (tester.getRect(start), tester.getRect(end));
    expect(to.center.dy, moreOrLessEquals(from.center.dy, epsilon: 1));
    expect(to.left, greaterThan(from.right));
  }

  testWidgets('the phone card is as tall without a profile as with one', (
    tester,
  ) async {
    for (final profiles in [
      <Profile>[],
      [_profile(1, type: ProfileType.url, info: quota())],
      [_profile(1)],
    ]) {
      setUpProfiles(profiles);
      // Wide enough that the test font does not shrink the counts.
      await pumpCard(tester, width: 600);

      expect(tester.getSize(find.byType(ProfilesCard)).height, 151);
    }
  });

  for (final (density, height, width) in [
    (DashboardDensity.mobile, null, 360.0),
    (DashboardDensity.standard, 176.0, 300.0),
    (DashboardDensity.compact, 152.0, 220.0),
  ]) {
    Future<void> pumpAt(WidgetTester tester, {double? narrow}) => pumpCard(
      tester,
      card: DashboardDensityScope(
        density: density,
        scale: 1,
        child: SizedBox(height: height, child: const ProfilesCard()),
      ),
      width: narrow ?? width,
    );

    testWidgets('a ${density.name} card with a quota shows the traffic and '
        'the days left', (tester) async {
      setUpProfiles([
        _profile(1, type: ProfileType.url, info: quota()),
        _profile(2),
      ]);
      await pumpAt(tester);

      expect(label('P1'), findsOneWidget);
      expect(label('P2'), findsNothing);
      expectOnOneRow(
        tester,
        find.text('42 GB / 100 GB'),
        find.text('30 days left'),
      );
      expect(find.text('Groups'), findsNothing);
      expect(find.byTooltip('Update'), findsOneWidget);
      expect(find.byTooltip('Switch profile'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a ${density.name} card without a quota shows the counts, '
        'and the days left beside the name', (tester) async {
      setUpProfiles([_profile(1, info: quota(total: 0))]);
      await pumpAt(tester);

      expectOnOneRow(tester, label('P1'), find.text('30 days left'));
      expect(find.text('Groups'), findsOneWidget);
      expect(find.textContaining(' GB'), findsNothing);
      expect(find.byTooltip('Update'), findsNothing);
      expect(find.byTooltip('Switch profile'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a ${density.name} card names no days without an expiry', (
      tester,
    ) async {
      setUpProfiles([_profile(1, info: quota(expires: false))]);
      await pumpAt(tester);

      expect(find.text('42 GB / 100 GB'), findsOneWidget);
      expect(find.textContaining('left'), findsNothing);
    });
  }

  testWidgets('the button beside the name switches the profile in a sheet', (
    tester,
  ) async {
    setUpProfiles([for (var id = 1; id <= 3; id++) _profile(id)]);
    await pumpDesktopCard(tester);

    expect(label('P1'), findsOneWidget);
    await tester.tap(find.byTooltip('Switch profile'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilesView), findsOneWidget);
    await tester.tap(label('P3').last);
    await tester.pumpAndSettle();

    expect(container.read(currentProfileIdProvider), 3);
    expect(find.byType(ProfileDetailSheet), findsNothing);
  });

  void applyCounts(({int groups, int proxies, int rules}) counts) =>
      (container.read(runStateProvider.notifier) as ShownRun).show({
        'applied': {
          'state': 'profile',
          'id': container.read(currentProfileIdProvider),
          'summary': {
            'groups': counts.groups,
            'proxies': counts.proxies,
            'rules': counts.rules,
            'mitm': false,
            'tailscale': false,
          },
        },
      });

  /// What the last apply recorded of a profile with one group, two proxies
  /// and three rules.
  void recordAppliedCounts() => applyCounts((groups: 1, proxies: 2, rules: 3));

  void expectAlignedStats(WidgetTester tester, List<Finder> values) {
    final card = find.byType(ProfilesCard);
    final context = tester.element(card);
    final l10n = context.appLocalizations;
    final labels = [
      l10n.proxyGroupsShort,
      l10n.proxies,
      l10n.rules,
    ].map(find.text).toList();
    final density = DashboardDensityScope.of(context);
    final bounds = dashboardCardPadding(
      density,
    ).deflateRect(tester.getRect(card));
    final blocks = [
      for (var i = 0; i < labels.length; i++)
        tester.getRect(labels[i]).expandToInclude(tester.getRect(values[i])),
    ];
    expect(blocks.first.left, closeTo(bounds.left, 0.01));
    expect(blocks[1].center.dx, closeTo(bounds.center.dx, 0.01));
    expect(blocks.last.right, closeTo(bounds.right, 0.01));
    final widths = [
      for (var i = 0; i < labels.length; i++)
        math.max(
          tester.getSize(labels[i]).width,
          tester.getSize(values[i]).width,
        ),
    ];
    final naturalWidth =
        2 * math.max(widths.first, widths.last) + widths[1] + 16;
    final scale = math.min(1.0, bounds.width / naturalWidth);
    if (density == DashboardDensity.mobile) {
      final row = find.ancestor(
        of: labels.first,
        matching: find.byType(FittedBox),
      );
      final height =
          tester.getSize(labels.first).height +
          tester.getSize(values.first).height;
      expect(tester.getSize(row).height, closeTo(height * scale, 0.01));
    }
    for (final row in [labels, values]) {
      final cells = row.map(tester.getRect).toList();
      expect(cells.first.right, lessThan(cells[1].left));
      expect(cells[1].right, lessThan(cells.last.left));
      double? baseline;
      for (final cell in row) {
        final box = tester.renderObject<RenderBox>(cell);
        if (box is RenderParagraph) {
          expect(box.didExceedMaxLines, isFalse);
          final dy = box.getDryBaseline(
            box.constraints,
            TextBaseline.alphabetic,
          )!;
          final y = box.localToGlobal(Offset(0, dy)).dy;
          baseline ??= y;
          expect(y, closeTo(baseline, 0.01));
        }
      }
    }
    for (var i = 0; i < labels.length; i++) {
      final label = tester.getRect(labels[i]);
      final value = tester.getRect(values[i]);
      double edge(Rect rect) => [rect.left, rect.center.dx, rect.right][i];
      expect(edge(value), closeTo(edge(label), 0.01));
      expect(blocks[i].width, closeTo(widths[i] * scale, 0.01));
      expect(value.top, greaterThanOrEqualTo(bounds.top - 0.01));
      expect(value.bottom, lessThanOrEqualTo(label.top + 0.01));
      expect(label.bottom, lessThanOrEqualTo(bounds.bottom + 0.01));
    }
  }

  double firstFourColumnWidth(double scale) =>
      (860 * scale - 16 - 24 - 3 * 16) / 4;

  for (final (density, width, scale) in [
    (DashboardDensity.mobile, 360.0, 1.0),
    (DashboardDensity.standard, 560.0, 1.0),
    (DashboardDensity.compact, 220.0, 1.0),
    (DashboardDensity.compact, firstFourColumnWidth(1), 1.0),
    (
      DashboardDensity.compact,
      firstFourColumnWidth(maxTextScale),
      maxTextScale,
    ),
    (DashboardDensity.mobile, 288.0, maxTextScale),
    (DashboardDensity.mobile, 288.0, 1.5),
  ]) {
    for (final language in ['en', 'es', 'fr', 'ja', 'ko', 'ru', 'zh']) {
      testWidgets(
        'spreads profile counts in $language at $width and ${scale}x',
        (tester) async {
          setUpProfiles([_profile(1)]);
          applyCounts((groups: 4, proxies: 98765, rules: 1234567));
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await pumpCard(
            tester,
            locale: Locale(language),
            width: width,
            card: DashboardDensityScope(
              density: density,
              scale: scale,
              child: SizedBox(
                height: density.isDesktop
                    ? DashboardRowHeights(density, scale).middle
                    : null,
                child: const ProfilesCard(),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          expectAlignedStats(tester, [
            for (final count in [4, 98765, 1234567])
              find.text(dashboardCount(count)),
          ]);
          if (density == DashboardDensity.standard && language == 'en') {
            final label = find.text('Proxies');
            expect(
              tester.getRect(label).height,
              closeTo(tester.getSize(label).height, 0.01),
            );
          }
        },
      );
    }
  }

  testWidgets('counts wait for the last apply to record them', (tester) async {
    setUpProfiles([_profile(1)]);
    Iterable<String> spokenStats() => tester.semantics
        .simulatedAccessibilityTraversal()
        .expand((node) => node.label.split('\n'))
        .skipWhile((label) => label != 'P1')
        .skip(1)
        .where((label) => label.isNotEmpty);

    await pumpDesktopCard(tester);
    expect(find.text('—'), findsNWidgets(3));
    expect(spokenStats(), ['—', 'Groups', '—', 'Proxies', '—', 'Rules']);
    expectAlignedStats(tester, [
      for (var i = 0; i < 3; i++) find.text('—').at(i),
    ]);

    applyCounts((groups: 4, proxies: 2048, rules: 9));
    container.read(groupsProvider.notifier).value = [
      const Group(type: GroupType.Selector, name: 'G1'),
    ];
    await tester.pump();

    expectAlignedStats(tester, [
      find.text('4'),
      find.text(dashboardCount(2048)),
      find.text('9'),
    ]);
    expect(spokenStats(), ['4', 'Groups', '2,048', 'Proxies', '9', 'Rules']);
    expect(find.text(dashboardCount(2048)), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a card without a quota counts what the last apply recorded', (
    tester,
  ) async {
    setUpProfiles(
      [_profile(1)],
      overrides: [
        providersProvider.overrideWithBuild(
          (_, _) => [_provider('nodes', 'Proxy', 5)],
        ),
      ],
    );
    recordAppliedCounts();
    await pumpDesktopCard(tester);

    for (final (title, value) in [
      ('Groups', '1'),
      ('Proxies', '7'),
      ('Rules', '3'),
    ]) {
      expect(
        find.descendant(
          of: find
              .ancestor(of: find.text(title), matching: find.byType(Column))
              .first,
          matching: find.text(value),
        ),
        findsOneWidget,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a narrow card shrinks the traffic and never cuts it', (
    tester,
  ) async {
    setUpProfiles([_profile(1, info: quota())]);
    await pumpCard(tester, width: 170);

    final traffic = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text('42 GB / 100 GB'),
        matching: find.byType(RichText),
      ),
    );
    expect(traffic.didExceedMaxLines, isFalse);
    expect(
      tester.getRect(find.text('42 GB / 100 GB')).width,
      lessThan(traffic.size.width),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping the card opens the details', (tester) async {
    setUpProfiles([_profile(1)]);
    await pumpCard(tester);
    await tester.tap(label('P1'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(ProfileDetailSheet), findsOneWidget);
  });

  testWidgets('tapping a custom profile edits it in a sheet, built as it '
      'opens', (tester) async {
    final profile = Profile.custom(label: 'mine');
    setUpProfiles(
      [profile],
      overrides: [
        profileRulesProvider.overrideWith2((_) => _TestProfileRules()),
        proxyGroupsProvider.overrideWith2((_) => _TestProxyGroups()),
        customProfileDataProvider(
          profile.id,
        ).overrideWithValue(const CustomProfileData(ruleTargets: {'DIRECT'})),
        setupActionProvider.overrideWith(_IdleSetupAction.new),
      ],
    );
    await pumpCard(tester);

    await tester.tap(label('mine'));
    await tester.pump();
    await tester.pump(arrivalHoldLimit ~/ 2);
    expect(find.byType(CustomProfileView), findsOneWidget);
    expect(find.byType(ActivityIndicator), findsNothing);
    expect(find.text('Rule'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(CustomProfileView),
        matching: find.byType(Card),
      ),
      findsWidgets,
    );
    expect(find.byType(NullStatus), findsOneWidget);
    expect(find.byType(ProfileDetailSheet), findsNothing);
    final sheet = find.byType(NestedPagedSheet);
    expect(
      find.descendant(of: sheet, matching: find.byType(CustomProfileView)),
      findsOneWidget,
    );

    await tester.tap(
      find.ancestor(of: find.text('Rule'), matching: find.byType(Card)),
    );
    await tester.pumpAndSettle();

    expect(
      ModalRoute.of(tester.element(find.byType(CustomRulesView))),
      isA<PagedSheetRoute<void>>(),
    );
  });

  test('counts provider proxies but not provider rules', () {
    final stats = profileStatsOf(
      const AppliedSummary(groups: 2, proxies: 1, rules: 1, mitm: false),
      [_provider('nodes', 'Proxy', 4), _provider('ads', 'Rule', 900)],
    );

    expect(stats, (groups: 2, proxies: 5, rules: 1));
  });
}
