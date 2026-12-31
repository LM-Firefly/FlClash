// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../config.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(AppSetting)
final appSettingProvider = AppSettingProvider._();

final class AppSettingProvider
    extends $NotifierProvider<AppSetting, AppSettingProps> {
  AppSettingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appSettingProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appSettingHash();

  @$internal
  @override
  AppSetting create() => AppSetting();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AppSettingProps value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AppSettingProps>(value),
    );
  }
}

String _$appSettingHash() => r'578db1b618773798d4a21bed831c7d5dee7e239e';

abstract class _$AppSetting extends $Notifier<AppSettingProps> {
  AppSettingProps build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AppSettingProps, AppSettingProps>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AppSettingProps, AppSettingProps>,
              AppSettingProps,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(WindowSetting)
final windowSettingProvider = WindowSettingProvider._();

final class WindowSettingProvider
    extends $NotifierProvider<WindowSetting, WindowProps> {
  WindowSettingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'windowSettingProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$windowSettingHash();

  @$internal
  @override
  WindowSetting create() => WindowSetting();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(WindowProps value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<WindowProps>(value),
    );
  }
}

String _$windowSettingHash() => r'46e9c06a908692c14c7fc9a7380cd6c07c4e7b2d';

abstract class _$WindowSetting extends $Notifier<WindowProps> {
  WindowProps build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<WindowProps, WindowProps>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<WindowProps, WindowProps>,
              WindowProps,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(VpnSetting)
final vpnSettingProvider = VpnSettingProvider._();

final class VpnSettingProvider extends $NotifierProvider<VpnSetting, VpnProps> {
  VpnSettingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'vpnSettingProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$vpnSettingHash();

  @$internal
  @override
  VpnSetting create() => VpnSetting();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(VpnProps value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<VpnProps>(value),
    );
  }
}

String _$vpnSettingHash() => r'00af7f7fbacc3b67a6b5ec492c163a7eed6c4627';

abstract class _$VpnSetting extends $Notifier<VpnProps> {
  VpnProps build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<VpnProps, VpnProps>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<VpnProps, VpnProps>,
              VpnProps,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(NetworkSetting)
final networkSettingProvider = NetworkSettingProvider._();

final class NetworkSettingProvider
    extends $NotifierProvider<NetworkSetting, NetworkProps> {
  NetworkSettingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'networkSettingProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$networkSettingHash();

  @$internal
  @override
  NetworkSetting create() => NetworkSetting();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(NetworkProps value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<NetworkProps>(value),
    );
  }
}

String _$networkSettingHash() => r'5ee2f425843d2cd6addbbb5f97d0b7b0b7cdf636';

abstract class _$NetworkSetting extends $Notifier<NetworkProps> {
  NetworkProps build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<NetworkProps, NetworkProps>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<NetworkProps, NetworkProps>,
              NetworkProps,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(TailscaleSetting)
final tailscaleSettingProvider = TailscaleSettingProvider._();

final class TailscaleSettingProvider
    extends $NotifierProvider<TailscaleSetting, Tailscale> {
  TailscaleSettingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailscaleSettingProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailscaleSettingHash();

  @$internal
  @override
  TailscaleSetting create() => TailscaleSetting();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Tailscale value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Tailscale>(value),
    );
  }
}

String _$tailscaleSettingHash() => r'b4060bd4bc32db0b1a773881f001c40c4e694e07';

abstract class _$TailscaleSetting extends $Notifier<Tailscale> {
  Tailscale build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Tailscale, Tailscale>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Tailscale, Tailscale>,
              Tailscale,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(McpSetting)
final mcpSettingProvider = McpSettingProvider._();

final class McpSettingProvider extends $NotifierProvider<McpSetting, Mcp> {
  McpSettingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'mcpSettingProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$mcpSettingHash();

  @$internal
  @override
  McpSetting create() => McpSetting();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Mcp value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Mcp>(value),
    );
  }
}

String _$mcpSettingHash() => r'713afeabb098c02a36b61ad32369b66a14f6b14b';

abstract class _$McpSetting extends $Notifier<Mcp> {
  Mcp build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Mcp, Mcp>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Mcp, Mcp>,
              Mcp,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(ThemeSetting)
final themeSettingProvider = ThemeSettingProvider._();

final class ThemeSettingProvider
    extends $NotifierProvider<ThemeSetting, ThemeProps> {
  ThemeSettingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'themeSettingProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$themeSettingHash();

  @$internal
  @override
  ThemeSetting create() => ThemeSetting();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ThemeProps value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ThemeProps>(value),
    );
  }
}

String _$themeSettingHash() => r'b70a816721aec242277b5da8687ba532a50b25b2';

