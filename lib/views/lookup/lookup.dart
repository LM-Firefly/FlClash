import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/lookup_target.dart';
import 'package:fl_clash/features/connection/tracker_app_well.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'lookup_result.dart';
import 'lookup_run.dart';

const _recentHosts = 20;
const _pendingDelay = Duration(milliseconds: 200);

class LookupView extends ConsumerStatefulWidget {
  const LookupView({super.key});

  @override
  ConsumerState<LookupView> createState() => _LookupViewState();
}

class _LookupViewState extends ConsumerState<LookupView> {
  late final ScrollController _scroll;
  final _text = TextEditingController();
  final _focus = FocusNode();
  late List<TrackerInfo> _recent;
  Timer? _pending;

  /// What the list goes by, which follows [_text] only as it is typed in.
  String _typed = '';
  bool _invalid = false;
  LookupRun? _run;

  /// The last run with something to show, up until the next one has.
  LookupRun? _shown;

  @override
  void initState() {
    super.initState();
    _scroll = sheetScrollController(context);
    _recent = _takeRecent();
  }

  @override
  void dispose() {
    _pending?.cancel();
    _scroll.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  List<TrackerInfo> _takeRecent() {
    final seen = <String>{};
    return ref
        .read(requestsProvider)
        .recentReversed(maxRequestsLength)
        .where((info) {
          final host = info.metadata.host;
          return host.isNotEmpty &&
              InternetAddress.tryParse(host) == null &&
              seen.add(host.toLowerCase());
        })
        .take(_recentHosts)
        .toList();
  }

  void _handleTyped(String text) => setState(() {
    _typed = text.trim();
    _invalid = false;
    if (_typed.isEmpty) {
      _run = null;
      _shown = null;
      _recent = _takeRecent();
    }
  });

  void _submit() {
    final text = _text.text.trim();
    if (text.isEmpty || !ref.read(coreHasConfigProvider)) {
      return;
    }
    _focus.unfocus();
    _pending?.cancel();
    final target = lookupTargetOf(text);
    if (target == null) {
      setState(() {
        _typed = text;
        _invalid = true;
        _run = null;
        _shown = null;
      });
      return;
    }
    final run = _run = LookupRun(target);
    _pending = Timer(_pendingDelay, () => _answer(run, () => run.slow = true));
    run.start(
      ref.read(coreHandlerProvider).api,
      (change) => _answer(run, change),
    );
  }

  void _answer(LookupRun run, void Function() change) {
    if (!mounted || !identical(run, _run)) {
      return;
    }
    setState(() {
      change();
      if (!identical(run, _shown)) {
        _shown = run;
        _invalid = false;
        _typed = _text.text.trim();
        if (_scroll.hasClients) {
          _scroll.jumpTo(0);
        }
      }
    });
  }

  void _lookUp(String text) {
    _text.text = text;
    _submit();
  }

  Future<void> _paste() async {
    final appLocalizations = context.appLocalizations;
    await globalState.safeRun(() async {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted) {
        return;
      }
      final text = data?.text?.trim() ?? '';
      if (text.isEmpty) {
        throw MessageException(appLocalizations.lookupInvalidTip);
      }
      _lookUp(text);
    });
  }

  Widget _buildField(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Padding(
      padding: context.listInsets.page(top: 8, bottom: 16),
      child: GooSurface(
        glass: LiquidGlassScope.of(context)
            ? LiquidGlassStyle.regular(colorScheme)
            : null,
        color: context.raisedSurfaceLevel.colorOf(colorScheme),
        child: ElasticPress(
          child: GooPane(
            child: SearchField(
              controller: _text,
              focusNode: _focus,
              autofocus: !ViewScope.isMobileOf(context),
              hintText: context.appLocalizations.lookupHint,
              autocorrect: false,
              enableIMEPersonalizedLearning: false,
              onChanged: _handleTyped,
              onSubmitted: _submit,
              action: _buildSubmitButton(context),
            ),
          ),
        ),
      ),
    );
  }

  NullStatus? _statusOf(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    if (!ref.watch(coreHasConfigProvider)) {
      return NullStatus(
        illustration: Illustration.search,
        label: appLocalizations.memoryCoreNotRunning,
        description: appLocalizations.lookupStoppedTip,
      );
    }
    if (_invalid) {
      return NullStatus(
        illustration: Illustration.search,
        label: appLocalizations.lookupInvalid,
        description: appLocalizations.lookupInvalidTip,
      );
    }
    if (_typed.isEmpty && _shown == null && _recent.isEmpty) {
      return NullStatus(
        illustration: Illustration.search,
        label: appLocalizations.lookupIdle,
        description: appLocalizations.lookupIdleTip,
        action: PasteScope.canPasteOf(context)
            ? FilledButton(
                onPressed: _paste,
                child: Text(appLocalizations.lookupPaste),
              )
            : null,
      );
    }
    return null;
  }

  Widget _buildRecent(BuildContext context) {
    final query = _typed.toLowerCase();
    return generateSection(
      title: context.appLocalizations.recentRequests,
      items: [
        for (final info in _recent)
          if (info.metadata.host.toLowerCase().contains(query))
            DecorationListItem(
              key: ValueKey(info.metadata.host),
              leading: TrackerAppWell(
                trackerInfo: info,
                size: 28,
                showsState: false,
              ),
              title: Text(
                info.metadata.host,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onPressed: () => _lookUp(info.metadata.host),
            ),
      ],
    );
  }

  Widget _buildSubmitButton(BuildContext context) {
    final colorScheme = context.colorScheme;
    final canLookUp = ref.watch(coreHasConfigProvider);
    return SizedBox.square(
      dimension: TonalButtonSize.bar.button,
      child: Center(
        child: ValueListenableBuilder(
          valueListenable: _text,
          builder: (context, value, _) => IconButton(
            tooltip: context.appLocalizations.lookup,
            onPressed: canLookUp && value.text.trim().isNotEmpty
                ? _submit
                : null,
            style: ButtonStyle.from(
              foregroundColor: colorScheme.onPrimary,
              disabledForegroundColor: colorScheme.onSurface.opacity38,
              backgroundColor: colorScheme.primary,
              disabledBackgroundColor: colorScheme.onSurface.opacity12,
              fixedSize: Size.square(TonalButtonSize.compact.button),
              minimumSize: Size.square(TonalButtonSize.compact.button),
              padding: EdgeInsets.zero,
              iconSize: TonalButtonSize.compact.icon,
              tapTargetSize: TapTargetSize.padded,
              ringStandsOff: true,
            ),
            icon: const GlyphIcon(AppGlyphs.arrowForward, fill: 1),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    return Scaffold(
      title: context.appLocalizations.lookup,
      header: _buildField(context),
      body: ListTextScope(
        scale: ListTextScale.compact,
        child: Builder(
          builder: (context) =>
              _statusOf(context) ??
              SectionsView(
                controller: _scroll,
                children: [
                  if (shown == null)
                    _buildRecent(context)
                  else
                    ...lookupSections(context, shown),
                ],
              ),
        ),
      ),
    );
  }
}
