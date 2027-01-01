import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart' show AsyncCallback;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'mitm_module_url_form.dart';

Future<void> setMitmModuleEnabled(
  WidgetRef ref,
  MitmModule module,
  bool enabled,
) async {
  if (enabled) {
    await answerMitmModule(ref, module);
  } else {
    await ref.read(mitmModulesActionProvider.notifier).turnOff(module);
  }
}

/// Puts each module it stores in [added], also when another one fails.
Future<void> addMitmModules(
  WidgetRef ref,
  Iterable<String> urls, {
  String userAgent = '',
  required List<MitmModule> added,
}) async {
  final appLocalizations = currentAppLocalizations;
  final action = ref.read(mitmModulesActionProvider.notifier);
  final systemAction = ref.read(systemActionProvider.notifier);
  final known = {
    for (final module in [...await host.client.mitmModules(), ...added])
      module.url,
  };
  final missing = urls.toSet().difference(known);
  if (missing.isEmpty && added.isEmpty) {
    throw MessageException(
      appLocalizations.existsTip(appLocalizations.mitmModule),
    );
  }
  final localAllowed = await systemAction.allowsLocalNetwork(missing);
  (Object, StackTrace)? failure;
  for (final url in missing) {
    if (!localAllowed && url.isLocalNetworkUrl) continue;
    try {
      added.add(await action.addFromUrl(url, userAgent));
    } catch (error, stack) {
      failure ??= (error, stack);
    }
  }
  if (failure != null) {
    Error.throwWithStackTrace(failure.$1, failure.$2);
  }
}

/// The name the Core runs a cron, event or generic script line by; null for
/// any other line.
String? _taskName(MitmLineView? view) => switch (view) {
  MitmScriptView(:final name, kind: 'cron' || 'event' || 'generic') => name,
  _ => null,
};

/// Runs a cron, event or generic script line now; any other line, any while
/// decryption is off, and a task still running have none.
PopupMenuItem? mitmRunScriptItem(WidgetRef ref, MitmLineView? view) {
  final name = _taskName(view);
  if (name == null ||
      !ref.read(patchClashConfigProvider).mitm.enable ||
      ref.read(updatingKeysProvider).contains(_runKey(name))) {
    return null;
  }
  return PopupMenuItem(
    glyph: AppGlyphs.playPause(0),
    label: currentAppLocalizations.mitmRunScript,
    onPressed: () => _runScript(ref, name),
  );
}

String _runKey(String name) => 'mitm_script_$name';

class MitmTaskRunning extends ConsumerWidget {
  const MitmTaskRunning({super.key, required this.view, required this.builder});

  final MitmLineView? view;
  final Widget Function(bool running) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = _taskName(view);
    return builder(
      name != null && ref.watch(isUpdatingProvider(_runKey(name))),
    );
  }
}

Future<void> _runScript(WidgetRef ref, String name) async {
  final updatingKeys = ref.read(updatingKeysProvider.notifier);
  final core = ref.read(coreHandlerProvider);
  final key = _runKey(name);
  final operation = updatingKeys.start(key);
  final MitmScriptOutput? output;
  try {
    output = await globalState.safeRun(
      () => core.api.runMitmModule(name),
      title: name,
      silence: false,
    );
  } finally {
    updatingKeys.stop(key, operation);
  }
  if (output == null) {
    return;
  }
  await dialogs.showAlert(
    title: name,
    message: TextSpan(text: _runOutput(output)),
  );
}

String _runOutput(MitmScriptOutput output) {
  final parts = [
    if (output.error.isNotEmpty) output.error,
    ?_resultText(output.result),
    ...output.logs,
  ];
  return parts.isEmpty
      ? currentAppLocalizations.mitmScriptNoOutput
      : parts.join('\n');
}

/// A panel script's title and content, or the value as the script gave it.
String? _resultText(String result) {
  if (result.isEmpty) {
    return null;
  }
  final Object? value;
  try {
    value = jsonDecode(result);
  } on FormatException {
    return result;
  }
  return switch (value) {
    null || '' => null,
    final String text => text,
    {'title': final Object title} => [
      title,
      if ((value as Map)['content'] case final Object content) content,
    ].join('\n'),
    final Map map when map.isEmpty => null,
    _ => result,
  };
}

