import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/host/web_dav.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'account_form.dart';
import 'backup_row.dart';
import 'restore_sheet.dart';
import 'status_header.dart';

export 'backup_row.dart' show lastBackupText, webDavHostOf;

class WebDavView extends ConsumerStatefulWidget {
  const WebDavView({super.key});

  @override
  ConsumerState<WebDavView> createState() => _WebDavViewState();
}

class _WebDavViewState extends ConsumerState<WebDavView> {
  late final ScrollController _controller;

  /// Null while backups are not being selected.
  Set<String>? _selected;
  var _isDeleting = false;

  @override
  void initState() {
    super.initState();
    // No design library is imported to load these.
    unawaited(initializeDateFormatting());
    _controller = sheetScrollController(context);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  BackupAction get _action => ref.read(backupActionProvider.notifier);

  Future<void> _refresh() => globalState.safeRun(_action.list);

  void _backUp() => unawaited(globalState.safeRun(_action.upload));

  void _cancel() => unawaited(globalState.safeRun(_action.cancel));

  void _showAccount() {
    unawaited(
      showFormSheet<void>(
        context: context,
        builder: (_) => WebDAVForm(dav: ref.read(davSettingProvider)),
      ),
    );
  }

  Future<void> _removeAccount() async {
    final appLocalizations = context.appLocalizations;
    final res = await dialogs.showMessage(
      title: appLocalizations.removeAccount,
      message: TextSpan(text: appLocalizations.removeAccountTip),
      destructive: true,
      confirmText: appLocalizations.remove,
    );
    if (res != true || !mounted) {
      return;
    }
    ref.read(davSettingProvider.notifier).update((_) => null);
  }

  Future<void> _open(BackupFile file) async {
    final isToDelete = await showFormSheet<bool>(
      context: context,
      builder: (_) => RestoreSheet(file: file),
    );
    if (isToDelete == true && mounted) {
      await _delete({file.name});
    }
  }

  Future<void> _delete(Set<String> names) async {
    final appLocalizations = context.appLocalizations;
    final res = await dialogs.showMessage(
      title: appLocalizations.deleteBackups(names.length),
      message: TextSpan(text: appLocalizations.deleteBackupsTip),
      destructive: true,
      confirmText: appLocalizations.delete,
    );
    if (res != true || !mounted) {
      return;
    }
    setState(() => _isDeleting = true);
    final deleted = await globalState.safeRun(() => _action.delete(names));
    if (deleted?.error case final error?) {
      dialogs.showBanner(
        appLocalizations.backupsLeft(
          deleted!.left,
          userFacingErrorMessage(error, appLocalizations),
        ),
        level: BannerLevel.error,
      );
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _isDeleting = false;
      if (deleted != null && deleted.left == 0) {
        _selected = null;
      }
    });
  }

  void _toggle(String name) {
    setState(() => _selected = {...?_selected}..addOrRemove(name));
  }

  void _selectAll(List<BackupFile> files) {
    final names = {for (final file in files) file.name};
    setState(() {
      _selected = _selected!.containsAll(names) ? {} : names;
    });
  }

  List<PopupMenuItem> _menuItems({
    required bool hasFiles,
    required bool isBusy,
  }) {
    final appLocalizations = context.appLocalizations;
    return [
      if (hasFiles)
        PopupMenuItem(
          glyph: AppGlyphs.checkCircle,
          label: appLocalizations.selectBackups,
          onPressed: () => setState(() => _selected = {}),
        ),
      PopupMenuItem(
        glyph: AppGlyphs.edit,
        label: appLocalizations.editAccount,
        onPressed: isBusy ? null : _showAccount,
      ),
      PopupMenuItem(
        danger: true,
        glyph: AppGlyphs.delete,
        label: appLocalizations.removeAccount,
        onPressed: isBusy ? null : _removeAccount,
      ),
    ];
  }

