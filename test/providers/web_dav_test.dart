import 'package:fl_clash/host/web_dav.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host.dart';

void main() {
  hostWidgets('the list stays as it is while an upload goes on', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final lists = <List<BackupFile>?>[];
    final sent = <int?>[];
    container.listen(webDavFilesProvider, (_, files) => lists.add(files));
    container.listen(
      webDavProvider,
      (_, status) => sent.add(status.upload?.sent?.done),
    );
    Future<void> show(int? done, List<String> names) async {
      widgetStore.run.showWebDav({
        'files': [
          for (final name in names)
            {'name': name, 'os': 'macos', 'time': 1700000000000, 'size': 12},
        ],
        'upload': {
          'sent': done == null ? null : {'done': done, 'total': 40},
        },
      });
      await tester.pump(const Duration(milliseconds: 1));
    }

    await show(null, ['a.zip']);
    for (final done in [10, 20, 30, 40]) {
      await show(done, ['a.zip']);
    }
    expect(sent, [null, 10, 20, 30, 40]);
    expect(lists, hasLength(1));

    await show(40, ['b.zip', 'a.zip']);
    expect(lists.last!.map((file) => file.name), ['b.zip', 'a.zip']);
    expect(lists, hasLength(2));
  });
}
