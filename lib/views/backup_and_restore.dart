import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/web_dav.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'web_dav/restore_sheet.dart';
import 'web_dav/web_dav.dart';

const _zipMark = [0x50, 0x4b, 0x03, 0x04];

class BackupAndRestore extends ConsumerStatefulWidget {
  const BackupAndRestore({super.key});

  @override
  ConsumerState<BackupAndRestore> createState() => _BackupAndRestoreState();
}

class _BackupAndRestoreState extends ConsumerState<BackupAndRestore>
    with UniqueKeyStateMixin {
  @override
  void initState() {
    super.initState();
    if (ref.read(davSettingProvider) != null) {
      unawaited(globalState.safeRun(() => _action.list(quiet: true)));
    }
  }

  BackupAction get _action => ref.read(backupActionProvider.notifier);

  Future<void> _backupToFile() async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.loadingRun<bool>(
      () => _action.backup((archivePath) async {
        final savedPath = await picker.saveFileWithPath(
          getBackupFileName(),
          archivePath,
        );
        return savedPath != null;
      }),
      tag: LoadingTag.backup_restore,
      title: appLocalizations.backup,
    );
    if (res != true) return;
    unawaited(
      dialogs.showAlert(
        title: appLocalizations.backup,
        message: TextSpan(text: appLocalizations.backupSuccess),
      ),
    );
  }

  /// Answers early for a file that is no backup at all; the host still judges
  /// the one it restores.
  Future<(BackupFile, String)?> _pickBackup() async {
    final picked = await picker.pickerFile();
    if (picked == null) {
      return null;
    }
    final path = picked.path ?? '';
    try {
      final file = await File(path).open();
      try {
        if (!listEquals(await file.read(_zipMark.length), _zipMark)) {
          throw MessageException(currentAppLocalizations.invalidBackupFile);
        }
        return (BackupFile(name: picked.name, size: await file.length()), path);
      } finally {
        await file.close();
      }
    } on FileSystemException catch (error) {
      commonPrint.log('The picked backup was not read: ${compactError(error)}');
      throw MessageException(currentAppLocalizations.backupFileUnreadable);
    }
  }

  Future<void> _restoreFromFile() async {
    final picked = await globalState.safeRun(_pickBackup);
    if (picked == null || !mounted) {
      return;
    }
    final (file, path) = picked;
    await showFormSheet<void>(
      context: context,
      builder: (_) => RestoreSheet(file: file, path: path),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final isLoading = ref.watch(loadingProvider(LoadingTag.backup_restore));
    return Scaffold(
      isLoading: isLoading,
      title: appLocalizations.backupAndRestore,
      body: SectionsView(
        children: [
          generateSection(
            title: appLocalizations.remote,
            items: [
              ListItem.open(
                leading: const GlyphIcon(AppGlyphs.cloudUpload),
                title: const Text('WebDAV'),
                subtitle: const _WebDavSummary(),
                widget: const WebDavView(),
              ),
            ],
          ),
          generateSection(
            title: appLocalizations.local,
            items: [
              ListItem(
                onTap: () {
                  _backupToFile();
                },
                leading: const GlyphIcon(AppGlyphs.export),
                title: Text(appLocalizations.backupToFile),
              ),
              ListItem(
                onTap: () {
                  _restoreFromFile();
                },
                leading: const GlyphIcon(AppGlyphs.importFile),
                title: Text(appLocalizations.restoreFromFile),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WebDavSummary extends ConsumerWidget {
  const _WebDavSummary();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final uri = ref.watch(davSettingProvider.select((dav) => dav?.uri));
    final files = ref.watch(webDavFilesProvider);
    final isUnreachable = ref.watch(
      webDavProvider.select((status) => status.fault?.isUpload == false),
    );
    if (uri == null) {
      return Text(appLocalizations.noAccount);
    }
    if (isUnreachable) {
      return Text(appLocalizations.cannotConnect);
    }
    return switch (files) {
      null => Text(webDavHostOf(uri)),
      [] => Text(appLocalizations.noBackups),
      [final last, ...] => TickBuilder(
        duration: const Duration(minutes: 1),
        builder: (context, _) => Text(lastBackupText(context, last)),
      ),
    };
  }
}