abstract class _$ThemeSetting extends $Notifier<ThemeProps> {
  ThemeProps build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<ThemeProps, ThemeProps>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ThemeProps, ThemeProps>,
              ThemeProps,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(CurrentProfileId)
final currentProfileIdProvider = CurrentProfileIdProvider._();

final class CurrentProfileIdProvider
    extends $NotifierProvider<CurrentProfileId, int?> {
  CurrentProfileIdProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'currentProfileIdProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$currentProfileIdHash();

  @$internal
  @override
  CurrentProfileId create() => CurrentProfileId();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int?>(value),
    );
  }
}

String _$currentProfileIdHash() => r'26f7aea0b88d49132eb6c1744e2b4f37972d6cbf';

abstract class _$CurrentProfileId extends $Notifier<int?> {
  int? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<int?, int?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<int?, int?>,
              int?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(DavSetting)
final davSettingProvider = DavSettingProvider._();

final class DavSettingProvider
    extends $NotifierProvider<DavSetting, DAVProps?> {
  DavSettingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'davSettingProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$davSettingHash();

  @$internal
  @override
  DavSetting create() => DavSetting();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DAVProps? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DAVProps?>(value),
    );
  }
}

String _$davSettingHash() => r'd78d11d139e430d3c0997c5dcc2013e0fe9596c6';

abstract class _$DavSetting extends $Notifier<DAVProps?> {
  DAVProps? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<DAVProps?, DAVProps?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<DAVProps?, DAVProps?>,
              DAVProps?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(HotKeyActions)
final hotKeyActionsProvider = HotKeyActionsProvider._();

final class HotKeyActionsProvider
    extends $NotifierProvider<HotKeyActions, List<HotKeyAction>> {
  HotKeyActionsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'hotKeyActionsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$hotKeyActionsHash();

  @$internal
  @override
  HotKeyActions create() => HotKeyActions();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<HotKeyAction> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<HotKeyAction>>(value),
    );
  }
}

String _$hotKeyActionsHash() => r'5aa3964f921eafbf79171ca72a6ef8834dcd4012';

abstract class _$HotKeyActions extends $Notifier<List<HotKeyAction>> {
  List<HotKeyAction> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<List<HotKeyAction>, List<HotKeyAction>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<List<HotKeyAction>, List<HotKeyAction>>,
              List<HotKeyAction>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(ProxiesStyleSetting)
final proxiesStyleSettingProvider = ProxiesStyleSettingProvider._();

final class ProxiesStyleSettingProvider
    extends $NotifierProvider<ProxiesStyleSetting, ProxiesStyleProps> {
  ProxiesStyleSettingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'proxiesStyleSettingProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$proxiesStyleSettingHash();

  @$internal
  @override
  ProxiesStyleSetting create() => ProxiesStyleSetting();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ProxiesStyleProps value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ProxiesStyleProps>(value),
    );
  }
}

String _$proxiesStyleSettingHash() =>
    r'd1dc88f0683b69228c6a9c52221288df91723002';

abstract class _$ProxiesStyleSetting extends $Notifier<ProxiesStyleProps> {
  ProxiesStyleProps build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<ProxiesStyleProps, ProxiesStyleProps>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ProxiesStyleProps, ProxiesStyleProps>,
              ProxiesStyleProps,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(_PatchClashConfig)
final patchClashConfigProvider = _PatchClashConfigProvider._();

final class _PatchClashConfigProvider
    extends $NotifierProvider<_PatchClashConfig, PatchClashConfig> {
  _PatchClashConfigProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'patchClashConfigProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$_patchClashConfigHash();

  @$internal
  @override
  _PatchClashConfig create() => _PatchClashConfig();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PatchClashConfig value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PatchClashConfig>(value),
    );
  }
}

String _$_patchClashConfigHash() => r'4cb8b5a961c87ea8cf38fcb5304ebc0c0edbce4d';

abstract class _$PatchClashConfig extends $Notifier<PatchClashConfig> {
  PatchClashConfig build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<PatchClashConfig, PatchClashConfig>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<PatchClashConfig, PatchClashConfig>,
              PatchClashConfig,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(OnDemandSetting)
final onDemandSettingProvider = OnDemandSettingProvider._();

final class OnDemandSettingProvider
    extends $NotifierProvider<OnDemandSetting, OnDemand> {
  OnDemandSettingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'onDemandSettingProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$onDemandSettingHash();

  @$internal
  @override
  OnDemandSetting create() => OnDemandSetting();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(OnDemand value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<OnDemand>(value),
    );
  }
}

String _$onDemandSettingHash() => r'd5316c4393d63f20717a948d0ec75b66bbc0178a';

abstract class _$OnDemandSetting extends $Notifier<OnDemand> {
  OnDemand build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<OnDemand, OnDemand>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<OnDemand, OnDemand>,
              OnDemand,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
