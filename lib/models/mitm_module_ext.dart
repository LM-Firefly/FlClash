import 'package:fl_clash/common/common.dart';
import 'package:path/path.dart' show join;

import 'common.dart';

extension MitmModuleExt on MitmModule {
  bool get isRemote => url != null;

  static String fileNameOf(int id) => '$id.txt';

  String get fileName => fileNameOf(id);

  Future<String> get path async =>
      join(await appPath.mitmModulesDirPath, fileName);

  String get updatingKey => 'mitm_module_$id';

  bool get _needsConsent => scripts > 0 || asksConsent;

  bool get awaitsConsent => !enabled && accepted == null && _needsConsent;

  /// Nothing is fetched for a module that needs a consent it was not given.
  String get shownIcon {
    final src = icon ?? '';
    final isAgreed = accepted == true || !_needsConsent;
    return isAgreed || src.startsWith('data:') ? src : '';
  }
}
