// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../mitm_trust.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(lastMitmTrust)
final lastMitmTrustProvider = LastMitmTrustProvider._();

final class LastMitmTrustProvider
    extends
        $FunctionalProvider<
          ({String? ca, MitmTrust trust})?,
          ({String? ca, MitmTrust trust})?,
          ({String? ca, MitmTrust trust})?
        >
    with $Provider<({String? ca, MitmTrust trust})?> {
  LastMitmTrustProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'lastMitmTrustProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$lastMitmTrustHash();

  @$internal
  @override
  $ProviderElement<({String? ca, MitmTrust trust})?> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ({String? ca, MitmTrust trust})? create(Ref ref) {
    return lastMitmTrust(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(({String? ca, MitmTrust trust})? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<({String? ca, MitmTrust trust})?>(
        value,
      ),
    );
  }
}

String _$lastMitmTrustHash() => r'e85f5edb2bf94b24292885ed5784bc438c9b775e';

/// For pages to show, never to act on: the last result until this run has one,
/// unless it was of another CA. Starts no check before the Core is connected:
/// one that fails then keeps its error.

@ProviderFor(shownMitmTrust)
final shownMitmTrustProvider = ShownMitmTrustProvider._();

/// For pages to show, never to act on: the last result until this run has one,
/// unless it was of another CA. Starts no check before the Core is connected:
/// one that fails then keeps its error.

final class ShownMitmTrustProvider
    extends
        $FunctionalProvider<
          AsyncValue<MitmTrustCheck>,
          AsyncValue<MitmTrustCheck>,
          AsyncValue<MitmTrustCheck>
        >
    with $Provider<AsyncValue<MitmTrustCheck>> {
  /// For pages to show, never to act on: the last result until this run has one,
  /// unless it was of another CA. Starts no check before the Core is connected:
  /// one that fails then keeps its error.
  ShownMitmTrustProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'shownMitmTrustProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$shownMitmTrustHash();

  @$internal
  @override
  $ProviderElement<AsyncValue<MitmTrustCheck>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  AsyncValue<MitmTrustCheck> create(Ref ref) {
    return shownMitmTrust(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AsyncValue<MitmTrustCheck> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AsyncValue<MitmTrustCheck>>(value),
    );
  }
}

String _$shownMitmTrustHash() => r'77606f7da4bb9d06c40a44910675cdca5f87b2f1';
