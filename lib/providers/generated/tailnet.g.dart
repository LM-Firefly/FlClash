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

String _$tailnetEnabledHash() => r'e8ecc083913e6f24a28d3cbf92bd76cc1207094c';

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

String _$meshOutboundsHash() => r'43b023bb0644c33fdfb02ad099ee7060b007c311';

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
    r'f40ee5238b95e9bfe3168ec16d2465c9dcc6f0f1';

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

String _$tailnetStatusHash() => r'46cabfd047f3f0c793287f78324edb991277d62c';

/// Whether the user asked to sign in and the link has not arrived yet.

@ProviderFor(TailnetSignIn)
final tailnetSignInProvider = TailnetSignInProvider._();

/// Whether the user asked to sign in and the link has not arrived yet.
final class TailnetSignInProvider
    extends $NotifierProvider<TailnetSignIn, bool> {
  /// Whether the user asked to sign in and the link has not arrived yet.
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
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$tailnetSignInHash() => r'b9b7eee21212c1160a29a335c3573d5145094c5f';

/// Whether the user asked to sign in and the link has not arrived yet.

abstract class _$TailnetSignIn extends $Notifier<bool> {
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

String _$tailnetPhaseHash() => r'99fb92cdfdc38aa5fb2467c6382b9cce3f88ee06';
