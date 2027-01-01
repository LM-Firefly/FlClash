import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'requests_detail_pane.dart';
import 'requests_memory.dart';

class DnsSegmentController {
  final WidgetRef _ref;
  final bool Function() _isMounted;

  final feed = DnsQueryFeed();
  final filters = dnsFilters();
  final selected = ValueNotifier<DnsQuery?>(null);
  late final LiveContent live;
  ProviderSubscription<Object>? _queriesSubscription;

  List<DnsQuery>? _offered;

  DnsSegmentController({
    required WidgetRef ref,
    required RequestsEntry? entry,
    required bool Function() isMounted,
    required bool Function() isShowing,
    required void Function(VoidCallback, {Object key}) updateWhenRouteSettled,
  }) : _ref = ref,
       _isMounted = isMounted {
    live = LiveContent(
      hold: updateWhenRouteSettled,
      rests: () => !isShowing() && feed.following,
      show: () => feed.offer(_ref.read(dnsQueriesProvider).list),
    );
    rememberFilters(ref, RequestsSegment.dns, filters, entry: entry);
    feed.addListener(_offer);
    live.showWhenStill();
    _queriesSubscription = _ref.listenManual(
      dnsQueriesProvider,
      (_, _) => live.changed(),
    );
  }

  CoreController get _core => _ref.read(coreHandlerProvider);

  void follow() {
    feed.following = true;
    live.showWhenStill();
  }

  void search(String query) => feed.search(query);

  bool select(DnsQuery dnsQuery, {required bool split}) =>
      chooseRow(selected, dnsQuery, split: split);

  void clearSelection() => selected.value = null;

  Future<void> clearCache(AppLocalizations appLocalizations) async {
    var cleared = false;
    try {
      await _core.api.clearDnsCache();
      cleared = true;
    } catch (error) {
      commonPrint.log(
        'clearDnsCache error: $error',
        logLevel: coreFailureLogLevel(error),
      );
    }
    if (!_isMounted()) {
      return;
    }
    dialogs.showBanner(
      cleared
          ? appLocalizations.dnsCacheCleared
          : appLocalizations.clearDnsCacheFailed,
      level: cleared ? BannerLevel.success : BannerLevel.error,
    );
  }

  void dispose() {
    live.dispose();
    _queriesSubscription?.close();
    _queriesSubscription = null;
    feed
      ..removeListener(_offer)
      ..dispose();
    filters.dispose();
    selected.dispose();
  }

  void _offer() {
    final shown = feed.items;
    if (identical(shown, _offered)) {
      return;
    }
    _offered = shown;
    filters.offer(shown);
    final current = selected.value;
    if (current != null && !shown.any((query) => identical(query, current))) {
      selected.value = null;
    }
  }
}
