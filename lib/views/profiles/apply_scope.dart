import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Long enough that a quick apply still reads as one, not as a flicker.
const _minApplyingDuration = Duration(milliseconds: 600);

/// Offers to apply the edits of the current profile. On closing, what changed of
/// the running profile is applied, whichever one was edited: they share proxies.
class ApplyScope extends ConsumerStatefulWidget {
  final int profileId;
  final Widget Function(BuildContext context, IconButtonData? applyAction)
  builder;

  const ApplyScope({super.key, required this.profileId, required this.builder});

  @override
  ConsumerState<ApplyScope> createState() => _ApplyScopeState();
}

class _ApplyScopeState extends ConsumerState<ApplyScope> {
  late final SetupAction _setupAction;
  var _applying = false;

  @override
  void initState() {
    super.initState();
    _setupAction = ref.read(setupActionProvider.notifier);
  }

  Future<void> _handleApply() async {
    final appLocalizations = context.appLocalizations;
    setState(() {
      _applying = true;
    });
    try {
      final (applied, _) = await (
        globalState.safeRun(_setupAction.applyProfile),
        Future<void>.delayed(_minApplyingDuration),
      ).wait;
      if (applied == true && mounted) {
        dialogs.showBanner(
          appLocalizations.applied,
          level: BannerLevel.success,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _applying = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final (isConnected, unapplied) = ref.watch(
      runStateProvider.select(
        (run) => (run.core == CoreStatus.connected, run.unapplied),
      ),
    );
    final isRunning =
        isConnected && ref.watch(currentProfileIdProvider) == widget.profileId;
    final applyAction = isRunning
        ? IconButtonData(
            glyph: AppGlyphs.apply,
            tooltip: context.appLocalizations.applyNow,
            isLoading: _applying,
            onPressed: unapplied ? _handleApply : null,
          )
        : null;
    return ProfileIdProvider(
      profileId: widget.profileId,
      child: Builder(
        builder: (context) => widget.builder(context, applyAction),
      ),
    );
  }

  @override
  void dispose() {
    _setupAction.autoApplyEdits();
    super.dispose();
  }
}
