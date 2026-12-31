// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../run.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(RunState)
final runStateProvider = RunStateProvider._();

final class RunStateProvider extends $NotifierProvider<RunState, RunStatus> {
  RunStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'runStateProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$runStateHash();

  @$internal
  @override
  RunState create() => RunState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(RunStatus value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<RunStatus>(value),
    );
  }
}

String _$runStateHash() => r'6b8d3fb0195ad2c33321f91652c5c7ec21b93db8';

abstract class _$RunState extends $Notifier<RunStatus> {
  RunStatus build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<RunStatus, RunStatus>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<RunStatus, RunStatus>,
              RunStatus,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(RunNotices)
final runNoticesProvider = RunNoticesProvider._();

final class RunNoticesProvider
    extends $NotifierProvider<RunNotices, List<RunNotice>> {
  RunNoticesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'runNoticesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$runNoticesHash();

  @$internal
  @override
  RunNotices create() => RunNotices();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<RunNotice> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<RunNotice>>(value),
    );
  }
}

String _$runNoticesHash() => r'25f0fea95b8caa2d524c77b3f0f07603a772879a';

abstract class _$RunNotices extends $Notifier<List<RunNotice>> {
  List<RunNotice> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<List<RunNotice>, List<RunNotice>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<List<RunNotice>, List<RunNotice>>,
              List<RunNotice>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(OnDemandRules)
final onDemandRulesProvider = OnDemandRulesProvider._();

final class OnDemandRulesProvider
    extends $NotifierProvider<OnDemandRules, JudgedRules?> {
  OnDemandRulesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'onDemandRulesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$onDemandRulesHash();

  @$internal
  @override
  OnDemandRules create() => OnDemandRules();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(JudgedRules? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<JudgedRules?>(value),
    );
  }
}

String _$onDemandRulesHash() => r'9bae237f84f1fadfbddbcae05d9a0229704fa6b3';

abstract class _$OnDemandRules extends $Notifier<JudgedRules?> {
  JudgedRules? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<JudgedRules?, JudgedRules?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<JudgedRules?, JudgedRules?>,
              JudgedRules?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(Network)
final networkProvider = NetworkProvider._();

final class NetworkProvider extends $NotifierProvider<Network, NetworkReport?> {
  NetworkProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'networkProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$networkHash();

  @$internal
  @override
  Network create() => Network();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(NetworkReport? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<NetworkReport?>(value),
    );
  }
}

String _$networkHash() => r'f0b8a6ff9e76c35ebf7a9b32adae66473bcc893d';

abstract class _$Network extends $Notifier<NetworkReport?> {
  NetworkReport? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<NetworkReport?, NetworkReport?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<NetworkReport?, NetworkReport?>,
              NetworkReport?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The user may have turned it off in the system, whatever the setting says.

@ProviderFor(StartsAtLogin)
final startsAtLoginProvider = StartsAtLoginProvider._();

/// The user may have turned it off in the system, whatever the setting says.
final class StartsAtLoginProvider
    extends $NotifierProvider<StartsAtLogin, bool> {
  /// The user may have turned it off in the system, whatever the setting says.
  StartsAtLoginProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'startsAtLoginProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$startsAtLoginHash();

  @$internal
  @override
  StartsAtLogin create() => StartsAtLogin();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$startsAtLoginHash() => r'2448d9372b23a3d585d824d7d6e34570bddbb199';

/// The user may have turned it off in the system, whatever the setting says.

abstract class _$StartsAtLogin extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// What the VPN would be started with now.

@ProviderFor(VpnOptionsState)
final vpnOptionsStateProvider = VpnOptionsStateProvider._();

/// What the VPN would be started with now.
final class VpnOptionsStateProvider
    extends $NotifierProvider<VpnOptionsState, VpnOptions?> {
  /// What the VPN would be started with now.
  VpnOptionsStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'vpnOptionsStateProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$vpnOptionsStateHash();

  @$internal
  @override
  VpnOptionsState create() => VpnOptionsState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(VpnOptions? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<VpnOptions?>(value),
    );
  }
}

String _$vpnOptionsStateHash() => r'a01ada7627c380fd6fb149125c1f0c5f8c4ba55f';

/// What the VPN would be started with now.

abstract class _$VpnOptionsState extends $Notifier<VpnOptions?> {
  VpnOptions? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<VpnOptions?, VpnOptions?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<VpnOptions?, VpnOptions?>,
              VpnOptions?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The password this client is to ask the user for, until it is answered or
/// not wanted any more.

@ProviderFor(WantedPassword)
final wantedPasswordProvider = WantedPasswordProvider._();

/// The password this client is to ask the user for, until it is answered or
/// not wanted any more.
final class WantedPasswordProvider
    extends $NotifierProvider<WantedPassword, PasswordRequest?> {
  /// The password this client is to ask the user for, until it is answered or
  /// not wanted any more.
  WantedPasswordProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'wantedPasswordProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$wantedPasswordHash();

  @$internal
  @override
  WantedPassword create() => WantedPassword();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PasswordRequest? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PasswordRequest?>(value),
    );
  }
}

String _$wantedPasswordHash() => r'b48b9aab08be46e2e0e8b1332c6cf5b53c0c9686';

/// The password this client is to ask the user for, until it is answered or
/// not wanted any more.

abstract class _$WantedPassword extends $Notifier<PasswordRequest?> {
  PasswordRequest? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<PasswordRequest?, PasswordRequest?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<PasswordRequest?, PasswordRequest?>,
              PasswordRequest?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(McpHandedState)
final mcpHandedStateProvider = McpHandedStateProvider._();

final class McpHandedStateProvider
    extends $NotifierProvider<McpHandedState, String?> {
  McpHandedStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'mcpHandedStateProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$mcpHandedStateHash();

  @$internal
  @override
  McpHandedState create() => McpHandedState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$mcpHandedStateHash() => r'95d0042e04e628ac6fb2a38b43dd5ffbd195c074';

abstract class _$McpHandedState extends $Notifier<String?> {
  String? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String?, String?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String?, String?>,
              String?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(McpFaultState)
final mcpFaultStateProvider = McpFaultStateProvider._();

final class McpFaultStateProvider
    extends $NotifierProvider<McpFaultState, McpFault?> {
  McpFaultStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'mcpFaultStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$mcpFaultStateHash();

  @$internal
  @override
  McpFaultState create() => McpFaultState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(McpFault? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<McpFault?>(value),
    );
  }
}

String _$mcpFaultStateHash() => r'35754401cacb396e7a45c4af8a146a55f7dde293';

abstract class _$McpFaultState extends $Notifier<McpFault?> {
  McpFault? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<McpFault?, McpFault?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<McpFault?, McpFault?>,
              McpFault?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
