import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'generated/core.freezed.dart';
part 'generated/core.g.dart';

/// The CA the Core signs decrypted hosts' certificates with.
@freezed
abstract class MitmCertificate with _$MitmCertificate {
  const factory MitmCertificate({
    required String pem,
    required String fingerprint,
    required String subject,
    @JsonKey(name: 'not-before') required DateTime notBefore,
    @JsonKey(name: 'not-after') required DateTime notAfter,
  }) = _MitmCertificate;

  factory MitmCertificate.fromJson(Map<String, Object?> json) =>
      _$MitmCertificateFromJson(json);
}

@freezed
abstract class MitmScriptOutput with _$MitmScriptOutput {
  const factory MitmScriptOutput({
    @Default([]) List<String> logs,
    @Default('') String result,
    @Default('') String error,
  }) = _MitmScriptOutput;

  factory MitmScriptOutput.fromJson(Map<String, Object?> json) =>
      _$MitmScriptOutputFromJson(json);
}

typedef MitmCheck = ({
  Map<MitmList, Map<int, String>> issues,
  Map<MitmList, Map<int, MitmLineView>> views,
});

/// A MITM line as the Core reads it, from the same parse that applies it.
@Freezed(unionKey: 'type')
sealed class MitmLineView with _$MitmLineView {
  const factory MitmLineView.urlRewrite({
    required String pattern,
    required String action,
    String? replacement,
    String? requestHead,
  }) = MitmUrlRewriteView;

  const factory MitmLineView.headerRewrite({
    required String phase,
    required String pattern,
    String? requestHead,
    String? responseHead,
    required String action,
    String? name,
    String? value,
    String? regex,
    String? replacement,
  }) = MitmHeaderRewriteView;

  const factory MitmLineView.bodyRewrite({
    required String phase,
    required String pattern,
    String? requestHead,
    String? responseHead,
    @Default([]) List<MitmBodyReplacement> replacements,
    String? jq,
  }) = MitmBodyRewriteView;

  const factory MitmLineView.mapLocal({
    required String pattern,
    String? requestHead,
    required String dataType,
    @Default('') String data,
    int? status,
    @Default([]) List<MitmHeader> headers,
    @Default('') String contentType,
  }) = MitmMapLocalView;

  const factory MitmLineView.script({
    required String name,
    required String kind,
    @Default('') String path,
    String? pattern,
    String? cronexp,
    String? event,
    @Default(false) bool requiresBody,
    int? timeoutMs,
  }) = MitmScriptView;

  const factory MitmLineView.hosts({@Default([]) List<MitmHostEntry> entries}) =
      MitmHostsView;

  const factory MitmLineView.sources({
    @Default([]) List<MitmSourceEntry> entries,
  }) = MitmSourcesView;

  factory MitmLineView.fromJson(Map<String, Object?> json) =>
      _$MitmLineViewFromJson(json);
}

@freezed
abstract class MitmBodyReplacement with _$MitmBodyReplacement {
  const factory MitmBodyReplacement({
    required String regex,
    required String replacement,
  }) = _MitmBodyReplacement;

  factory MitmBodyReplacement.fromJson(Map<String, Object?> json) =>
      _$MitmBodyReplacementFromJson(json);
}

@freezed
abstract class MitmHeader with _$MitmHeader {
  const factory MitmHeader({required String name, required String value}) =
      _MitmHeader;

  factory MitmHeader.fromJson(Map<String, Object?> json) =>
      _$MitmHeaderFromJson(json);
}

@freezed
abstract class MitmHostEntry with _$MitmHostEntry {
  const factory MitmHostEntry({
    required String host,
    int? port,
    @Default(false) bool exclude,
    String? reason,
  }) = _MitmHostEntry;

  factory MitmHostEntry.fromJson(Map<String, Object?> json) =>
      _$MitmHostEntryFromJson(json);
}

@freezed
abstract class MitmSourceEntry with _$MitmSourceEntry {
  const factory MitmSourceEntry({
    required String network,
    @Default(false) bool exclude,
  }) = _MitmSourceEntry;

  factory MitmSourceEntry.fromJson(Map<String, Object?> json) =>
      _$MitmSourceEntryFromJson(json);
}

