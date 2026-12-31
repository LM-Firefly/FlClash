import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/mitm_trust.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/mitm_trust.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/config/mitm_certificate.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'requests_detail_pane.dart';
import 'requests_memory.dart';

/// No listed host and no module to list one: capture records nothing.
bool httpCaptureHasNoHost(PatchClashConfig state, bool hasModule) =>
    !hasModule && state.mitm.hostname.every((line) => line.startsWith('-'));

bool _watchHasNoHost(WidgetRef ref) {
  final hasModule = ref.watch(shownHasModuleProvider);
  return ref.watch(
    patchClashConfigProvider.select(
      (state) => httpCaptureHasNoHost(state, hasModule),
    ),
  );
}

enum CaptureStatus {
  off,
  notRunning,
  needsCertificate,
  needsHost,
  recording;

  Color? dotOf(ColorScheme colorScheme) => switch (this) {
    off => null,
    recording => colorScheme.successFill,
    _ => colorScheme.warningFill,
  };
}

CaptureStatus watchCaptureStatus(WidgetRef ref) {
  if (!ref.watch(
    patchClashConfigProvider.select((state) => state.mitm.capturesHttp),
  )) {
    return CaptureStatus.off;
  }
  if (ref.watch(coreStatusProvider) == CoreStatus.disconnected) {
    return CaptureStatus.notRunning;
  }
  if (watchNeedsCertificate(ref)) {
    return CaptureStatus.needsCertificate;
  }
  return _watchHasNoHost(ref)
      ? CaptureStatus.needsHost
      : CaptureStatus.recording;
}

bool watchNeedsCertificate(WidgetRef ref) {
  if (ref.watch(
    patchClashConfigProvider.select((state) => state.mitm.decryptUntrusted),
  )) {
    return false;
  }
  return ref.watch(shownMitmTrustProvider.select(_isUntrusted));
}

/// False while a check runs and where one fails, which say nothing either way.
bool _isUntrusted(AsyncValue<MitmTrustCheck> state) =>
    !state.isLoading &&
    !state.hasError &&
    state.value?.trust != MitmTrust.ready;

Future<void> turnOnHttpCapture(BuildContext context, WidgetRef ref) async {
  final config = ref.read(patchClashConfigProvider.notifier);
  if (!ref.read(patchClashConfigProvider).mitm.enable) {
    final appLocalizations = context.appLocalizations;
    final ca = ref.read(mitmCaProvider.notifier);
    final confirmed = await dialogs.showMessage(
      title: appLocalizations.captureTurnOn,
      message: TextSpan(text: appLocalizations.captureTurnOnTip),
      confirmText: appLocalizations.turnOn,
    );
    if (confirmed != true ||
        !await ensureMitmCertificate(
          ca,
          appLocalizations.generateCertificate,
        )) {
      return;
    }
  }
  config.update(
    (state) =>
        state.copyWith(mitm: state.mitm.copyWith(enable: true, capture: true)),
  );
}

/// The Core drops its records as capture turns off.
Future<void> turnOffHttpCapture(BuildContext context, WidgetRef ref) async {
  final config = ref.read(patchClashConfigProvider.notifier);
  final appLocalizations = context.appLocalizations;
  final count = await _countHttpRecords(ref);
  if (count > 0) {
    final confirmed = await dialogs.showMessage(
      title: appLocalizations.captureTurnOff,
      message: TextSpan(text: appLocalizations.captureTurnOffTip(count)),
      confirmText: appLocalizations.turnOff,
      destructive: true,
    );
    if (confirmed != true) {
      return;
    }
  }
  config.update(
    (state) => state.copyWith(mitm: state.mitm.copyWith(capture: false)),
  );
}

Future<int> _countHttpRecords(WidgetRef ref) async {
  if (ref.read(coreStatusProvider) != CoreStatus.connected) {
    return 0;
  }
  try {
    final page = await ref.read(coreHandlerProvider).api.mitmQuery(limit: 1);
    return page.held;
  } catch (error) {
    commonPrint.log(
      'mitmQuery error: $error',
      logLevel: coreFailureLogLevel(error),
    );
    return 0;
  }
}

