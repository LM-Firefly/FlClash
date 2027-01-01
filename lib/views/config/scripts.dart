import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'resource_list.dart';

class ScriptsView extends ConsumerStatefulWidget {
  const ScriptsView({super.key});

  @override
  ConsumerState<ScriptsView> createState() => _ScriptsViewState();
}

class _ScriptsViewState extends ConsumerState<ScriptsView> {
  late final _scriptsAction = ref.read(scriptsActionProvider.notifier);

  Future<void> _handleDelete(Script script) async {
    final appLocalizations = context.appLocalizations;
    final confirmed = await dialogs.confirmDelete(
      appLocalizations.deleteTip(appLocalizations.script),
    );
    if (!confirmed || !mounted) {
      return;
    }
    await globalState.safeRun(() => _scriptsAction.deleteScript(script.id));
  }

  List<PopupMenuItem> _buildMenuItems(Script script) {
    final appLocalizations = context.appLocalizations;
    return [
      PopupMenuItem(
        glyph: AppGlyphs.edit,
        label: appLocalizations.edit,
        onPressed: () => _handleToEditor(script),
      ),
      if (script.url != null) ...[
        PopupMenuItem(
          glyph: AppGlyphs.link,
          label: appLocalizations.url,
          onPressed: () => _handleEditUrl(script),
        ),
        PopupMenuItem(
          glyph: AppGlyphs.sync,
          label: appLocalizations.sync,
          onPressed: () => _handleUpdate(script),
        ),
      ],
      PopupMenuItem(
        danger: true,
        glyph: AppGlyphs.delete,
        label: appLocalizations.delete,
        onPressed: () => _handleDelete(script),
      ),
    ];
  }

  Widget _buildItem(List<Script> scripts, int index) {
    final script = scripts[index];
    return SortableItem(
      key: ValueKey(script.id),
      index: index,
      child: Consumer(
        builder: (_, ref, child) => ContextMenuRegion(
          menuItems: ref.watch(isUpdatingProvider(script.updatingKey))
              ? null
              : _buildMenuItems(script),
          child: child!,
        ),
        child: ItemPositionProvider(
          position: ItemPosition.get(index, scripts.length),
          child: DecorationListItem(
            contentPadding: EdgeInsetsDirectional.only(
              start: context.listInsets.leading,
            ),
            title: Text(
              script.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              script.url != null
                  ? context.appLocalizations.remote
                  : context.appLocalizations.local,
              style: context.listCaptionStyle,
            ),
            trailing: _ScriptTrailing(script: script),
            onPressed: () {
              _handleToEditor(script);
            },
          ),
        ),
      ),
    );
  }

  Future<void> _handleEditUrl(Script script) async {
    final url = await dialogs.showUrlInput(
      title: context.appLocalizations.url,
      value: script.url ?? '',
    );
    if (url == null || url == script.url || !mounted) return;
    final systemAction = ref.read(systemActionProvider.notifier);
    if (!await systemAction.allowsLocalNetwork([url]) || !mounted) return;
    final saved = await globalState.safeRun(
      () => _scriptsAction.changeUrl(script, url),
      title: script.label,
    );
    if (saved == false && mounted) {
      dialogs.showBanner(context.appLocalizations.updateFailed);
    }
  }

  Future<void> _handleUpdate(Script script) async {
    await globalState.safeRun(
      () => _scriptsAction.updateScript(script),
      title: script.label,
    );
  }

  List<Script> get _scripts => ref.read(scriptsProvider).value ?? [];

  String? _validateName(String? value, {Script? script}) {
    final appLocalizations = context.appLocalizations;
    final label = value?.trim() ?? '';
    if (label.isEmpty) {
      return appLocalizations.emptyTip(appLocalizations.name);
    }
    if (_scripts.hasLabel(label, except: script)) {
      return appLocalizations.existsTip(appLocalizations.name);
    }
    return null;
  }

  Future<String?> _showNameDialog({Script? script}) async {
    final appLocalizations = context.appLocalizations;
    final res = await dialogs.showCommonDialog<String>(
      child: InputDialog(
        title: appLocalizations.save,
        value: '',
        hintText: appLocalizations.pleaseEnterScriptName,
        inputFormatters: TextInputLimits.limit(TextInputLimits.name),
        validator: (value) => _validateName(value, script: script),
      ),
    );
    return res?.trim().value;
  }

