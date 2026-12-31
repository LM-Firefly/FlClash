import 'package:fl_clash/host/app_update.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

extension ShownUpdate on ProviderContainer {
  set shownUpdate(AppUpdateState state) =>
      read(appUpdatesProvider.notifier).value = AppUpdate(
        state: state,
        installable: true,
      );
}
