import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host.dart';

void main() {
  hostWidgets('shows the shortcuts the OS refused', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(hotKeyFailuresProvider), isEmpty);

    widgetStore.run.refuseHotKeys({HotAction.view: 'taken'});
    await tester.pumpAndSettle();

    expect(container.read(hotKeyFailuresProvider), {'view': 'taken'});
  });
}
