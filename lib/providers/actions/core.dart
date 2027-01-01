part of '../action.dart';

@Riverpod(keepAlive: true)
class CoreAction extends _$CoreAction {
  @override
  void build() {}

  /// The host tells of a failure where it starts the Core itself.
  Future<void> restartCore() async {
    final setup = ref.read(setupActionProvider.notifier);
    if (ref.read(coreHostingProvider) is! ChildProcessHosting) {
      await globalState.safeRun(setup.restartCore);
      return;
    }
    try {
      await setup.restartCore();
    } catch (error) {
      commonPrint.log(
        'The Core was not restarted: ${compactError(error)}',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<void> crash() => ref.read(coreHandlerProvider).api.debugCrash();
}
