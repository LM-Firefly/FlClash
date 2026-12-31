import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/app_update.dart';
import 'package:fl_clash/host/window_requests.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _leavesAfter = Duration(seconds: 30);

bool isUnpackedImage(String executable) =>
    executable.contains('/appimage_extracted_');

/// Ends the app some time after its window was hidden, where the host goes on
/// without it.
class LeaveManager extends ConsumerStatefulWidget {
  final ValueListenable<bool> shown;
  final bool stays;
  final Widget child;

  const LeaveManager({
    super.key,
    required this.shown,
    this.stays = false,
    required this.child,
  });

  @override
  ConsumerState<LeaveManager> createState() => _LeaveManagerState();
}

class _LeaveManagerState extends ConsumerState<LeaveManager> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.shown.addListener(_turned);
    _turned();
  }

  void _turned() {
    final told = host.client.send(HostApi.uiShown(shown: widget.shown.value));
    unawaited(told.onError<Object>((error, _) => _warn(error)));
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = widget.shown.value || widget.stays
        ? null
        : Timer(_leavesAfter, () => unawaited(_leave()));
  }

  bool get _mayLeave =>
      mounted &&
      !widget.shown.value &&
      !isKeptOpen &&
      ref.read(initProvider) &&
      // The next app does not check again, so it could not ask in this one's place.
      !ref.read(updateActionProvider.notifier).isBusy &&
      switch (ref.read(appUpdateStateProvider)) {
        AppUpdateStateIdle() || AppUpdateStateReady() => true,
        AppUpdateStateChecking() || AppUpdateStateDownloading() => false,
      };

  Future<void> _leave() async {
    try {
      if (_mayLeave && await _isLetGo()) {
        windowPort?.forceExit();
        return;
      }
    } catch (error) {
      _warn(error);
    }
    if (mounted) {
      _schedule();
    }
  }

  Future<bool> _isLetGo() async {
    await host.flushSettings();
    if (!_mayLeave) {
      return false;
    }
    final page = LeftPage(
      ref.read(currentPageLabelProvider),
      ref.read(keptScrollsProvider).offsets,
    );
    // It fails where the window was asked for since it was hidden. Once done, the
    // host asks this app for nothing more, and starts another where it has to.
    await host.client.send(HostApi.uiKeep(page.toJson()));
    if (_mayLeave) {
      return true;
    }
    await host.client.send(HostApi.uiStay());
    return false;
  }

  void _warn(Object error) => commonPrint.log(
    'The app stays with its window hidden: ${compactError(error)}',
    logLevel: LogLevel.warning,
  );

  @override
  void dispose() {
    _timer?.cancel();
    widget.shown.removeListener(_turned);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