Future<void> updateMitmModule(WidgetRef ref, MitmModule module) async {
  final action = ref.read(mitmModulesActionProvider.notifier);
  final updated = await globalState.safeRun(
    () => action.updateModule(module),
    title: module.name,
    silence: false,
  );
  if (ref.context.mounted) {
    await offerMitmModule(ref, updated);
  }
}

Future<void> editMitmModuleUrl(WidgetRef ref, MitmModule module) async {
  final appLocalizations = currentAppLocalizations;
  final action = ref.read(mitmModulesActionProvider.notifier);
  final systemAction = ref.read(systemActionProvider.notifier);
  MitmModule? updated;
  await showMitmModuleUrlForm(
    ref.context,
    title: appLocalizations.url,
    url: module.url ?? '',
    userAgent: module.userAgent,
    accepts: (url) => url.isUrl,
    save: (url, userAgent) async {
      if (url == module.url && userAgent == (module.userAgent ?? '')) {
        return;
      }
      final modules = ref.read(mitmModulesProvider).value ?? const [];
      if (modules.any((other) => other.id != module.id && other.url == url)) {
        throw MessageException(
          appLocalizations.existsTip(appLocalizations.mitmModule),
        );
      }
      if (!await systemAction.allowsLocalNetwork([url])) return;
      updated = await action.changeUrl(module, url, userAgent);
    },
  );
  if (ref.context.mounted) {
    await offerMitmModule(ref, updated);
  }
}

String? mitmUnreadReason(WidgetRef ref, MitmModule module) {
  final appLocalizations = currentAppLocalizations;
  return switch (ref.watch(mitmModuleContentProvider(module.id))) {
    AsyncValue(:final error?) => appLocalizations.mitmModuleReadFailed(
      userFacingErrorMessage(error, appLocalizations),
    ),
    AsyncData(value: null) => appLocalizations.mitmModuleFileMissing,
    _ => null,
  };
}

List<PopupMenuItem> mitmModuleMenuItems(
  BuildContext context,
  WidgetRef ref,
  MitmModule module, {
  bool isUpdating = false,
  AsyncCallback? leave,
}) {
  final appLocalizations = context.appLocalizations;
  bool updates() => ref.read(updatingKeysProvider).contains(module.updatingKey);
  // An open menu keeps the items it opened with, also once an update starts.
  VoidCallback? idle(VoidCallback action) =>
      isUpdating ? null : () => updates() ? null : action();
  return [
    if (module.isRemote) ...[
      PopupMenuItem(
        glyph: AppGlyphs.eye,
        label: appLocalizations.preview,
        onPressed: () => openMitmModulePreview(context, module),
      ),
      PopupMenuItem(
        glyph: AppGlyphs.sync,
        label: appLocalizations.update,
        onPressed: idle(() => updateMitmModule(ref, module)),
      ),
      PopupMenuItem(
        glyph: AppGlyphs.edit,
        label: appLocalizations.mitmEditModuleUrl,
        onPressed: idle(() => editMitmModuleUrl(ref, module)),
      ),
    ] else
      PopupMenuItem(
        glyph: AppGlyphs.edit,
        label: appLocalizations.edit,
        onPressed: () => openMitmModuleEditor(context, ref, module: module),
      ),
    PopupMenuItem(
      danger: true,
      glyph: AppGlyphs.delete,
      label: appLocalizations.delete,
      section: const PopupMenuSection(),
      onPressed: idle(() => _deleteMitmModule(ref, module, leave)),
    ),
  ];
}

Future<void> _deleteMitmModule(
  WidgetRef ref,
  MitmModule module,
  AsyncCallback? leave,
) async {
  final appLocalizations = currentAppLocalizations;
  final action = ref.read(mitmModulesActionProvider.notifier);
  final confirmed = await dialogs.confirmDelete(
    appLocalizations.deleteTip(appLocalizations.mitmModule),
  );
  if (!confirmed) {
    return;
  }
  await leave?.call();
  await globalState.safeRun(() => action.deleteModule(module));
}
