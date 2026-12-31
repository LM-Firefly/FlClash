import 'package:fl_clash/common/system.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('each operating system maps to its host kind', () {
    expect(
      {
        for (final os in [
          'android',
          'windows',
          'macos',
          'linux',
          'ios',
          'ohos',
        ])
          os: HostKind.of(os),
      },
      {
        'android': HostKind.android,
        'windows': HostKind.desktop,
        'macos': HostKind.desktop,
        'linux': HostKind.desktop,
        'ios': HostKind.tunnelExtension,
        'ohos': HostKind.tunnelExtension,
      },
    );
  });

  test('the dashboard knows every operating system a host kind has', () {
    const systems = ['android', 'windows', 'macos', 'linux', 'ios', 'ohos'];
    expect({
      for (final os in systems) SupportPlatform.of(os),
    }, SupportPlatform.values.toSet());
    expect({
      for (final os in systems)
        if (HostKind.of(os) == HostKind.desktop) SupportPlatform.of(os),
    }, desktopPlatforms.toSet());
  });

  test('an extension host offers only what its system does', () {
    expect(HostFeature.of(HostKind.tunnelExtension), {
      HostFeature.tailscale,
      HostFeature.vpnHttpProxy,
    });
    expect(HostFeature.of(HostKind.tunnelExtension, isOhos: true), {
      HostFeature.tailscale,
    });
  });

  test('the four platforms keep every page they had', () {
    expect(HostFeature.of(HostKind.android), HostFeature.values.toSet());
    expect(
      HostFeature.values.toSet().difference(HostFeature.of(HostKind.desktop)),
      {HostFeature.perAppProxy, HostFeature.vpnHttpProxy},
    );
  });

  test('a rule on the process is matched where processes are looked up', () {
    List<RuleAction> matched(Set<HostFeature> features) => [
      for (final action in RuleAction.values)
        if (action.matchedOn(features)) action,
    ];

    expect(matched({HostFeature.processRules}), RuleAction.values);
    expect(RuleAction.values.toSet().difference(matched(const {}).toSet()), {
      RuleAction.PROCESS_PATH,
      RuleAction.PROCESS_PATH_REGEX,
      RuleAction.PROCESS_PATH_WILDCARD,
      RuleAction.PROCESS_NAME,
      RuleAction.PROCESS_NAME_REGEX,
      RuleAction.PROCESS_NAME_WILDCARD,
      RuleAction.UID,
    });
  });

  test('an unknown operating system is no host kind', () {
    expect(() => HostKind.of('fuchsia'), throwsUnsupportedError);
  });
}
