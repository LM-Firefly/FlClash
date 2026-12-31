// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../core_report.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(ConfigWarningsState)
final configWarningsStateProvider = ConfigWarningsStateProvider._();

final class ConfigWarningsStateProvider
    extends $NotifierProvider<ConfigWarningsState, List<Warning>> {
  ConfigWarningsStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'configWarningsStateProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$configWarningsStateHash();

  @$internal
  @override
  ConfigWarningsState create() => ConfigWarningsState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<Warning> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<Warning>>(value),
    );
  }
}

String _$configWarningsStateHash() =>
    r'9a1ea90527da25c708089bb00efa1d3f5025485b';

abstract class _$ConfigWarningsState extends $Notifier<List<Warning>> {
  List<Warning> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<List<Warning>, List<Warning>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<List<Warning>, List<Warning>>,
              List<Warning>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(liveConfigWarnings)
final liveConfigWarningsProvider = LiveConfigWarningsProvider._();

final class LiveConfigWarningsProvider
    extends $FunctionalProvider<List<Warning>, List<Warning>, List<Warning>>
    with $Provider<List<Warning>> {
  LiveConfigWarningsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'liveConfigWarningsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$liveConfigWarningsHash();

  @$internal
  @override
  $ProviderElement<List<Warning>> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  List<Warning> create(Ref ref) {
    return liveConfigWarnings(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<Warning> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<Warning>>(value),
    );
  }
}

String _$liveConfigWarningsHash() =>
    r'4b5204a74d502f6967ba094a5558018871aef44f';

@ProviderFor(liveConfigWarningGroups)
final liveConfigWarningGroupsProvider = LiveConfigWarningGroupsProvider._();

final class LiveConfigWarningGroupsProvider
    extends
        $FunctionalProvider<
          List<List<Warning>>,
          List<List<Warning>>,
          List<List<Warning>>
        >
    with $Provider<List<List<Warning>>> {
  LiveConfigWarningGroupsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'liveConfigWarningGroupsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$liveConfigWarningGroupsHash();

  @$internal
  @override
  $ProviderElement<List<List<Warning>>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<List<Warning>> create(Ref ref) {
    return liveConfigWarningGroups(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<List<Warning>> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<List<Warning>>>(value),
    );
  }
}

String _$liveConfigWarningGroupsHash() =>
    r'd4ac45931c607396218a2dcc243afcd1c73f67cf';

@ProviderFor(IgnoredInbounds)
final ignoredInboundsProvider = IgnoredInboundsProvider._();

final class IgnoredInboundsProvider
    extends $NotifierProvider<IgnoredInbounds, IgnoredInboundsNotice?> {
  IgnoredInboundsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ignoredInboundsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ignoredInboundsHash();

  @$internal
  @override
  IgnoredInbounds create() => IgnoredInbounds();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(IgnoredInboundsNotice? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<IgnoredInboundsNotice?>(value),
    );
  }
}

String _$ignoredInboundsHash() => r'1f40950cd3d4d3621ca49b3471462023f67e03de';

abstract class _$IgnoredInbounds extends $Notifier<IgnoredInboundsNotice?> {
  IgnoredInboundsNotice? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<IgnoredInboundsNotice?, IgnoredInboundsNotice?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<IgnoredInboundsNotice?, IgnoredInboundsNotice?>,
              IgnoredInboundsNotice?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(CoreStopReason)
final coreStopReasonProvider = CoreStopReasonProvider._();

final class CoreStopReasonProvider
    extends $NotifierProvider<CoreStopReason, String?> {
  CoreStopReasonProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'coreStopReasonProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$coreStopReasonHash();

  @$internal
  @override
  CoreStopReason create() => CoreStopReason();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$coreStopReasonHash() => r'9938b1779f14dbff287a560ddabfa5789cbbb404';

abstract class _$CoreStopReason extends $Notifier<String?> {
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

@ProviderFor(SkippedRules)
final skippedRulesProvider = SkippedRulesProvider._();

final class SkippedRulesProvider
    extends $NotifierProvider<SkippedRules, List<SkippedRule>> {
  SkippedRulesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'skippedRulesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$skippedRulesHash();

  @$internal
  @override
  SkippedRules create() => SkippedRules();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<SkippedRule> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<SkippedRule>>(value),
    );
  }
}

String _$skippedRulesHash() => r'8edd79fc0afed45da9907b836a9c28f73781f3c8';

abstract class _$SkippedRules extends $Notifier<List<SkippedRule>> {
  List<SkippedRule> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<List<SkippedRule>, List<SkippedRule>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<List<SkippedRule>, List<SkippedRule>>,
              List<SkippedRule>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(UnloadedRuleSets)
final unloadedRuleSetsProvider = UnloadedRuleSetsProvider._();

final class UnloadedRuleSetsProvider
    extends $NotifierProvider<UnloadedRuleSets, List<String>> {
  UnloadedRuleSetsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'unloadedRuleSetsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$unloadedRuleSetsHash();

  @$internal
  @override
  UnloadedRuleSets create() => UnloadedRuleSets();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<String>>(value),
    );
  }
}

String _$unloadedRuleSetsHash() => r'dd3d835baf01855b5c828391d382b0b055ee7fde';

abstract class _$UnloadedRuleSets extends $Notifier<List<String>> {
  List<String> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<List<String>, List<String>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<List<String>, List<String>>,
              List<String>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(ServiceFaults)
final serviceFaultsProvider = ServiceFaultsProvider._();

final class ServiceFaultsProvider
    extends $NotifierProvider<ServiceFaults, List<ServiceFault>> {
  ServiceFaultsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'serviceFaultsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$serviceFaultsHash();

  @$internal
  @override
  ServiceFaults create() => ServiceFaults();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<ServiceFault> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<ServiceFault>>(value),
    );
  }
}

String _$serviceFaultsHash() => r'e6e3e63f062d9bac712f553671cd383edaf3410c';

abstract class _$ServiceFaults extends $Notifier<List<ServiceFault>> {
  List<ServiceFault> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<List<ServiceFault>, List<ServiceFault>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<List<ServiceFault>, List<ServiceFault>>,
              List<ServiceFault>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
