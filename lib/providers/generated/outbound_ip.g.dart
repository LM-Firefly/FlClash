// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../outbound_ip.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Keyed by the outbound a lookup pins: a node name, or [routedOutbound] for
/// whatever the rules pick right now.

@ProviderFor(OutboundIpProbe)
final outboundIpProbeProvider = OutboundIpProbeProvider._();

/// Keyed by the outbound a lookup pins: a node name, or [routedOutbound] for
/// whatever the rules pick right now.
final class OutboundIpProbeProvider
    extends $NotifierProvider<OutboundIpProbe, Map<String, ExitEntry>> {
  /// Keyed by the outbound a lookup pins: a node name, or [routedOutbound] for
  /// whatever the rules pick right now.
  OutboundIpProbeProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'outboundIpProbeProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$outboundIpProbeHash();

  @$internal
  @override
  OutboundIpProbe create() => OutboundIpProbe();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<String, ExitEntry> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<String, ExitEntry>>(value),
    );
  }
}

String _$outboundIpProbeHash() => r'5f8fd4562c1713d1b7fba34325157ffe1a830b1f';

/// Keyed by the outbound a lookup pins: a node name, or [routedOutbound] for
/// whatever the rules pick right now.

abstract class _$OutboundIpProbe extends $Notifier<Map<String, ExitEntry>> {
  Map<String, ExitEntry> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<Map<String, ExitEntry>, Map<String, ExitEntry>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Map<String, ExitEntry>, Map<String, ExitEntry>>,
              Map<String, ExitEntry>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
