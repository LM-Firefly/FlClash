// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../probes.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(watchedProbes)
final watchedProbesProvider = WatchedProbesProvider._();

final class WatchedProbesProvider
    extends $FunctionalProvider<WatchedProbes, WatchedProbes, WatchedProbes>
    with $Provider<WatchedProbes> {
  WatchedProbesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'watchedProbesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$watchedProbesHash();

  @$internal
  @override
  $ProviderElement<WatchedProbes> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  WatchedProbes create(Ref ref) {
    return watchedProbes(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(WatchedProbes value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<WatchedProbes>(value),
    );
  }
}

String _$watchedProbesHash() => r'3f6c2012e15842709a5764135ef19e16b7e92824';
