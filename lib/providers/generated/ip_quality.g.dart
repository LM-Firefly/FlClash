// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../ip_quality.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(IpQualityState)
final ipQualityProvider = IpQualityStateFamily._();

final class IpQualityStateProvider
    extends $NotifierProvider<IpQualityState, IpQualityCheck> {
  IpQualityStateProvider._({
    required IpQualityStateFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'ipQualityProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$ipQualityStateHash();

  @override
  String toString() {
    return r'ipQualityProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  IpQualityState create() => IpQualityState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(IpQualityCheck value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<IpQualityCheck>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is IpQualityStateProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$ipQualityStateHash() => r'89b5df4e78c718fbe1607e00157f1edacd936be0';

final class IpQualityStateFamily extends $Family
    with
        $ClassFamilyOverride<
          IpQualityState,
          IpQualityCheck,
          IpQualityCheck,
          IpQualityCheck,
          String
        > {
  IpQualityStateFamily._()
    : super(
        retry: null,
        name: r'ipQualityProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  IpQualityStateProvider call(String ip) =>
      IpQualityStateProvider._(argument: ip, from: this);

  @override
  String toString() => r'ipQualityProvider';
}

abstract class _$IpQualityState extends $Notifier<IpQualityCheck> {
  late final _$args = ref.$arg as String;
  String get ip => _$args;

  IpQualityCheck build(String ip);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<IpQualityCheck, IpQualityCheck>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<IpQualityCheck, IpQualityCheck>,
              IpQualityCheck,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
