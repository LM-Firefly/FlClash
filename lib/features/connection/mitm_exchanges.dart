import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'http_requests.dart';
import 'mitm_exchange_detail.dart';
import 'mitm_exchange_menu.dart';

/// The requests captured on a decrypted connection.
class MitmExchangesView extends ConsumerWidget {
  final TrackerInfo trackerInfo;

  /// Whether the Core session the connection was made in has ended.
  final bool ended;

  const MitmExchangesView({
    super.key,
    required this.trackerInfo,
    this.ended = false,
  });

  void _open(BuildContext context, int id) {
    final pane = DetailPane.maybeOf(context);
    if (pane == null) {
      showNestedSheet<void>(context, builder: (_) => MitmExchangeView(id: id));
      return;
    }
    pane.push(
      back: trackerInfo.title,
      builder: (_) => MitmExchangeView(id: id, inPane: true),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final modules = watchLocalMitmModules(ref);
    final (list, loading, error) = ended
        ? (null, false, null)
        : ref.watch(
            mitmExchangesProvider(trackerInfo.id).select(
              (value) => (
                value.value,
                !value.hasValue && (value.isLoading || value.retrying),
                value.hasValue || value.retrying ? null : value.error,
              ),
            ),
          );
    final errorText = error == null
        ? null
        : userFacingErrorMessage(error, appLocalizations);
    final exchanges = list?.exchanges ?? const <MitmExchangeSummary>[];
    final since = list?.since;
    final missing =
        ended || (since != null && trackerInfo.start.isBefore(since));
    return NullStatusSwitcher(
      isLoading: loading,
      isEmpty: exchanges.isEmpty,
      nullStatus: NullStatus(
        label: errorText != null
            ? appLocalizations.httpRequestsReadFailed
            : list?.capturing == false
            ? appLocalizations.httpCaptureOff
            : missing
            ? appLocalizations.httpRequestsMissing
            : appLocalizations.noHttpRequests,
        description: errorText,
        action: errorText == null
            ? null
            : TonalButton(
                size: TonalButtonSize.bar,
                glyph: AppGlyphs.copy,
                label: appLocalizations.copy,
                onPressed: () => dialogs.copy(errorText),
              ),
        illustration: NullStatusIllustration.requests,
      ),
      child: CustomScrollView(
        slivers: [
          SliverSections(
            bottom: context.listInsets.margin,
            slivers: [
              generateSliverSection(
                items: exchanges,
                itemBuilder: (exchange) => ContextMenuRegion(
                  menuItems: mitmExchangeMenuItems(
                    context,
                    ref,
                    url: exchange.url,
                    pending: exchange.pending,
                    status: exchange.status,
                    responseSize: exchange.responseSize,
                    modules: modules,
                    load: () => ref
                        .read(coreHandlerProvider)
                        .api
                        .getMitmExchange(exchange.id),
                  ),
                  child: HttpRequestRow(
                    exchange: exchange,
                    onPressed: () => _open(context, exchange.id),
                  ),
                ),
                footer: missing ? appLocalizations.httpRequestsMissing : null,
                last: true,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
