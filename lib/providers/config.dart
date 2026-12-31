import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/host_cache.dart';
import 'package:fl_clash/host/settings.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/config.g.dart';

/// [usual] stands in only where the host could not open.
T followTopic<T>(
  Ref ref,
  HostTopic<T> topic, {
  required T usual,
  required void Function(T value) show,
}) {
  if (!hasHost || !host.cache.isComplete) {
    return usual;
  }
  final held = host.cache.of(topic);
  void changed() => show(held.value as T);
  held.addListener(changed);
  ref.onDispose(() => held.removeListener(changed));
  return held.value as T;
}

/// Shows a group of the settings as the host has it, and hands it each edit.
mixin HostSettingMixin<T> on AutoDisposeNotifierMixin<T> {
  HostTopic<T> get topic;

  T follow(T usual) =>
      followTopic(ref, topic, usual: usual, show: (value) => state = value);

  @override
  set value(T value) {
    final held = state;
    super.value = value;
    if (value == held || !hasHost) {
      return;
    }
    unawaited(
      host.set(topic, held, value).catchError((Object error) {
        commonPrint.log(
          '${topic.name} was not changed: ${compactError(error)}',
          logLevel: LogLevel.warning,
        );
        dialogs.showSettingsNotSaved();
      }),
    );
  }
}

@riverpod
class AppSetting extends _$AppSetting
    with AutoDisposeNotifierMixin, HostSettingMixin {
  @override
  HostTopic<AppSettingProps> get topic => appSettingTopic;

  @override
  AppSettingProps build() => follow(const AppSettingProps());
}

@Riverpod(keepAlive: true)
class WindowSetting extends _$WindowSetting
    with AutoDisposeNotifierMixin, HostSettingMixin {
  @override
  HostTopic<WindowProps> get topic => windowTopic;

  @override
  WindowProps build() => follow(const WindowProps());
}

@riverpod
class VpnSetting extends _$VpnSetting
    with AutoDisposeNotifierMixin, HostSettingMixin {
  @override
  HostTopic<VpnProps> get topic => vpnTopic;

  @override
  VpnProps build() => follow(const VpnProps());
}

@riverpod
class NetworkSetting extends _$NetworkSetting
    with AutoDisposeNotifierMixin, HostSettingMixin {
  @override
  HostTopic<NetworkProps> get topic => networkTopic;

  @override
  NetworkProps build() => follow(const NetworkProps());
}

@riverpod
class TailscaleSetting extends _$TailscaleSetting
    with AutoDisposeNotifierMixin, HostSettingMixin {
  @override
  HostTopic<Tailscale> get topic => tailscaleTopic;

  @override
  Tailscale build() => follow(const Tailscale());
}

@riverpod
class McpSetting extends _$McpSetting
    with AutoDisposeNotifierMixin, HostSettingMixin {
  @override
  HostTopic<Mcp> get topic => mcpTopic;

  @override
  Mcp build() => follow(const Mcp());
}

@riverpod
class ThemeSetting extends _$ThemeSetting
    with AutoDisposeNotifierMixin, HostSettingMixin {
  @override
  HostTopic<ThemeProps> get topic => themeTopic;

  @override
  ThemeProps build() => follow(const ThemeProps());
}

@riverpod
class CurrentProfileId extends _$CurrentProfileId
    with AutoDisposeNotifierMixin, HostSettingMixin {
  @override
  HostTopic<int?> get topic => currentProfileTopic;

  @override
  int? build() => follow(null);
}

@riverpod
class DavSetting extends _$DavSetting
    with AutoDisposeNotifierMixin, HostSettingMixin {
  @override
  HostTopic<DAVProps?> get topic => davTopic;

  @override
  DAVProps? build() => follow(null);
}

@riverpod
class HotKeyActions extends _$HotKeyActions
    with AutoDisposeNotifierMixin, HostSettingMixin {
  @override
  HostTopic<List<HotKeyAction>> get topic => hotKeysTopic;

  @override
  List<HotKeyAction> build() => follow([]);
}

@riverpod
class ProxiesStyleSetting extends _$ProxiesStyleSetting
    with AutoDisposeNotifierMixin, HostSettingMixin {
  @override
  HostTopic<ProxiesStyleProps> get topic => proxiesStyleTopic;

  @override
  ProxiesStyleProps build() => follow(const ProxiesStyleProps());
}

final floatingBarProvider = appSettingProvider.select(
  (state) => state.floatingNavigationBar,
);

final hasLiquidGlassProvider = themeSettingProvider.select(
  (state) => state.liquidGlass != LiquidGlassMode.none,
);

@Riverpod(name: 'patchClashConfigProvider')
class _PatchClashConfig extends _$PatchClashConfig
    with AutoDisposeNotifierMixin, HostSettingMixin {
  @override
  HostTopic<PatchClashConfig> get topic => patchClashTopic;

  @override
  PatchClashConfig build() => follow(const PatchClashConfig());
}

@riverpod
class OnDemandSetting extends _$OnDemandSetting
    with AutoDisposeNotifierMixin, HostSettingMixin {
  @override
  HostTopic<OnDemand> get topic => onDemandTopic;

  @override
  OnDemand build() => follow(const OnDemand());
}
