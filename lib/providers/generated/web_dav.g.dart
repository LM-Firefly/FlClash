// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../web_dav.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(WebDav)
final webDavProvider = WebDavProvider._();

final class WebDavProvider extends $NotifierProvider<WebDav, WebDavStatus> {
  WebDavProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'webDavProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$webDavHash();

  @$internal
  @override
  WebDav create() => WebDav();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(WebDavStatus value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<WebDavStatus>(value),
    );
  }
}

String _$webDavHash() => r'3a12852b02028f5c08f4279d5e59093bd3eab36f';

abstract class _$WebDav extends $Notifier<WebDavStatus> {
  WebDavStatus build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<WebDavStatus, WebDavStatus>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<WebDavStatus, WebDavStatus>,
              WebDavStatus,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Apart from [WebDav], which changes with every step of an upload.

@ProviderFor(WebDavFiles)
final webDavFilesProvider = WebDavFilesProvider._();

/// Apart from [WebDav], which changes with every step of an upload.
final class WebDavFilesProvider
    extends $NotifierProvider<WebDavFiles, List<BackupFile>?> {
  /// Apart from [WebDav], which changes with every step of an upload.
  WebDavFilesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'webDavFilesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$webDavFilesHash();

  @$internal
  @override
  WebDavFiles create() => WebDavFiles();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<BackupFile>? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<BackupFile>?>(value),
    );
  }
}

String _$webDavFilesHash() => r'428893cfa714c1bcc2ceef7a8beec4f98d822d38';

/// Apart from [WebDav], which changes with every step of an upload.

abstract class _$WebDavFiles extends $Notifier<List<BackupFile>?> {
  List<BackupFile>? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<List<BackupFile>?, List<BackupFile>?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<List<BackupFile>?, List<BackupFile>?>,
              List<BackupFile>?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
