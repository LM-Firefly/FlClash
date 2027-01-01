import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/host_channel.dart';
import 'package:fl_clash/host/window_requests.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Does what the host's tray and hotkeys leave to the app.
class DesktopManager extends ConsumerStatefulWidget {
  final Widget child;

  const DesktopManager({super.key, required this.child});

  @override
  ConsumerState<DesktopManager> createState() => _DesktopManagerState();
}

class _DesktopManagerState extends ConsumerState<DesktopManager> {
  StreamSubscription<WindowRequest>? _requests;

  @override
  void initState() {
    super.initState();
    _requests = host.client.windowRequests().listen(_do, onError: _warn);
    unawaited(hostLost.then((_) => _offerRestart()));
    ref.listenManual(loadedLocaleProvider, (_, locale) {
      if (locale != null) {
        host.client.showLanguage(locale).onError<Object>((error, _) {
          _warn(error);
        });
      }
    }, fireImmediately: true);
  }

  void _do(WindowRequest request) {
    final systemAction = ref.read(systemActionProvider.notifier);
    switch (request) {
      case WindowRequestShowWindow():
        unawaited(windowPort?.show());
      case WindowRequestToggleWindow():
        unawaited(systemAction.updateVisible());
      case WindowRequestShowProxies():
        unawaited(windowPort?.show());
        ref.read(currentPageLabelProvider.notifier).toPage(PageLabel.proxies);
      case WindowRequestPicked():
        ref.read(proxiesActionProvider.notifier).updateGroupsDebounce();
      case WindowRequestExit():
        unawaited(systemAction.handleExit());
    }
  }

  Future<void> _offerRestart() async {
    await windowPort?.show();
    await clearProxyOfLostHost();
    while (mounted) {
      final restarts = await dialogs.showMessage(
        message: TextSpan(text: currentAppLocalizations.hostStopped),
        confirmText: currentAppLocalizations.restart,
        cancelText: currentAppLocalizations.exit,
        dismissible: false,
      );
      switch (restarts) {
        case true:
          await globalState.safeRun(restartWithHost);
        case false:
          return ref.read(systemActionProvider.notifier).handleExit(false);
        case null:
      }
    }
  }

  void _warn(Object error) => commonPrint.log(
    'The tray and hotkeys are not followed: ${compactError(error)}',
    logLevel: LogLevel.warning,
  );

  @override
  void dispose() {
    _requests?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
