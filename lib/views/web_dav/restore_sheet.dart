import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/host/web_dav.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'backup_row.dart';

/// Answers true where the backup is to be deleted instead.
class RestoreSheet extends ConsumerStatefulWidget {
  const RestoreSheet({super.key, required this.file, this.path});

  final BackupFile file;

  /// Where [file] is on this device; null for one on the server.
  final String? path;

  @override
  ConsumerState<RestoreSheet> createState() => _RestoreSheetState();
}

class _RestoreSheetState extends ConsumerState<RestoreSheet> {
  late final BackupAction _action;
  var _option = RestoreOption.all;
  var _isRestoring = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _action = ref.read(backupActionProvider.notifier);
  }

  @override
  void dispose() {
    if (_isRestoring && widget.path == null) {
      unawaited(_action.cancel().catchError((_) {}));
    }
    super.dispose();
  }

  Future<bool> _confirm() async {
    final appLocalizations = context.appLocalizations;
    final res = await dialogs.showMessage(
      title: appLocalizations.restoreBackup,
      message: TextSpan(text: appLocalizations.restoreReplacesDesc),
      destructive: true,
      confirmText: appLocalizations.restore,
    );
    return res == true && mounted;
  }

  Future<void> _restore() async {
    if (!await _confirm()) {
      return;
    }
    setState(() {
      _isRestoring = true;
      _error = null;
    });
    try {
      await switch (widget.path) {
        final path? => _action.restore(_option, file: path),
        null => _action.download(
          widget.file.name,
          _option,
          isCancelled: () => !mounted,
        ),
      };
    } catch (error, stack) {
      commonPrint.log(
        'The backup was not restored: ${compactError(error)}, $stack',
        logLevel: coreFailureLogLevel(error),
      );
      if (mounted) {
        setState(() {
          _isRestoring = false;
          _error = _messageOf(error);
        });
      }
      return;
    }
    if (mounted) {
      _isRestoring = false;
      Navigator.of(context).pop();
    }
    dialogs.showBanner(
      currentAppLocalizations.restoreSuccess,
      level: BannerLevel.success,
    );
  }

  String _messageOf(Object error) {
    final appLocalizations = context.appLocalizations;
    final reason = userFacingErrorMessage(error, appLocalizations);
    // Without an answer the host may have restored it all the same.
    final isUnanswered =
        error is TimeoutException ||
        error is CoreMethodException && error.isCoreUnavailable;
    return isUnanswered
        ? reason
        : '$reason\n${appLocalizations.restoreChangedNothing}';
  }

  Widget _buildOption(RestoreOption option) {
    final isSelected = option == _option;
    return DecorationListItem(
      isSelected: isSelected,
      title: Text(option.label),
      subtitle: Text(option.desc),
      trailing: SelectionCheck(visible: isSelected),
      onPressed: _isRestoring ? null : () => setState(() => _option = option),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final (isUploading, isWriting) = ref.watch(
      webDavProvider.select(
        (status) => (
          status.upload != null,
          _isRestoring &&
              (widget.path != null || (status.restore?.isWriting ?? false)),
        ),
      ),
    );
    final label = _error == null
        ? appLocalizations.restore
        : appLocalizations.retry;
    final isBusy = _isRestoring || isUploading;
    return PopGuard(
      onPop: isWriting ? (_) => false : null,
      child: Scaffold(
        title: appLocalizations.restoreBackup,
        canClose: !isWriting,
        confirmationAction: IconButtonData(
          glyph: AppGlyphs.check,
          tooltip: label,
          isLoading: _isRestoring,
          onPressed: isBusy ? null : _restore,
        ),
        body: SectionsView(
          shrinkWrap: true,
          bottom: 20,
          banner: ErrorBanner(message: _error),
          children: [
            generateSection(items: [BackupRow(file: widget.file)]),
            generateSection(
              title: appLocalizations.restoreContent,
              items: [for (final it in RestoreOption.values) _buildOption(it)],
            ),
            if (widget.path == null)
              generateSection(
                items: [
                  ListItem(
                    title: Text(
                      appLocalizations.delete,
                      style: TextStyle(color: context.colorScheme.error),
                    ),
                    onTap: isBusy
                        ? null
                        : () => Navigator.of(context).pop(true),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
