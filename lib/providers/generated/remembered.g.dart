// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../remembered.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The JSON of what the app last found, by key, for pages to open with.

@ProviderFor(Remembered)
final rememberedProvider = RememberedProvider._();

/// The JSON of what the app last found, by key, for pages to open with.
final class RememberedProvider
    extends $NotifierProvider<Remembered, Map<String, String>> {
  /// The JSON of what the app last found, by key, for pages to open with.
  RememberedProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'rememberedProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$rememberedHash();

  @$internal
  @override
  Remembered create() => Remembered();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<String, String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<String, String>>(value),
    );
  }
}

String _$rememberedHash() => r'f314e851c1d37a7a54a9176d9054e84df4d1acf8';

/// The JSON of what the app last found, by key, for pages to open with.

abstract class _$Remembered extends $Notifier<Map<String, String>> {
  Map<String, String> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Map<String, String>, Map<String, String>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Map<String, String>, Map<String, String>>,
              Map<String, String>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Null too where what is held cannot be read.

@ProviderFor(lastFound)
final lastFoundProvider = LastFoundFamily._();

/// Null too where what is held cannot be read.

final class LastFoundProvider
    extends $FunctionalProvider<Object?, Object?, Object?>
    with $Provider<Object?> {
  /// Null too where what is held cannot be read.
  LastFoundProvider._({
    required LastFoundFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'lastFoundProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$lastFoundHash();

  @override
  String toString() {
    return r'lastFoundProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $ProviderElement<Object?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Object? create(Ref ref) {
    final argument = this.argument as String;
    return lastFound(ref, argument);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Object? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Object?>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is LastFoundProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$lastFoundHash() => r'7f8e74c87358c2cbdcbe4619fe89bd2889a663ad';

/// Null too where what is held cannot be read.

final class LastFoundFamily extends $Family
    with $FunctionalFamilyOverride<Object?, String> {
  LastFoundFamily._()
    : super(
        retry: null,
        name: r'lastFoundProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Null too where what is held cannot be read.

  LastFoundProvider call(String key) =>
      LastFoundProvider._(argument: key, from: this);

  @override
  String toString() => r'lastFoundProvider';
}