  Future<EditorSaved?> _handleEditorSave(
    String title,
    EditorContent content, {
    Script? script,
  }) async {
    var label = title.trim();
    if (label.isEmpty) {
      final res = await _showNameDialog(script: script);
      if (res == null) {
        return null;
      }
      label = res;
    }
    if (!mounted) return null;
    if (_validateName(label, script: script) case final error?) {
      unawaited(dialogs.showAlert(message: TextSpan(text: error)));
      return null;
    }
    final saved = await globalState.safeRun(
      () async =>
          _scriptsAction.save(label, await content.readText(), id: script?.id),
    );
    return saved == true ? const EditorSaved() : null;
  }

  void _handleToEditor([Script? script]) {
    unawaited(
      BaseNavigator.push(
        context,
        EditorPage(
          titleEditable: true,
          title: script?.label ?? '',
          onSave: (title, content) =>
              _handleEditorSave(title, content, script: script),
          language: Language.javaScript,
          load: () async => script == null
              ? CodeForgeDocument.fromText(scriptTemplate)
              : openEditorFile(await script.path, ifMissing: scriptTemplate),
        ),
      ),
    );
  }

  Future<void> _handleImport(
    String content, {
    String? url,
    required String fileName,
  }) async {
    final label = _scripts.uniqueLabel(
      fileName.fileStem,
      fallback: context.appLocalizations.script,
    );
    await globalState.safeRun(
      () => _scriptsAction.save(label, content, url: url),
    );
  }

  Future<void> _handleImportFromUrl() async {
    final appLocalizations = context.appLocalizations;
    final url = await dialogs.showUrlInput(title: appLocalizations.importUrl);
    if (url == null || !mounted) {
      return;
    }
    final systemAction = ref.read(systemActionProvider.notifier);
    if (!await systemAction.allowsLocalNetwork([url]) || !mounted) {
      return;
    }
    final res = await globalState.loadingRun(
      () => host.client.readTextUrl(url),
      title: appLocalizations.importUrl,
      tag: LoadingTag.scripts,
    );
    if (res == null || !mounted) {
      return;
    }
    await _handleImport(res, url: url, fileName: url.urlFileName);
  }

  Future<void> _handleImportFromFile() async {
    final file = await globalState.safeRun(picker.pickerFile);
    if (file == null) {
      return;
    }
    final content = await globalState.safeRun(
      () async => utf8.decode(await file.readAsBytes()),
    );
    if (content != null && mounted) {
      await _handleImport(content, fileName: file.name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return ResourceListPage(
      title: appLocalizations.script,
      loadingTag: LoadingTag.scripts,
      state: ref.watch(scriptsProvider),
      nullStatus: NullStatus(
        illustration: NullStatusIllustration.scripts,
        label: appLocalizations.nullTip(appLocalizations.script),
      ),
      onCreate: _handleToEditor,
      onImportUrl: _handleImportFromUrl,
      onImportFile: _handleImportFromFile,
      itemBuilder: _buildItem,
      onReorder: ref.read(scriptsProvider.notifier).order,
    );
  }
}

class _ScriptTrailing extends ConsumerWidget {
  const _ScriptTrailing({required this.script});

  final Script script;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isUpdating = ref.watch(isUpdatingProvider(script.updatingKey));
    // Inset here, not in the row, so the sort handle that replaces it sits flush.
    return Padding(
      padding: EdgeInsetsDirectional.only(end: context.listInsets.trailing),
      child: AnimatedSwitcher(
        duration: context.motionDuration(commonDuration),
        layoutBuilder: (current, previous) => Stack(
          alignment: AlignmentDirectional.centerEnd,
          children: [...previous, ?current],
        ),
        child: isUpdating
            ? const ActivityIndicator(key: ValueKey('loading'), size: 24)
            : LastUpdateTimeText(
                key: const ValueKey('time'),
                lastUpdateDate: script.lastUpdateTime,
                compact: true,
                style: context.listCaptionStyle,
              ),
      ),
    );
  }
}