/// Times are in milliseconds, sizes those of the client's bodies.
@freezed
abstract class MitmExchangeSummary with _$MitmExchangeSummary {
  const factory MitmExchangeSummary({
    required int id,
    required DateTime start,
    @Default(false) bool pending,
    @Default(0) int duration,
    @Default('') String method,
    @Default('') String url,
    @Default(0) int status,
    @Default(0) @JsonKey(name: 'request-size') int requestSize,
    @Default(0) @JsonKey(name: 'response-size') int responseSize,
    @Default('') String error,
    @Default('') String host,
    @Default('') String path,
    @Default('') @JsonKey(name: 'content-type') String contentType,
    @Default('') @JsonKey(name: 'status-class') String statusClass,
    @Default('') String kind,
    @Default(false) bool rewritten,
    @Default([]) @JsonKey(name: 'action-kinds') List<String> actionKinds,

    /// `reject`, `redirect`, `map-local`, `script`, or empty for the server.
    @Default('') String answer,
    @JsonKey(name: 'connection-id') int? connectionId,
    MitmApp? app,
  }) = _MitmExchangeSummary;

  factory MitmExchangeSummary.fromJson(Map<String, Object?> json) =>
      _$MitmExchangeSummaryFromJson(json);
}

@freezed
abstract class MitmApp with _$MitmApp {
  const factory MitmApp({
    @Default('') String process,
    @Default('') @JsonKey(name: 'process-path') String processPath,
    int? uid,
  }) = _MitmApp;

  factory MitmApp.fromJson(Map<String, Object?> json) =>
      _$MitmAppFromJson(json);
}

/// A page of Concord's `mitm.query`, newest first.
@freezed
abstract class MitmQueryPage with _$MitmQueryPage {
  const factory MitmQueryPage({
    @Default(false) bool capturing,
    DateTime? since,
    @Default(0) int version,
    @Default(0) int oldest,
    @Default(0) int held,
    @Default(0) int matched,
    @Default([]) List<MitmExchangeSummary> exchanges,
    int? next,
    @Default([]) List<int> unmatched,
  }) = _MitmQueryPage;

  factory MitmQueryPage.fromJson(Map<String, Object?> json) =>
      _$MitmQueryPageFromJson(json);
}

/// Every request that started after [since] is still kept.
@freezed
abstract class MitmExchangeList with _$MitmExchangeList {
  const factory MitmExchangeList({
    @Default(false) bool capturing,
    DateTime? since,
    @Default([]) List<MitmExchangeSummary> exchanges,
    @Default(false) bool closed,
  }) = _MitmExchangeList;

  factory MitmExchangeList.fromJson(Map<String, Object?> json) =>
      _$MitmExchangeListFromJson(json);
}

@freezed
abstract class MitmAction with _$MitmAction {
  const factory MitmAction({
    required String kind,
    @Default('') String phase,
    @Default('') String detail,
    @Default('') String module,
  }) = _MitmAction;

  factory MitmAction.fromJson(Map<String, Object?> json) =>
      _$MitmActionFromJson(json);
}

/// The rule that decided a request and the chain it left through, exit first.
@freezed
abstract class MitmRoute with _$MitmRoute {
  const factory MitmRoute({
    @Default('') String rule,
    @Default('') @JsonKey(name: 'rule-payload') String rulePayload,
    @Default([]) List<String> chains,
  }) = _MitmRoute;

  factory MitmRoute.fromJson(Map<String, Object?> json) =>
      _$MitmRouteFromJson(json);
}

@freezed
abstract class MitmExchange with _$MitmExchange {
  const factory MitmExchange({
    required int id,
    required DateTime start,
    @Default(false) bool pending,
    @Default(0) int duration,
    @Default(0) int ttfb,
    @Default('') String method,
    @Default('') String url,
    @Default('') @JsonKey(name: 'original-url') String originalUrl,
    @Default('') String proto,
    @Default(0) int status,
    @Default('') String reason,
    @Default(0) @JsonKey(name: 'request-size') int requestSize,
    @Default(0) @JsonKey(name: 'response-size') int responseSize,
    @Default('') String error,
    @Default('') String connection,
    @JsonKey(name: 'connection-id') int? connectionId,
    @Default({})
    @JsonKey(name: 'request-header')
    Map<String, List<String>> requestHeader,
    @Default({})
    @JsonKey(name: 'response-header')
    Map<String, List<String>> responseHeader,
    @Default([]) List<MitmAction> actions,
    MitmRoute? route,
  }) = _MitmExchange;

