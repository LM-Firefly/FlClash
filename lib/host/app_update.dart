import 'generated/host_api.dart';
import 'host_client.dart';

export 'generated/host_api.dart'
    show
        AppUpdate,
        AppUpdateFailure,
        AppUpdateState,
        AppUpdateStateChecking,
        AppUpdateStateDownloading,
        AppUpdateStateIdle,
        AppUpdateStateReady,
        UpdateFound,
        UpdateFoundDownloaded,
        UpdateFoundNothing,
        UpdateFoundRelease,
        UpdateInstall,
        appUpdateTopic;

const _untilHostGivesUp = Duration(days: 1);

extension UpdateCommands on HostClient {
  /// The newest release where it is newer than [installed], or whatever it is.
  Future<UpdateFound> checkUpdate({String? installed}) => send(
    HostApi.appUpdateCheck(installed: installed),
    timeout: _untilHostGivesUp,
  );

  Future<void> downloadUpdate(String tag) =>
      send(HostApi.appUpdateDownload(tag: tag));

  Future<void> cancelUpdate() => send(HostApi.appUpdateCancel());

  Future<void> dismissUpdate() => send(HostApi.appUpdateDismiss());

  /// [pid] is the app, which the installer of a desktop waits for.
  Future<UpdateInstall> installUpdate({int? pid}) =>
      send(HostApi.appUpdateInstall(pid: pid), timeout: _untilHostGivesUp);
}