List<PopupMenuItem> captureLimitItems(
  WidgetRef ref,
  AppLocalizations appLocalizations,
) {
  final limit = ref.read(patchClashConfigProvider).mitm.captureLimit;
  final options = mitmCaptureOptions.contains(limit)
      ? mitmCaptureOptions
      : ([...mitmCaptureOptions, limit]..sort());
  return [
    for (final (index, option) in options.indexed)
      PopupMenuItem(
        label: '$option',
        checked: option == limit,
        section: index == 0
            ? PopupMenuSection(title: appLocalizations.httpCaptureLimit)
            : null,
        onPressed: () => ref
            .read(patchClashConfigProvider.notifier)
            .update(
              (state) => state.copyWith(
                mitm: state.mitm.copyWith(captureEntries: option),
              ),
            ),
      ),
  ];
}

class HttpSegmentController {
  final WidgetRef _ref;
  final MitmQuery? _httpQuery;
  final bool Function() _isMounted;

  final feed = HttpRequestFeed();
  final filters = httpFilters();
  final selected = ValueNotifier<int?>(null);
  ProviderSubscription<bool>? _capturingSubscription;
  ProviderSubscription<int>? _endedSessionsSubscription;

  List<MitmExchangeSummary>? _offered;
  var _runs = 0;
  var _failing = false;

  HttpSegmentController({
    required WidgetRef ref,
    required MitmQuery? httpQuery,
    required bool Function() isMounted,
  }) : _ref = ref,
       _httpQuery = httpQuery,
       _isMounted = isMounted {
    rememberFilters(ref, RequestsSegment.http, filters);
    feed.addListener(_offer);
    _capturingSubscription = _ref.listenManual(
      patchClashConfigProvider.select((state) => state.mitm.capturesHttp),
      (_, capturing) {
        if (!capturing) {
          _failing = false;
          selected.value = null;
          feed.reset();
          feed.hovered = false;
        }
      },
    );
    _endedSessionsSubscription = _ref.listenManual(endedCoreSessionsProvider, (
      _,
      _,
    ) {
      feed.reset();
      selected.value = null;
    });
  }

  CoreController get _core => _ref.read(coreHandlerProvider);

  Future<void> poll() async {
    final query =
        _httpQuery ??
        (_ref.read(coreStatusProvider) == CoreStatus.connected
            ? _core.api.mitmQuery
            : null);
    if (query == null ||
        !_ref.read(patchClashConfigProvider).mitm.capturesHttp) {
      return;
    }
    Object? failure;
    try {
      await feed.read(query);
    } catch (error) {
      final logLevel = coreFailureLogLevel(error);
      commonPrint.log('mitmQuery error: $error', logLevel: logLevel);
      // At debug the Core is only on its way out, which the page tells of.
      failure = logLevel == LogLevel.debug ? null : error;
    }
    if (!_isMounted()) {
      return;
    }
    if (failure != null && !_failing) {
      final appLocalizations = currentAppLocalizations;
      dialogs.showBanner(
        '${appLocalizations.httpRequestsReadFailed}\n'
        '${userFacingErrorMessage(failure, appLocalizations)}',
        level: BannerLevel.error,
      );
    }
    _failing = failure != null;
    final restarted = feed.runs != _runs;
    _runs = feed.runs;
    final current = selected.value;
    if (current != null &&
        (restarted || !feed.items.any((item) => item.id == current))) {
      selected.value = null;
    }
  }

  void search(String query) => feed.search(query);

  bool select(MitmExchangeSummary exchange, {required bool split}) =>
      chooseRow(selected, exchange.id, split: split);

  void clearSelection() => selected.value = null;

  void dispose() {
    _capturingSubscription?.close();
    _capturingSubscription = null;
    _endedSessionsSubscription?.close();
    _endedSessionsSubscription = null;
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
  }
}

class HttpSegmentList extends ConsumerWidget {
  final HttpSegmentController controller;
  final ScrollController scrollController;
  final ValueChanged<MitmExchangeSummary> onSelect;

  const HttpSegmentList({
    super.key,
    required this.controller,
    required this.scrollController,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    return HttpRequestList(
      feed: controller.feed,
      filters: controller.filters,
      scrollController: scrollController,
      selected: controller.selected,
      onSelect: onSelect,
      emptyDescription: _watchHasNoHost(ref)
          ? appLocalizations.httpCaptureNoHosts
          : null,
    );
  }
}
