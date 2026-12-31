import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/dns_profile.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'custom_profile_fakes.dart';
import 'test_app.dart';
import 'test_profiles.dart';

const dnsProfileId = 1;

const _data = CustomProfileData(
  proxyGroups: [
    ProxyGroup(id: 1, name: 'My Group', type: GroupType.Selector),
    ProxyGroup(id: 2, name: 'A&B', type: GroupType.Selector),
  ],
  ruleTargets: {'DIRECT', 'My Group', 'A&B'},
);

Future<void> pumpDnsProfile(
  WidgetTester tester, {
  Dns dns = const Dns(),
  Set<DnsOverrideKey> keys = const {},
}) async {
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      customProfileDataProvider(dnsProfileId).overrideWithValue(_data),
      customProxiesProvider.overrideWith(() => FixedCustomProxies(const [])),
      profilesProvider.overrideWith(
        () => TestProfiles([
          Profile(
            id: dnsProfileId,
            type: ProfileType.custom,
            autoUpdateDuration: Duration.zero,
            overrides: ProfileOverrides(dns: dns, dnsOverrideKeys: keys),
          ),
        ]),
      ),
    ],
  );
  addTearDown(container.dispose);
  globalState.container = container;
  container
      .read(viewSizeProvider.notifier)
      .update((_) => const Size(1200, 1600));
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const TestApp(child: ProfileDnsView(dnsProfileId)),
    ),
  );
  await tester.pumpAndSettle();
}

ProfileOverrides dnsProfileOverrides() => globalState.container
    .read(profilesProvider)
    .getProfile(dnsProfileId)!
    .overrides;

Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder formField(String title) => find.descendant(
  of: find.ancestor(of: find.text(title), matching: find.byType(FormRow)),
  matching: find.byType(EditableText),
);

Future<void> saveForm(WidgetTester tester) => tapOn(
  tester,
  find.widgetWithText(TextButton, currentAppLocalizations.save).last,
);
