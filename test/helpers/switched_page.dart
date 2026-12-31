import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

/// Stands in for the tabs around a page: hides it, shows it, or switches it.
class PageTabs {
  final shown = ValueNotifier(true);
  final switching = ValueNotifier(false);

  Widget wrap(Widget page) => PageSwitchScope(
    switching: switching,
    child: ValueListenableBuilder(
      valueListenable: shown,
      builder: (_, shown, child) => PageActivityScope(
        isActive: shown,
        child: TickerMode(enabled: shown, child: child!),
      ),
      child: page,
    ),
  );
}

Future<Map<Type, int>> rebuildsDuring(Future<void> Function() body) async {
  final rebuilds = <Type, int>{};
  debugOnRebuildDirtyWidget = (element, _) => rebuilds.update(
    element.widget.runtimeType,
    (count) => count + 1,
    ifAbsent: () => 1,
  );
  addTearDown(() => debugOnRebuildDirtyWidget = null);
  await body();
  debugOnRebuildDirtyWidget = null;
  return rebuilds;
}
