import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/mitm_modules.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' show join;

import '../helpers/app_paths.dart';
import '../helpers/glyph_finders.dart';
import '../helpers/host.dart';
import '../helpers/module_reads.dart';
import '../helpers/test_app.dart';
import '../plugins/code_forge/support.dart' show initEditorNative;

const _text = '#!name=Sample\n\n[MITM]\nhostname = %APPEND% *.example.com\n';

final _remote = MitmModule(
  id: 1,
  name: 'Sample',
  url: 'https://example.com/sample.sgmodule',
  lastUpdateTime: DateTime(2026, 10, 24),
  order: 0,
);

final _local = MitmModule(
  id: 2,
  name: 'Mine',
  lastUpdateTime: DateTime(2026, 10, 24),
  order: 1,
);

void main() {
  useTemporaryAppPaths();
  setUpAll(initEditorNative);

  late ProviderContainer container;

  Future<void> pump(WidgetTester tester) async {
    const size = Size(600, 1600);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await widgetStore.putModules([_remote, _local]);
    container = ProviderContainer(
      overrides: [
        mitmModuleStatusProvider.overrideWith((_) async => const {}),
        for (final module in [_remote, _local])
          mitmModuleContentProvider(
            module.id,
          ).overrideWithBuild((_, _) async => moduleDetails('', moduleRead())),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).update((_) => size);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: MitmModulesView()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<File> moduleFile(WidgetTester tester) async {
    final dir = await tester.runAsync(() => appPath.mitmModulesDirPath);
    return File(join(dir!, _remote.fileName))
      ..parent.createSync(recursive: true);
  }

  void startUpdate() =>
      container.read(updatingKeysProvider.notifier).start(_remote.updatingKey);

  Future<void> openMenu(WidgetTester tester, String name) async {
    await tester.longPress(find.text(name));
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> openPreview(WidgetTester tester) async {
    await openMenu(tester, _remote.name);
    await tester.tap(find.text(currentAppLocalizations.preview));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  hostWidgets('a remote module shows its stored text, read-only, also while it '
      'updates', (tester) async {
    (await moduleFile(tester)).writeAsStringSync(_text);
    await pump(tester);
    startUpdate();
    await tester.pump();

    await openPreview(tester);

    final editor = tester.state<EditorViewState>(find.byType(EditorView));
    expect(editor.controller!.text, _text);
    expect(editor.controller!.readOnly, isTrue);
    expect(find.byGlyph(AppGlyphs.check), findsNothing);
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithGlyph(IconButton, AppGlyphs.search),
          )
          .onPressed,
      isNotNull,
    );
    await tester.pumpWidget(const SizedBox());
  });

  hostWidgets('a missing module file is told instead of shown empty', (
    tester,
  ) async {
    final file = await moduleFile(tester);
    if (file.existsSync()) file.deleteSync();
    await pump(tester);

    await openPreview(tester);

    expect(
      find.text(currentAppLocalizations.mitmModuleFileMissing),
      findsOneWidget,
    );
    expect(find.byType(EditorPage), findsNothing);
  });

  hostWidgets('the list offers no preview of a local module', (tester) async {
    await pump(tester);

    await openMenu(tester, _local.name);

    expect(find.text(currentAppLocalizations.edit), findsOneWidget);
    expect(find.text(currentAppLocalizations.preview), findsNothing);
  });

  for (final openedFirst in [false, true]) {
    hostWidgets('F2193 the list moves no module that is updating, its menu '
        'opened first: $openedFirst', (tester) async {
      await pump(tester);
      if (openedFirst) await openMenu(tester, _remote.name);
      startUpdate();
      await tester.pump();
      if (!openedFirst) await openMenu(tester, _remote.name);

      await tester.tap(find.text(currentAppLocalizations.mitmEditModuleUrl));
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(EditableText), findsNothing);
    });
  }
}
