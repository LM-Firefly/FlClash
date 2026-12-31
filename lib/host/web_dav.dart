import 'package:fl_clash/models/models.dart';

import 'generated/host_api.dart';
import 'host_client.dart';

export 'generated/host_api.dart'
    show
        BackupFault,
        BackupFile,
        BackupsDeleted,
        RestoredBackup,
        TransferProgress,
        WebDavStatus,
        webDavTopic;

extension WebDavWork on WebDavStatus {
  bool get isBusy => upload != null || restore != null;
}

const _untilHostGivesUp = Duration(days: 1);

extension BackupCommands on HostClient {
  Future<T> _wait<T>(HostCall<T> call) =>
      send(call, timeout: _untilHostGivesUp);

  Future<String> packBackup() => _wait(HostApi.backupPack());

  Future<void> uploadBackup() => _wait(HostApi.backupUpload());

  /// Keeps what became of the last upload where [quiet].
  Future<void> listBackups({bool quiet = false}) =>
      _wait(HostApi.backupList(quiet: quiet));

  /// Breaks off an upload or a download, but no restore that is writing.
  Future<void> cancelBackup() => send(HostApi.backupCancel());

  Future<BackupsDeleted> deleteBackups(Iterable<String> names) =>
      _wait(HostApi.backupDelete(names: names.toList()));

  /// Stores the [account] only if its backups could be listed.
  Future<void> signIn(DAVProps account) => _wait(
    HostApi.backupSignIn(
      account: DavAccount(
        uri: account.uri,
        user: account.user,
        password: account.password,
        fileName: account.fileName,
      ),
    ),
  );

  Future<RestoredBackup> restoreBackup({
    required String file,
    required bool all,
  }) => _wait(HostApi.backupUnpack(file: file, all: all));

  Future<RestoredBackup> downloadBackup({
    required String name,
    required bool all,
  }) => _wait(HostApi.backupDownload(name: name, all: all));
}
