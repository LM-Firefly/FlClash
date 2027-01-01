import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'mitm_module_actions.dart';
import 'mitm_modules.dart';

/// Installs the modules opened links name. A web page can open any number of
/// links, so those that come while one is being asked about are dropped.
class MitmModuleLinks {
  MitmModuleLinks(this._ref);

  final WidgetRef _ref;
  final _adding = <String>{};
  bool _asking = false;

  Future<void> install(String url) async {
    if (_asking || _adding.contains(url)) return;
    _asking = true;
    final agreed = await globalState.safeRun(
      () => _agrees(url),
      onEnd: () => _asking = false,
    );
    if (agreed != true || !_ref.context.mounted) return;
    _adding.add(url);
    try {
      await _add(url);
    } finally {
      _adding.remove(url);
    }
  }

  Future<bool> _agrees(String url) async {
    final appLocalizations = currentAppLocalizations;
    final modules = await host.client.mitmModules();
    if (modules.any((module) => module.url == url)) {
      dialogs.showBanner(
        appLocalizations.existsTip(appLocalizations.mitmModule),
      );
      return false;
    }
    return dialogs.confirmLink(
      title: appLocalizations.importFromLink,
      url: url,
      message: appLocalizations.addModuleFromUrlTip,
    );
  }

  Future<void> _add(String url) async {
    // Over whatever is open, which may hold unsaved edits.
    unawaited(
      BaseNavigator.push<void>(
        globalState.navigatorKey.currentContext!,
        const MitmModulesView(),
      ),
    );
    final added = <MitmModule>[];
    await globalState.loadingRun(
      () => addMitmModules(_ref, [url], added: added),
      title: currentAppLocalizations.importFromLink,
      tag: LoadingTag.mitm,
    );
    for (final module in added) {
      if (_ref.context.mounted) {
        await offerMitmModule(_ref, module);
      }
    }
  }
}
