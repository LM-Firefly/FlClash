import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/mitm_body.dart';
import 'package:fl_clash/common/mitm_protobuf.dart';
import 'package:fl_clash/common/mitm_module_file.dart';
import 'package:fl_clash/common/mitm_network.dart';
import 'package:fl_clash/common/mitm_trust.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/host/trust.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/ui/ui.dart' show keepOpenDuring;
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:bridge/bridge.dart' show transcodeCharset;

import 'app.dart';
import 'config.dart';
import 'core.dart';
import 'database.dart';
import 'mitm_trust.dart';
import 'state.dart';

part 'generated/mitm.g.dart';

const _exchangesRefreshInterval = Duration(seconds: 2);

/// Whether the running Core may still sign with a CA that was replaced.
@Riverpod(keepAlive: true)
class MitmRunStale extends _$MitmRunStale with AutoDisposeNotifierMixin {
  @override
  bool build() {
    ref.watch(coreStatusProvider);
    return false;
  }
}

@Riverpod(keepAlive: true, retry: _noRetry)
class MitmCa extends _$MitmCa {
  bool _creating = false;

  CoreController get _core => ref.read(coreHandlerProvider);

  @override
  Future<MitmCertificate?> build() {
    ref.listen(coreStatusProvider, (before, status) {
      unawaited(_shareWithRun());
      if (before != null && status == CoreStatus.connected) {
        _readFailed();
      }
    }, fireImmediately: true);
    return _core.api.getMitmCertificate();
  }

  Future<MitmCertificate> _create() async {
    _creating = true;
    final MitmCertificate certificate;
    try {
      certificate = await host.client.makeCa();
    } finally {
      _creating = false;
    }
    if (ref.mounted) {
      unawaited(_shareWithRun());
    }
    return certificate;
  }