  NullStatus _buildNullStatus({
    required bool hasAccount,
    required bool isListing,
    required BackupFault? fault,
  }) {
    final appLocalizations = context.appLocalizations;
    Widget button(String label, VoidCallback? onPressed) => TonalButton(
      size: TonalButtonSize.bar,
      label: label,
      onPressed: onPressed,
    );
    if (!hasAccount) {
      return NullStatus(
        key: const ValueKey('account'),
        label: appLocalizations.noWebDavAccount,
        illustration: NullStatusIllustration.cloud,
        action: button(appLocalizations.addAccount, _showAccount),
      );
    }
    if (fault != null) {
      return NullStatus(
        key: ValueKey(fault.isUpload),
        label: fault.isUpload
            ? appLocalizations.backupFailed
            : appLocalizations.cannotConnect,
        description: userFacingErrorMessage(fault.error, appLocalizations),
        illustration: NullStatusIllustration.error,
        action: fault.isUpload
            ? button(appLocalizations.retry, _backUp)
            : Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  button(appLocalizations.editAccount, _showAccount),
                  button(appLocalizations.retry, isListing ? null : _refresh),
                ],
              ),
      );
    }
    return NullStatus(
      key: const ValueKey('backups'),
      label: appLocalizations.noBackups,
      description: appLocalizations.noBackupsDesc,
      illustration: NullStatusIllustration.cloud,
      action: button(appLocalizations.backUpNow, _backUp),
    );
  }

  List<Widget> _buildMonths(List<BackupFile> files, Set<String>? selected) {
    final months = <(String, List<BackupFile>)>[];
    for (final file in files) {
      final month = backupMonthOf(context, file.time);
      if (months.lastOrNull?.$1 != month) {
        months.add((month, []));
      }
      months.last.$2.add(file);
    }
    return [
      for (final (month, files) in months)
        generateSliverSection(
          title: month,
          items: files,
          itemBuilder: (file) => BackupRow(
            key: ValueKey(file.name),
            file: file,
            isSelected: selected?.contains(file.name),
            onPressed: _isDeleting
                ? null
                : selected == null
                ? () => _open(file)
                : () => _toggle(file.name),
          ),
        ),
    ];
  }

  Widget _buildList(
    List<BackupFile> files,
    Set<String>? selected,
    Future<void> Function()? onRefresh,
  ) {
    final appLocalizations = context.appLocalizations;
    return TickBuilder(
      duration: const Duration(minutes: 1),
      builder: (context, _) => RefreshScrollView(
        controller: _controller,
        bounces: true,
        label: appLocalizations.refreshBackups,
        refreshingLabel: appLocalizations.refreshingBackups,
        onArmed: HapticFeedback.selectionClick,
        onRefresh: onRefresh,
        padding: context.listInsets.page(
          top: context.contentTopPadding,
          bottom: 16 + context.bottomInset,
        ),
        semanticChildCount: files.length,
        sliver: SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: WebDavStatusHeader(
                last: files.firstOrNull,
                onBackUp: selected == null && !_isDeleting ? _backUp : null,
                onRefresh: _refresh,
                onCancel: _cancel,
              ),
            ),
            ..._buildMonths(files, selected),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final account = ref.watch(
      davSettingProvider.select(
        (dav) => dav == null ? null : (dav.uri, dav.user),
      ),
    );
    final hasAccount = account != null;
    final listed = ref.watch(webDavFilesProvider);
    final (isBusy, isUploading, isListing, fault) = ref.watch(
      webDavProvider.select(
        (status) => (
          status.isBusy,
          status.upload != null,
          status.isListing,
          status.fault,
        ),
      ),
    );
    final files = hasAccount
        ? listed ?? const <BackupFile>[]
        : const <BackupFile>[];
    final hasFiles = files.isNotEmpty;
    final names = {for (final file in files) file.name};
    final selected = hasFiles ? _selected?.intersection(names) : null;
    final isSelecting = selected != null;
    final isMobile = ViewScope.isMobileOf(context);
    final isFree = !isBusy && !isListing && !_isDeleting;
    return PopGuard(
      onPop: isSelecting
          ? (_) {
              setState(() => _selected = null);
              return false;
            }
          : null,
      child: Scaffold(
        title: isSelecting
            ? appLocalizations.selectedBackups(selected.length)
            : 'WebDAV',
        isLoading: _isDeleting,
        iconActions: [
          if (hasFiles && !isMobile && !isSelecting)
            IconButtonData(
              glyph: AppGlyphs.refresh,
              tooltip: appLocalizations.refreshBackups,
              isLoading: isListing,
              onPressed: isFree ? _refresh : null,
            ),
        ],
        menuItems: hasAccount && !isSelecting
            ? _menuItems(hasFiles: hasFiles, isBusy: isBusy)
            : const [],
        selectionActions: [
          if (isSelecting) ...[
            IconButtonData(
              glyph: AppGlyphs.selectAll,
              tooltip: appLocalizations.selectAll,
              onPressed: _isDeleting ? null : () => _selectAll(files),
            ),
            IconButtonData(
              glyph: AppGlyphs.delete,
              tooltip: appLocalizations.delete,
              onPressed: selected.isEmpty || isBusy || _isDeleting
                  ? null
                  : () => _delete(selected),
            ),
          ],
        ],
        body: NullStatusSwitcher(
          key: ValueKey(account),
          isLoading:
              hasAccount && listed == null && fault == null && !isUploading,
          isEmpty: !hasFiles && !(hasAccount && isUploading),
          nullStatus: _buildNullStatus(
            hasAccount: hasAccount,
            isListing: isListing,
            fault: fault,
          ),
          child: _buildList(
            files,
            selected,
            isMobile && !isSelecting && !isBusy && !_isDeleting
                ? _refresh
                : null,
          ),
        ),
      ),
    );
  }
}