  factory MitmExchange.fromJson(Map<String, Object?> json) =>
      _$MitmExchangeFromJson(json);
}

/// One side of a request as kept, decoded unless [encoding] names the coding
/// the Core could not undo; [data] is Base64.
@freezed
abstract class MitmBody with _$MitmBody {
  const factory MitmBody({
    @Default('') String data,
    @Default(false) bool truncated,
    @Default('') String encoding,
  }) = _MitmBody;

  factory MitmBody.fromJson(Map<String, Object?> json) =>
      _$MitmBodyFromJson(json);
}

/// No part has a default: without its routes a VPN would take no traffic.
@Freezed(unionKey: 'refused', fallbackUnion: 'default')
sealed class VpnTunnel with _$VpnTunnel {
  const factory VpnTunnel({
    required List<String> addresses,
    required List<String> dns,
    required List<String> routes,
    required int mtu,
    required List<String> hijackedDns,
    required String congestionController,
    @JsonKey(includeIfNull: false) bool? refuseIpv6,
  }) = TunnelNetwork;

  @FreezedUnionValue('address')
  const factory VpnTunnel.addressRefused({required String address}) =
      TunnelAddressRefused;

  @FreezedUnionValue('routes')
  const factory VpnTunnel.routesRefused({
    required int limit,
    required int count,
  }) = TunnelRoutesRefused;

  factory VpnTunnel.fromJson(Map<String, Object?> json) =>
      _$VpnTunnelFromJson(json);
}

@freezed
abstract class VpnOptions with _$VpnOptions {
  const factory VpnOptions({
    required bool enable,
    required AccessControlProps accessControlProps,
    required bool allowBypass,
    required bool systemProxy,
    required List<String> bypassDomain,
    required VpnTunnel tunnel,
  }) = _VpnOptions;

  factory VpnOptions.fromJson(Map<String, Object?> json) =>
      _$VpnOptionsFromJson(json);
}

@freezed
abstract class Delay with _$Delay {
  const factory Delay({required String name, required String url, int? value}) =
      _Delay;
}

@freezed
abstract class CoreMemoryStats with _$CoreMemoryStats {
  const factory CoreMemoryStats({
    @Default(0) int rss,
    int? sharedIdleBytes,
    ({int used, int limit})? bodyBytes,
    ({int used, int limit})? captureBytes,
    ({int used, int limit})? quickJsBytes,
    ({int used, int limit})? quickJsSlots,
    ({int used, int limit})? jqTreeBytes,
    ({int used, int limit})? jqSlots,
    ({int? open, int? udpFlows, int? natSlots})? connections,
    ({int used, int limit})? mainCache,
    int? mainCount,
    int? mainTableBytes,
    int? programEstimatedBytes,
    int? providerCount,
    int? providerEstimatedBytes,
    int? cachedLeafCount,
    int? cachedLeafDerBytes,
    int? recordEstimatedBytes,
    int? udpStateEstimatedBytes,
    int? cacheEntries,
    int? cacheStorageEstimatedBytes,
    ({int used, int limit})? fakeIpV4,
    ({int used, int limit})? fakeIpV6,
    int? fakeIpStorageEstimatedBytes,
    int? ipSourceBytes,
    int? asnSourceBytes,
    int? siteEstimatedBytes,
    int? siteCount,
    int? rssAnonBytes,
    int? rssFileBytes,
    int? rssShmemBytes,
    int? physicalFootprintBytes,
    int? privateCommitBytes,
    int? nativeHeapInUseBytes,
    int? nativeHeapReservedBytes,
    ({int? workers, int? aliveTasks, int? globalQueueDepth})? runtime,
  }) = _CoreMemoryStats;
}

@freezed
abstract class ExternalProvider with _$ExternalProvider {
  const factory ExternalProvider({
    required String name,
    required String type,
    String? path,
    required int count,
    SubscriptionInfo? subscriptionInfo,
    required String vehicleType,
    required DateTime updateAt,
    @Default(false) bool awaitsCore,
  }) = _ExternalProvider;
}

extension ExternalProviderExt on ExternalProvider {
  String get updatingKey => 'provider_${type}_$name';

  bool get hasFile => updateAt.microsecondsSinceEpoch > 0;
}
