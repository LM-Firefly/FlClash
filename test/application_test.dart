import 'package:fl_clash/application.dart';
import 'package:fl_clash/common/system.dart';
import 'package:fl_clash/manager/hotkey_manager.dart';
import 'package:fl_clash/manager/manager.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _leaf = SizedBox.shrink();

Widget? _childOf(Widget widget) {
  return switch (widget) {
    AppEnvManager(:final child) => child,
    LocaleManager(:final child) => child,
    ThemeManager(:final child) => child,
    WindowManager(:final child) => child,
    DesktopManager(:final child) => child,
    HotKeyManager(:final child) => child,
    NetworkManager(:final child) => child,
    PasswordManager(:final child) => child,
    AndroidManager(:final child) => child,
    AppStateManager(:final child) => child,
    CoreManager(:final child) => child,
    LeaveManager(:final child) => child,
    WindowHeaderContainer(:final child) => child,
    VpnManager(:final child) => child,
    _ => null,
  };
}

List<Type> _chainFrom(Widget root) {
  final types = <Type>[];
  Widget? current = root;
  while (current != null && current is! SizedBox) {
    types.add(current.runtimeType);
    current = _childOf(current);
  }
  return types;
}

Widget? _innermostChildOf(Widget root) {
  Widget? current = root;
  Widget? previous;
  while (current != null && current is! SizedBox) {
    previous = current;
    current = _childOf(current);
  }
  return current ?? previous;
}

Widget _stack(HostKind host) {
  return buildManagerStack(
    host: host,
    onConnectivityChanged: (_) async {},
    child: _leaf,
  );
}

void main() {
  test('the desktop manager stack nests in ownership order', () {
    expect(_chainFrom(_stack(HostKind.desktop)), [
      AppEnvManager,
      LocaleManager,
      ThemeManager,
      WindowManager,
      DesktopManager,
      HotKeyManager,
      PasswordManager,
      AppStateManager,
      CoreManager,
      NetworkManager,
      LeaveManager,
      WindowHeaderContainer,
    ]);
  });

  test('the mobile manager stack nests in ownership order', () {
    expect(_chainFrom(_stack(HostKind.android)), [
      AppEnvManager,
      LocaleManager,
      ThemeManager,
      AndroidManager,
      AppStateManager,
      CoreManager,
      NetworkManager,
      VpnManager,
    ]);
  });

  test('desktop-only managers never appear on mobile', () {
    final mobile = _chainFrom(_stack(HostKind.android));

    expect(
      mobile,
      isNot(
        anyOf(
          contains(WindowManager),
          contains(DesktopManager),
          contains(HotKeyManager),
          contains(WindowHeaderContainer),
        ),
      ),
    );
  });

  test('mobile-only managers never appear on desktop', () {
    final desktop = _chainFrom(_stack(HostKind.desktop));

    expect(
      desktop,
      isNot(anyOf(contains(AndroidManager), contains(VpnManager))),
    );
  });

  test('a tunnel extension host nests the VPN alone of the host managers', () {
    expect(_chainFrom(_stack(HostKind.tunnelExtension)), [
      AppEnvManager,
      LocaleManager,
      ThemeManager,
      AppStateManager,
      CoreManager,
      VpnManager,
    ]);
  });

  test('Core is mounted before the connectivity callback can fire', () {
    for (final host in [HostKind.desktop, HostKind.android]) {
      final chain = _chainFrom(_stack(host));

      expect(
        chain.indexOf(CoreManager),
        lessThan(chain.indexOf(NetworkManager)),
        reason: 'connectivity changes read Core-backed state',
      );
    }
  });

  test('the app content stays the innermost child', () {
    for (final host in HostKind.values) {
      expect(
        _innermostChildOf(_stack(host)),
        same(_leaf),
        reason: 'every manager must wrap the app content, not replace it',
      );
    }
  });
}