  /// A Core apart from the one that makes the CA reads a new one only when asked
  /// for it, and drops the one it had when asked while the new one is written.
  Future<void> _shareWithRun() async {
    if (_creating ||
        !_core.toolsNeedNoRun ||
        ref.read(coreStatusProvider) != CoreStatus.connected) {
      return;
    }
    final stale = ref.read(mitmRunStaleProvider.notifier);
    try {
      await host.client.readCa();
      stale.value = false;
    } catch (error) {
      stale.value = true;
      commonPrint.log(
        'The running Core did not read the MITM CA: ${compactError(error)}',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }

  void _readFailed() {
    if (state.hasError && !state.isLoading) {
      ref.invalidateSelf();
    }
  }

  /// A failed read waits for the next caller, or for a Core, to read again.
  Future<MitmCertificate?> current() {
    _readFailed();
    return future;
  }

  Future<MitmCertificate> ensure() async {
    await current();
    if (state.isLoading) {
      return ensure();
    }
    if (state.value case final certificate?) {
      return certificate;
    }
    state = const AsyncLoading();
    try {
      final certificate = await _create();
      if (ref.mounted) {
        state = AsyncData(certificate);
      }
      return certificate;
    } catch (error, stackTrace) {
      if (ref.mounted) {
        state = AsyncError(error, stackTrace);
      }
      rethrow;
    }
  }

  Future<void> regenerate() async {
    final certificate = await _create();
    if (!ref.mounted) {
      return;
    }
    state = AsyncData(certificate);
  }
}

@Riverpod(keepAlive: true)
MitmTrustStore? mitmTrustStore(Ref ref) =>
    system.isDesktop ? const HostTrustStore() : appMitmTrustStore();

/// Whether this device trusts the CA. The host records the one found trusted,
/// which the Core decrypts HTTPS with; on a computer it also looks by itself.
@Riverpod(keepAlive: true)
class MitmTrustState extends _$MitmTrustState {
  @override
  Future<MitmTrustCheck> build() async {
    return _check(await ref.watch(mitmCaProvider.future));
  }

  Future<MitmTrustCheck> _check(MitmCertificate? ca) async {
    final store = ref.read(mitmTrustStoreProvider);
    final check = await switch ((store, ca)) {
      (final HostMitmTrustStore store, _) => store.check(),
      (_, null) => Future.value(const MitmTrustCheck.notGenerated()),
      (null, _) => Future.value(const MitmTrustCheck.notInstalled()),
      (final AppMitmTrustStore store, final ca?) => store.check(
        ca,
        () => ref
            .read(coreHandlerProvider)
            .api
            .issueMitmCertificate(mitmCheckHost),
      ),
    };
    if (store is! HostMitmTrustStore && ref.mounted) {
      await host.client.foundTrusted(check.fingerprint);
    }
    if (ref.mounted) {
      rememberMitmTrust(ref, ca, check.trust);
    }
    return check;
  }

  Future<void>? _refreshing;

  Future<void>? get _running =>
      state.isLoading ? future.then((_) {}, onError: (_) {}) : _refreshing;

  /// Calls while a check runs share it, since each check runs the platform's
  /// trust tools.
  Future<void> refresh() =>
      _running ??
      (_refreshing = _refresh().whenComplete(() => _refreshing = null));

  /// A check that runs already may have looked before the store was changed.
  Future<void> _refreshChanged() async {
    await _running;
    if (ref.mounted) {
      await refresh();
    }
  }

  Future<void> _refresh() async {
    final next = await AsyncValue.guard(
      () async => _check(await ref.read(mitmCaProvider.future)),
    );
    if (ref.mounted) {
      state = next;
    }
  }

  Future<T> _byHost<T>(Future<T> Function() change) async {
    try {
      return await change();
    } finally {
      if (ref.mounted) {
        await _refreshChanged();
      }
    }
  }

  Future<MitmInstallOutcome?> install() => keepOpenDuring(
    () => switch (ref.read(mitmTrustStoreProvider)) {
      final HostMitmTrustStore store => _byHost(store.install),
      final AppMitmTrustStore store => _install(store),
      null => Future.value(),
    },
  );

  Future<MitmInstallOutcome?> _install(AppMitmTrustStore store) async {
    final ca = await ref.read(mitmCaProvider.future);
    if (ca == null || ref.read(isDeveloperBuildProvider)) {
      return null;
    }
    MitmInstallOutcome? outcome;
    try {
      outcome = await store.install(ca);
      return outcome;
    } finally {
      if (store is AndroidMitmTrustStore && ref.mounted) {
        ref.invalidate(rootAccessProvider);
      }
      if (ref.mounted &&
          (outcome == null ||
              outcome == MitmInstallOutcome.installed ||
              outcome == MitmInstallOutcome.untilReboot)) {
        await _refreshChanged();
      }
    }
  }

  Future<MitmRemoveOutcome?> remove() =>
      switch (ref.read(mitmTrustStoreProvider)) {
        final HostMitmTrustStore store => _byHost(store.remove),
        final AppMitmTrustStore store => _remove(store),
        null => Future.value(),
      };

  Future<MitmRemoveOutcome?> _remove(AppMitmTrustStore store) async {
    final ca = await ref.read(mitmCaProvider.future);
    if (ca == null || ref.read(isDeveloperBuildProvider)) {
      return null;
    }
    final MitmRemoveOutcome outcome;
    try {
      outcome = await store.remove(ca);
    } finally {
      if (store is AndroidMitmTrustStore && ref.mounted) {
        ref.invalidate(rootAccessProvider);
      }
    }
    await _refreshChanged();
    return outcome;
  }

  /// False when the old CA is left in the trust store for the user to remove,
  /// as a Developer build always leaves it.
  Future<bool> regenerate() => switch (ref.read(mitmTrustStoreProvider)) {
    final HostMitmTrustStore store => _byHost(() async {
      try {
        return await store.regenerate();
      } finally {
        if (ref.mounted) {
          ref.invalidate(mitmCaProvider);
        }
      }
    }),
    final AppMitmTrustStore? store => _regenerate(store),
  };

  Future<bool> _regenerate(AppMitmTrustStore? store) async {
    final old = await ref.read(mitmCaProvider.future);
    final trust = state.value?.trust;
    var removed = true;
    if (old != null &&
        store != null &&
        (trust == MitmTrust.ready || trust == MitmTrust.untrusted)) {
      try {
        removed =
            !ref.read(isDeveloperBuildProvider) &&
            await store.remove(old) == MitmRemoveOutcome.removed;
      } catch (error) {
        commonPrint.log(
          'Removing the old MITM certificate failed: ${compactError(error)}',
          logLevel: LogLevel.warning,
        );
        removed = false;
      }
      if (store is AndroidMitmTrustStore && ref.mounted) {
        ref.invalidate(rootAccessProvider);
      }
    }
    await ref.read(mitmCaProvider.notifier).regenerate();
    return removed;
  }
}

/// Fetched again while shown, until the connection has closed and none of its
/// requests is pending.
@riverpod
Future<MitmExchangeList> mitmExchanges(Ref ref, int connectionId) async {
  final list = await ref
      .read(coreHandlerProvider)
      .api
      .getMitmExchanges(connectionId);
  final settled =
      list.closed && !list.exchanges.any((exchange) => exchange.pending);
  if (!settled && ref.mounted) {
    ref.refreshWhileVisible(_exchangesRefreshInterval);
  }
  return list;
}

@riverpod
Future<MitmExchange?> mitmExchange(Ref ref, int id) async {
  final exchange = await ref.read(coreHandlerProvider).api.getMitmExchange(id);
  if (exchange != null && exchange.pending && ref.mounted) {
    ref.refreshWhileVisible(_exchangesRefreshInterval);
  }
  return exchange;
}

@riverpod
Future<MitmBodyContent?> mitmBody(
  Ref ref,
  int id, {
  required bool response,
  required String contentType,
}) async {
  final body = await ref
      .read(coreHandlerProvider)
      .api
      .getMitmBody(id, response: response);
  if (body == null) {
    return null;
  }
  final content = await compute(readMitmBody, (
    body,
    contentType,
    grpcOverLimitNote: currentAppLocalizations.mitmGrpcOverLimit(
      mitmGrpcInflateLimit >> 20,
    ),
  ));
  if (content.charset.isEmpty) {
    return content;
  }
  final Uint8List? utf8Bytes;
  try {
    utf8Bytes = await transcodeCharset(
      bytes: content.bytes,
      label: content.charset,
      lossy: content.truncated,
    );
  } catch (error) {
    commonPrint.log('Reading ${content.charset} failed: $error');
    return content;
  }
  if (utf8Bytes == null) {
    return content;
  }
  return compute(readMitmCharsetText, (content, utf8Bytes, contentType));
}

/// Whether the user was told, this run, what a copied or exported request
/// can carry.
@Riverpod(keepAlive: true)
class MitmExportWarned extends _$MitmExportWarned {
  @override
  bool build() => false;

  void accept() => state = true;
}

@riverpod
List<MitmModule> mitmModulesToAgree(Ref ref) => [
  for (final module
      in ref.watch(mitmModulesProvider).value ?? const <MitmModule>[])
    if (module.awaitsConsent) module,
];

/// Why the Core skips each of the user's hostnames, by the line.
@riverpod
Future<Map<String, String>> mitmHostnameIssues(Ref ref) async {
  final hostname = ref.watch(
    patchClashConfigProvider.select((state) => state.mitm.hostname),
  );
  if (hostname.isEmpty) {
    return const {};
  }
  final check = await _checkOf(ref, MitmRules(hostname: hostname));
  return check.issues[MitmList.hostname] ?? const {};
}

typedef _MitmLineCheck = ({
  Map<MitmList, Map<String, String>> issues,
  Map<MitmList, Map<String, MitmLineView>> views,
});

Future<_MitmLineCheck> _checkOf(Ref ref, MitmRules mitm) async {
  final check = await ref.read(coreHandlerProvider).api.checkMitmRules(mitm);
  Map<MitmList, Map<String, T>> byLine<T>(Map<MitmList, Map<int, T>> lists) => {
    for (final MapEntry(key: list, value: lines) in lists.entries)
      list: {
        for (final MapEntry(key: index, :value) in lines.entries)
          ?mitm.linesOf(list).elementAtOrNull(index): value,
      },
  };
  return (issues: byLine(check.issues), views: byLine(check.views));
}

/// A line of one of a module's lists, as the module writes it, with how the
/// Core reads it or why it does not apply.
typedef MitmModuleLine = ({
  int line,
  String text,
  String? issue,
  MitmLineView? view,
});

typedef MitmModuleDetails = ({
  MitmModuleRead read,
  Map<MitmList, List<MitmModuleLine>> lists,
  String source,
});

typedef MitmHostRow = ({String host, bool exclude, String? issue});

String mitmHostText(MitmHostEntry entry) => switch (entry.port) {
  final port? when entry.host.contains(':') => '[${entry.host}]:$port',
  final port? => '${entry.host}:$port',
  null => entry.host,
};

/// An issue the Core gives no item for stays with its whole line.
bool _reasonsCover(MitmLineView? view) =>
    view is MitmHostsView && view.entries.any((entry) => entry.reason != null);

final _hostRows = Expando<List<MitmHostRow>>();
final _hostSearchTexts = Expando<({String excluded, List<String> texts})>();

extension MitmModuleDetailsExt on MitmModuleDetails {
  MitmNetwork get network => MitmNetwork.fromCoreJson(read.network);

  List<String> hostsOf(MitmList list) => [
    for (final line in lists[list] ?? const <MitmModuleLine>[])
      if (line.view case MitmHostsView(:final entries))
        for (final entry in entries)
          if (!entry.exclude && entry.reason == null) mitmHostText(entry),
  ];

  List<MitmHostRow> get hostRows => _hostRows[lists] ??= [
    for (final line
        in lists[MitmList.hostname] ?? const <MitmModuleLine>[]) ...[
      if (line.view case MitmHostsView(:final entries))
        for (final entry in entries)
          (
            host: mitmHostText(entry),
            exclude: entry.exclude,
            issue: entry.reason,
          ),
      if (line.issue case final issue? when !_reasonsCover(line.view))
        (host: line.text, exclude: false, issue: issue),
    ],
  ];

  /// What a search matches in each of [hostRows], made once per label for
  /// the excluded ones: the rows are records, which an [Expando] cannot key.
  List<String> hostSearchTexts(String excluded) {
    final rows = hostRows;
    if (_hostSearchTexts[rows] case final cached?
        when cached.excluded == excluded) {
      return cached.texts;
    }
    final texts = [
      for (final row in rows)
        SearchQuery.textOf([row.host, row.issue, if (row.exclude) excluded]),
    ];
    _hostSearchTexts[rows] = (excluded: excluded, texts: texts);
    return texts;
  }

  List<String> get clientSources => [
    for (final line
        in lists[MitmList.clientSourceAddress] ?? const <MitmModuleLine>[])
      if (line.view case MitmSourcesView(:final entries))
        for (final entry in entries)
          if (!entry.exclude) entry.network,
  ];
}

Future<MitmModuleDetails> readMitmModule(
  Ref ref,
  MitmModule module,
  String source,
) => ref
    .read(coreHandlerProvider)
    .api
    .getMitmModuleRead(
      source,
      arguments: module.arguments,
      attachments: mitmAttachments(module),
      language: mitmModuleLanguage,
      systemVersion: mitmModuleSystemVersion,
      map: _detailsOf(source),
    );

/// Keep `ref` out of the closure sent to the decoding isolate.
MitmModuleDetails Function(MitmModuleRead, MitmCheck) _detailsOf(
  String source,
) =>
    (read, check) => mitmModuleDetailsOf(source, read, check);

MitmModuleDetails mitmModuleDetailsOf(
  String source,
  MitmModuleRead read,
  MitmCheck check,
) {
  final lines = source.split(RegExp(r'\r\n|\r|\n'));
  return (
    read: read,
    source: source,
    lists: {
      for (final list in MitmList.values)
        list: [
          for (final index in {
            ...?check.views[list]?.keys,
            ...?check.issues[list]?.keys,
          }.sorted((a, b) => a.compareTo(b)))
            (
              line: index,
              text: lines.elementAtOrNull(index - 1)?.trim() ?? '',
              issue: check.issues[list]?[index],
              view: check.views[list]?[index],
            ),
        ],
    },
  );
}

/// A module that fails to read adds nothing, so the VPN can still start.
@riverpod
Future<List<({MitmModule module, MitmModuleDetails details})>>
enabledMitmModules(Ref ref) async {
  if (!ref.watch(
    patchClashConfigProvider.select((state) => state.mitm.enable),
  )) {
    return const [];
  }
  final modules = await ref.watch(mitmModulesProvider.future);
  final read = <({MitmModule module, MitmModuleDetails details})>[];
  for (final module in modules.where((module) => module.enabled)) {
    try {
      final details = await ref.watch(
        mitmModuleContentProvider(module.id).future,
      );
      if (details != null) {
        read.add((module: module, details: details));
      }
    } catch (e) {
      commonPrint.log(
        'MITM module ${module.name}: ${compactError(e)}',
        logLevel: LogLevel.warning,
      );
    }
  }
  return read;
}

typedef MitmNetworkChangeState = ({
  MitmNetworkChange change,
  bool overridesYours,
  String? replacedBy,
});

/// A list goes over the user's only when it replaces it whole, a per-domain
/// entry only where the user wrote that domain.
bool mitmChangeOverridesUser(
  MitmNetworkChange change, {
  required ProfileOverrides overrides,
  required Map<String, String> hosts,
  required List<String>? vpnExclusions,
}) {
  bool dnsKey(DnsOverrideKey key) => overrides.dnsOverrideKeys.contains(key);
  return switch (change.key) {
    MitmNetworkKey.nameserver =>
      change.replaces && dnsKey(DnsOverrideKey.nameserver),
    MitmNetworkKey.defaultNameserver =>
      change.replaces && dnsKey(DnsOverrideKey.defaultNameserver),
    MitmNetworkKey.fakeIpFilter =>
      change.replaces && dnsKey(DnsOverrideKey.fakeIpFilter),
    MitmNetworkKey.nameserverPolicy =>
      dnsKey(DnsOverrideKey.nameserverPolicy) &&
          overrides.dns.nameserverPolicy.servers.containsKey(change.entry),
    MitmNetworkKey.hosts => hosts.containsKey(change.entry),
    MitmNetworkKey.routeExcludeAddress =>
      change.replaces &&
          (vpnExclusions?.isNotEmpty ??
              overrides.tunOverrideKeys.contains(
                TunOverrideKey.routeExcludeAddress,
              )),
    MitmNetworkKey.bypassDomain => change.replaces,
    MitmNetworkKey.routeAddress => false,
  };
}

@riverpod
Future<List<MitmNetworkChangeState>> mitmModuleNetworkChanges(
  Ref ref,
  int id,
) async {
  final overrides = ref.watch(
    profileOverridesProvider(ref.watch(currentProfileIdProvider)),
  );
  final hosts = ref.watch(
    patchClashConfigProvider.select((state) => state.hosts),
  );
  final vpnExclusions = system.isMobile
      ? ref.watch(
          patchClashConfigProvider.select(
            (state) => state.tun.routeExcludeAddress,
          ),
        )
      : null;
  final changes =
      (await ref.watch(
        mitmModuleContentProvider(id).future,
      ))?.network.changes ??
      const [];
  if (changes.isEmpty) {
    return const [];
  }
  final modules = await ref.watch(mitmModulesProvider.future);
  final later = <(String, MitmNetwork)>[];
  for (final module in modules.skipWhile((module) => module.id != id).skip(1)) {
    if (!module.enabled) {
      continue;
    }
    final MitmModuleDetails? details;
    try {
      details = await ref.watch(mitmModuleContentProvider(module.id).future);
    } catch (_) {
      continue;
    }
    if (details != null && !details.network.isEmpty) {
      later.add((module.name, details.network));
    }
  }
  return [
    for (final change in changes)
      (
        change: change,
        overridesYours: mitmChangeOverridesUser(
          change,
          overrides: overrides,
          hosts: hosts,
          vpnExclusions: vpnExclusions,
        ),
        replacedBy: later
            .lastWhereOrNull((module) => change.replacedBy(module.$2))
            ?.$1,
      ),
  ];
}

typedef MitmTakeover = ({
  Map<MitmNetworkKey, String> keys,
  Map<String, String> hosts,
  Map<String, String> nameserverPolicy,
});

/// The module that last replaces each setting, for the setting's own page to
/// name; a module that only adds to a list leaves it the user's.
@riverpod
Future<MitmTakeover> mitmTakeover(Ref ref) async {
  final keys = <MitmNetworkKey, String>{};
  final hosts = <String, String>{};
  final nameserverPolicy = <String, String>{};
  for (final enabled in await ref.watch(enabledMitmModulesProvider.future)) {
    final name = enabled.module.name;
    for (final change in enabled.details.network.changes) {
      switch (change.key) {
        case MitmNetworkKey.hosts:
          hosts[change.entry!] = name;
        case MitmNetworkKey.nameserverPolicy:
          nameserverPolicy[change.entry!] = name;
        case final key when change.replaces:
          keys[key] = name;
        default:
          break;
      }
    }
  }
  return (keys: keys, hosts: hosts, nameserverPolicy: nameserverPolicy);
}

/// The modules in force by the names the profile gives them.
@riverpod
Future<Map<String, MitmModuleStatus>> mitmModuleStatus(Ref ref) async {
  ref.watch(
    coreStatusProvider.select((status) => status == CoreStatus.connected),
  );
  final modules = await ref.read(coreHandlerProvider).api.getMitmModuleStatus();
  return {for (final module in modules) module.name: module};
}

Duration? _noRetry(int retryCount, Object error) => null;

/// Whether a Core is there to read modules.
@riverpod
bool mitmModulesReadable(Ref ref) =>
    ref.watch(coreHandlerProvider).toolsNeedNoRun ||
    ref.watch(
      coreStatusProvider.select((status) => status == CoreStatus.connected),
    );

/// Null while the module's file is not on disk.
@Riverpod(retry: _noRetry)
class MitmModuleContent extends _$MitmModuleContent {
  static const _readAgainSeconds = [1, 2, 4, 8, 16, 32, 60];

  @override
  Future<MitmModuleDetails?> build(int id) async {
    final ref = this.ref;
    final module = ref.watch(
      mitmModulesProvider.select(
        (state) => state.value?.firstWhereOrNull((item) => item.id == id),
      ),
    );
    if (module == null) {
      return null;
    }
    final readable = ref.watch(mitmModulesReadableProvider);
    MitmModuleDetails? details;
    try {
      return details = await _read(ref, module);
    } finally {
      if (details == null && readable && module.enabled && ref.mounted) {
        _readAgainLater(ref, module, 0);
      }
    }
  }

  Future<MitmModuleDetails?> _read(Ref ref, MitmModule module) async {
    final text = await mitmModuleText(module);
    return text == null ? null : readMitmModule(ref, module, text);
  }

  // Not Riverpod's retry, which holds `future`, and so every apply, until it ends.
  void _readAgainLater(Ref ref, MitmModule module, int attempt) {
    final seconds =
        _readAgainSeconds[min(attempt, _readAgainSeconds.length - 1)];
    final timer = Timer(Duration(seconds: seconds), () async {
      final result = await AsyncValue.guard(() => _read(ref, module));
      if (!ref.mounted) return;
      state = result;
      if (result.value == null) _readAgainLater(ref, module, attempt + 1);
    });
    ref.onDispose(timer.cancel);
  }
}

Future<String?> mitmModuleText(MitmModule module) async {
  final file = File(await module.path);
  if (!await file.exists()) return null;
  return compute(_readModuleText, file.path);
}

/// A module runs to hundreds of kilobytes, too long to decode on the UI isolate
/// while a page that shows it moves in.
String _readModuleText(String path) => File(path).readAsStringSync();
