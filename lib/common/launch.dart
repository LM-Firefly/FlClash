import 'package:system/system.dart';

import 'app_localizations.dart';

/// The launcher's shortcuts, in the language the app shows.
Future<void> setShortcuts() async => device?.setShortcuts(
  currentAppLocalizations.start,
  currentAppLocalizations.stop,
  currentAppLocalizations.toggle,
);
