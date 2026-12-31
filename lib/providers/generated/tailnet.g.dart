// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../tailnet.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(tailnetEnabled)
final tailnetEnabledProvider = TailnetEnabledProvider._();

final class TailnetEnabledProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  TailnetEnabledProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetEnabledProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetEnabledHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return tailnetEnabled(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$tailnetEnabledHash() => r'a5a5e5b89e09a1dfdcf2bacd36e21966753ea05f';

/// The outbounds the Core adds for the joined networks.

@ProviderFor(meshOutbounds)
final meshOutboundsProvider = MeshOutboundsProvider._();

/// The outbounds the Core adds for the joined networks.

final class MeshOutboundsProvider
    extends $FunctionalProvider<List<String>, List<String>, List<String>>
    with $Provider<List<String>> {
  /// The outbounds the Core adds for the joined networks.
  MeshOutboundsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'meshOutboundsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$meshOutboundsHash();

  @$internal
  @override
  $ProviderElement<List<String>> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  List<String> create(Ref ref) {
    return meshOutbounds(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<String>>(value),
    );
  }
}

String _$meshOutboundsHash() => r'7ae4e74db20df21346d051caa0a97d397444b15d';

/// What a list offers of [meshOutbounds]. Without an exit node they refuse
/// public traffic, so only one already [picked] stays.

@ProviderFor(offeredMeshOutbounds)
final offeredMeshOutboundsProvider = OfferedMeshOutboundsFamily._();

/// What a list offers of [meshOutbounds]. Without an exit node they refuse
/// public traffic, so only one already [picked] stays.

final class OfferedMeshOutboundsProvider
    extends $FunctionalProvider<List<String>, List<String>, List<String>>
    with $Provider<List<String>> {
  /// What a list offers of [meshOutbounds]. Without an exit node they refuse
  /// public traffic, so only one already [picked] stays.
  OfferedMeshOutboundsProvider._({
    required OfferedMeshOutboundsFamily super.from,
    required bool super.argument,
  }) : super(
         retry: null,
         name: r'offeredMeshOutboundsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$offeredMeshOutboundsHash();

  @override
  String toString() {
    return r'offeredMeshOutboundsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<List<String>> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  List<String> create(Ref ref) {
    final argument = this.argument as bool;
    return offeredMeshOutbounds(ref, picked: argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<String>>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is OfferedMeshOutboundsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$offeredMeshOutboundsHash() =>
    r'64c65f842b5cdef0559a7726e41b24103b814fae';

/// What a list offers of [meshOutbounds]. Without an exit node they refuse
/// public traffic, so only one already [picked] stays.

final class OfferedMeshOutboundsFamily extends $Family
    with $FunctionalFamilyOverride<List<String>, bool> {
  OfferedMeshOutboundsFamily._()
    : super(
        retry: null,
        name: r'offeredMeshOutboundsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// What a list offers of [meshOutbounds]. Without an exit node they refuse
  /// public traffic, so only one already [picked] stays.

  OfferedMeshOutboundsProvider call({bool picked = false}) =>
      OfferedMeshOutboundsProvider._(argument: picked, from: this);

  @override
  String toString() => r'offeredMeshOutboundsProvider';
}

@ProviderFor(ruleBaseTargets)
final ruleBaseTargetsProvider = RuleBaseTargetsProvider._();

final class RuleBaseTargetsProvider
    extends $FunctionalProvider<List<String>, List<String>, List<String>>
    with $Provider<List<String>> {
  RuleBaseTargetsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ruleBaseTargetsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ruleBaseTargetsHash();

  @$internal
  @override
  $ProviderElement<List<String>> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  List<String> create(Ref ref) {
    return ruleBaseTargets(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<String>>(value),
    );
  }
}

String _$ruleBaseTargetsHash() => r'7db071bb11a2d79ce95a48f428cc3da193d6364e';

@ProviderFor(tailnetDefaultHostname)
final tailnetDefaultHostnameProvider = TailnetDefaultHostnameProvider._();

final class TailnetDefaultHostnameProvider
    extends $FunctionalProvider<AsyncValue<String>, String, FutureOr<String>>
    with $FutureModifier<String>, $FutureProvider<String> {
  TailnetDefaultHostnameProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetDefaultHostnameProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetDefaultHostnameHash();

  @$internal
  @override
  $FutureProviderElement<String> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<String> create(Ref ref) {
    return tailnetDefaultHostname(ref);
  }
}

String _$tailnetDefaultHostnameHash() =>
    r'25288c59760803a78741b86f65f6d2da8f94155b';

@ProviderFor(tailnetApplied)
final tailnetAppliedProvider = TailnetAppliedProvider._();

final class TailnetAppliedProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  TailnetAppliedProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetAppliedProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetAppliedHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return tailnetApplied(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$tailnetAppliedHash() => r'3fd74e9fe556709ca593c3c20f981d43fdb9bfdc';

@ProviderFor(tailnetStatus)
final tailnetStatusProvider = TailnetStatusProvider._();

final class TailnetStatusProvider
    extends
        $FunctionalProvider<
          AsyncValue<MeshStatus?>,
          MeshStatus?,
          Stream<MeshStatus?>
        >
    with $FutureModifier<MeshStatus?>, $StreamProvider<MeshStatus?> {
  TailnetStatusProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetStatusProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetStatusHash();

  @$internal
  @override
  $StreamProviderElement<MeshStatus?> $createElement(
    $ProviderPointer pointer,
  ) => $StreamProviderElement(pointer);

  @override
  Stream<MeshStatus?> create(Ref ref) {
    return tailnetStatus(ref);
  }
}

String _$tailnetStatusHash() => r'ff304d55742184f977e6d3f830bd55baf26dbf76';

@ProviderFor(TailnetSignIn)
final tailnetSignInProvider = TailnetSignInProvider._();

final class TailnetSignInProvider
    extends $NotifierProvider<TailnetSignIn, MeshLoginBy?> {
  TailnetSignInProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetSignInProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetSignInHash();

  @$internal
  @override
  TailnetSignIn create() => TailnetSignIn();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(MeshLoginBy? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<MeshLoginBy?>(value),
    );
  }
}

String _$tailnetSignInHash() => r'254e0168f598118d1c26e349ae642fa6e966bc95';

abstract class _$TailnetSignIn extends $Notifier<MeshLoginBy?> {
  MeshLoginBy? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<MeshLoginBy?, MeshLoginBy?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<MeshLoginBy?, MeshLoginBy?>,
              MeshLoginBy?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(TailnetExit)
final tailnetExitProvider = TailnetExitProvider._();

final class TailnetExitProvider
    extends $NotifierProvider<TailnetExit, String?> {
  TailnetExitProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetExitProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetExitHash();

  @$internal
  @override
  TailnetExit create() => TailnetExit();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$tailnetExitHash() => r'7a861a249951ff55ebef6b1bd6347b603d213a66';

abstract class _$TailnetExit extends $Notifier<String?> {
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

@ProviderFor(tailnetPhase)
final tailnetPhaseProvider = TailnetPhaseProvider._();

final class TailnetPhaseProvider
    extends $FunctionalProvider<TailnetPhase, TailnetPhase, TailnetPhase>
    with $Provider<TailnetPhase> {
  TailnetPhaseProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetPhaseProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetPhaseHash();

  @$internal
  @override
  $ProviderElement<TailnetPhase> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  TailnetPhase create(Ref ref) {
    return tailnetPhase(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TailnetPhase value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TailnetPhase>(value),
    );
  }
}

String _$tailnetPhaseHash() => r'6856437ad73f44b29e3b0496e79320962430ab66';

@ProviderFor(tailnetLive)
final tailnetLiveProvider = TailnetLiveProvider._();

final class TailnetLiveProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  TailnetLiveProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tailnetLiveProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tailnetLiveHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return tailnetLive(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$tailnetLiveHash() => r'7649f71454c6d043c56af22aa56dbb93e06a19e1';
