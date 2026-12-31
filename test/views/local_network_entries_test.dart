import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/mitm_modules.dart';
import 'package:fl_clash/views/config/providers.dart';
import 'package:fl_clash/views/config/scripts.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/context_menu.dart';
import '../helpers/host.dart';
import '../helpers/local_network.dart';
import '../helpers/test_app.dart';
import '../helpers/test_database_providers.dart';

const _local = 'http://nas.local/b';

class _Scripts extends Scripts {
  @override
  Stream<List<Script>> build() => Stream.value([
    Script(
      id: 1,
      label: 'Remote script',
      lastUpdateTime: DateTime(2026),
      url: 'https://example.com/a.js',
    ),
  ]);
}

final _module = MitmModule(
  id: 1,
  name: 'Remote module',
  url: 'https://example.com/a.sgmodule',
  lastUpdateTime: DateTime(2026),
);

void main() {
  late List<String> asked;

  setUp(() => asked = []);

  Future<void> pump(
    WidgetTester tester,
    Widget view, [
    List<Override> overrides = const [],
  ]) async {
    const size = Size(1400, 1000);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        systemActionProvider.overrideWith(
          () => LocalNetworkSystemAction(asked, granted: false),
        ),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).update((_) => size);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(child: view),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> importFromUrl(WidgetTester tester) async {
    final l = currentAppLocalizations;
    await tap(tester, find.byTooltip(l.add));
    await tap(tester, find.text(l.importUrl));
  }

  Future<void> editUrl(
    WidgetTester tester,
    String name, {
    String? label,
  }) async {
    await rightClick(tester, find.text(name));
    await tester.pumpAndSettle();
    await tap(tester, find.text(label ?? currentAppLocalizations.url));
  }

  Future<void> submit(WidgetTester tester) async {
    final l = currentAppLocalizations;
    final button = find.byTooltip(l.submit);
    await tap(tester, button.evaluate().isEmpty ? find.text(l.submit) : button);
  }

  Iterable<Object?> sent() => widgetStore.calls
      .where((call) => call.$1.startsWith('resources.'))
      .map((call) => call.$2);

  for (final edits in [false, true]) {
    hostWidgets(
      'a script is not ${edits ? 'moved to' : 'read from'} a local link '
      'without the permission',
      (tester) async {
        await pump(tester, const ScriptsView(), [
          scriptsProvider.overrideWith(_Scripts.new),
        ]);

        await (edits
            ? editUrl(tester, 'Remote script')
            : importFromUrl(tester));
        await tester.enterText(find.byType(TextField), _local);
        await submit(tester);

        expect(asked, ['ask']);
        expect(sent(), isEmpty);
      },
    );

    hostWidgets(
      'a module is not ${edits ? 'moved to' : 'added from'} a local link '
      'without the permission',
      (tester) async {
        await widgetStore.putModules([_module]);
        await pump(tester, const MitmModulesView(), [
          mitmModulesProvider.overrideWith(() => TestMitmModules([_module])),
          mitmModuleStatusProvider.overrideWith((ref) async => const {}),
          mitmModuleContentProvider(
            _module.id,
          ).overrideWithBuild((ref, _) async => null),
        ]);

        final label = currentAppLocalizations.mitmEditModuleUrl;
        await (edits
            ? editUrl(tester, _module.name, label: label)
            : importFromUrl(tester));
        await tester.enterText(find.byType(EditableText), _local);
        await submit(tester);

        expect(asked, ['ask']);
        expect(sent(), isEmpty);
      },
    );
  }

  for (final batch in [false, true]) {
    hostWidgets(
      'without the permission ${batch ? 'a batch' : 'an import'} leaves out '
      'the local rule sets',
      (tester) async {
        await pump(tester, const ClashProvidersView());

        await importFromUrl(tester);
        if (batch) {
          await tap(tester, find.byTooltip('Batch import'));
          await tester.enterText(
            find.byType(TextField),
            '$_local\nhttps://a.example/cn.list',
          );
        } else {
          await tester.enterText(find.byType(TextFormField).last, _local);
        }
        await tester.pump();
        await submit(tester);

        expect(asked, ['ask']);
        expect(sent().join(), isNot(contains(_local)));
        expect(sent().length, batch ? 1 : 0);
      },
    );
  }
}
