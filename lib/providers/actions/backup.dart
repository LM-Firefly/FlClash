part of '../action.dart';

typedef BackupDelivery = Future<bool> Function(String archivePath);

@Riverpod(keepAlive: true)
class BackupAction extends _$BackupAction {
  @override
  void build() {}

  Future<bool> backup(BackupDelivery deliver) async {
    await host.flushSettings();
    final archive = File(await host.client.packBackup());
    try {
      return await deliver(archive.path);
    } finally {
      await archive.safeDelete();
    }
  }

  Future<void> restore(RestoreOption option, {required String file}) async {
    await host.flushSettings();
    final restored = await host.client.restoreBackup(
      file: file,
      all: option == RestoreOption.all,
    );
    await _settle(restored);
  }

  Future<void> download(
    String name,
    RestoreOption option, {
    required bool Function() isCancelled,
  }) async {
    await host.flushSettings();
    if (isCancelled()) {
      throw const CoreMethodException(
        code: 'cancelled',
        message: 'cancelled before the download',
      );
    }
    final restored = await host.client.downloadBackup(
      name: name,
      all: option == RestoreOption.all,
    );
    await _settle(restored);
  }

  /// [WebDav] tells how it went, and this fails only where it cannot.
  Future<void> upload() async {
    await host.flushSettings();
    try {
      await host.client.uploadBackup();
    } on CoreMethodException catch (error) {
      if (error.isCoreUnavailable) {
        rethrow;
      }
      commonPrint.log(
        'The backup was not uploaded: ${compactError(error)}',
        logLevel: coreFailureLogLevel(error),
      );
    }
  }

  Future<void> list({bool quiet = false}) =>
      host.client.listBackups(quiet: quiet);

  Future<void> cancel() => host.client.cancelBackup();

  Future<BackupsDeleted> delete(Iterable<String> names) =>
      host.client.deleteBackups(names);

  /// Stores the [account] only once it was found to work.
  Future<void> signIn(DAVProps account) => host.client.signIn(account);

  /// The backup is restored by now, so what fails here is told on its own.
  Future<void> _settle(RestoredBackup restored) async {
    final appLocalizations = currentAppLocalizations;
    try {
      await host.flushSettings();
    } catch (error) {
      commonPrint.log(
        'The restored settings were not saved: ${compactError(error)}',
        logLevel: LogLevel.error,
      );
      dialogs.showSettingsNotSaved();
    }
    if (restored.portReset case final port?) {
      dialogs.showMixedPortReset(
        port,
        ref.read(patchClashConfigProvider).mixedPort,
      );
    }
    if (restored.recheckError case final error?) {
      dialogs.showFailures([
        UpdatingMessage(
          label: appLocalizations.mitmModules,
          message: userFacingErrorMessage(error, appLocalizations),
        ),
      ]);
    }
  }
}
