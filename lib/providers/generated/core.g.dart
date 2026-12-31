// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../core.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(coreHandler)
final coreHandlerProvider = CoreHandlerProvider._();

final class CoreHandlerProvider
    extends $FunctionalProvider<CoreController, CoreController, CoreController>
    with $Provider<CoreController> {
  CoreHandlerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'coreHandlerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$coreHandlerHash();

  @$internal
  @override
  $ProviderElement<CoreController> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  CoreController create(Ref ref) {
    return coreHandler(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CoreController value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CoreController>(value),
    );
  }
}

String _$coreHandlerHash() => r'dbe70e1b418286fd5eb3b262359634d30fba3f67';

@ProviderFor(coreHosting)
final coreHostingProvider = CoreHostingProvider._();

final class CoreHostingProvider
    extends $FunctionalProvider<CoreHosting, CoreHosting, CoreHosting>
    with $Provider<CoreHosting> {
  CoreHostingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'coreHostingProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$coreHostingHash();

  @$internal
  @override
  $ProviderElement<CoreHosting> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  CoreHosting create(Ref ref) {
    return coreHosting(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CoreHosting value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CoreHosting>(value),
    );
  }
}

String _$coreHostingHash() => r'df015ccf9b5f2377f4c2a8ebe6b9ba0315f6df6a';

@ProviderFor(separateCore)
final separateCoreProvider = SeparateCoreProvider._();

final class SeparateCoreProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  SeparateCoreProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'separateCoreProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$separateCoreHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return separateCore(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$separateCoreHash() => r'c57e172a7717a0365f3b71f3dc02ed24afb77014';

/// Kept apart from the state it feeds: the Core's stream moves it, and the
/// pages that show connections read it on their own cadence.

@ProviderFor(connectionBook)
final connectionBookProvider = ConnectionBookProvider._();

/// Kept apart from the state it feeds: the Core's stream moves it, and the
/// pages that show connections read it on their own cadence.

final class ConnectionBookProvider
    extends $FunctionalProvider<ConnectionBook, ConnectionBook, ConnectionBook>
    with $Provider<ConnectionBook> {
  /// Kept apart from the state it feeds: the Core's stream moves it, and the
  /// pages that show connections read it on their own cadence.
  ConnectionBookProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'connectionBookProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$connectionBookHash();

  @$internal
  @override
  $ProviderElement<ConnectionBook> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ConnectionBook create(Ref ref) {
    return connectionBook(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ConnectionBook value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ConnectionBook>(value),
    );
  }
}

String _$connectionBookHash() => r'c084bac9d322cdd66b3e543b5a1766025705398c';

@ProviderFor(proxyWorker)
final proxyWorkerProvider = ProxyWorkerProvider._();

final class ProxyWorkerProvider
    extends $FunctionalProvider<ProxyWorker, ProxyWorker, ProxyWorker>
    with $Provider<ProxyWorker> {
  ProxyWorkerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'proxyWorkerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$proxyWorkerHash();

  @$internal
  @override
  $ProviderElement<ProxyWorker> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ProxyWorker create(Ref ref) {
    return proxyWorker(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ProxyWorker value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ProxyWorker>(value),
    );
  }
}

String _$proxyWorkerHash() => r'd791c475eb390d704b962f5f58638a5a9a412015';
