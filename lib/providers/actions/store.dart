part of '../action.dart';

@Riverpod(keepAlive: true)
class StoreAction extends _$StoreAction {
  @override
  void build() {}

  Future<void> shakingStore() => host.client.send(HostApi.stateSweep());

  Future<void> handleClear() async {
    final hosting = ref.read(coreHostingProvider);
    if (hosting case TunnelHosting(:final host)) {
      final stopped = await globalState.safeRun(() async {
        await host.stop();
        return true;
      });
      if (stopped != true) {
        return;
      }
    }
    final system = ref.read(systemActionProvider.notifier);
    try {
      await ref.read(usageActionProvider.notifier).close();
      // A Core still running would write its files back.
      if (hosting is AndroidServiceHosting) {
        final rev = await host.client.stopRun();
        final stopped = await decideByRun(ref, (run) {
          if (!run.ready) return true;
          return run.running && host.cache.rev >= rev ? false : null;
        });
        if (!stopped) {
          throw MessageException(currentAppLocalizations.vpnStopTimedOut);
        }
      }
      await clearAppData();
    } catch (error) {
      commonPrint.log(
        'clear failed: ${compactError(error)}',
        logLevel: LogLevel.error,
      );
      final detail = userFacingErrorMessage(error, currentAppLocalizations);
      await dialogs.showAlert(
        message: TextSpan(
          text: currentAppLocalizations.clearDataFailed(detail),
        ),
      );
      unawaited(system.handleExit());
      return;
    }
    unawaited(system.handleExit(false));
  }
}
