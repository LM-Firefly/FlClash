import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/host/web_dav.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/backup_and_restore.dart';
import 'package:fl_clash/views/web_dav/restore_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' show join;

import '../helpers/host.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/settings.dart';
import '../helpers/test_app.dart';

const _phone = Size(400, 900);
const _desktop = Size(1200, 900);

final class _Picked extends PlatformFile {
  _Picked(this.uri);

  @override
  final Uri uri;

  @override
  String get name => uri.pathSegments.last;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Picker extends FilePickerPlatform {
  _Picker(this.uri);

  final Uri? uri;
  int asked = 0;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    asked++;
    return switch (uri) {
      final uri? => _Picked(uri),
      null => null,
    };
  }
}

Never _refuse() =>
    throw const CoreMethodException(code: 'web_dav_full', message: 'refused');

void main() {
  Future<ProviderContainer> pumpPage(
    WidgetTester tester,
    Widget page, {
    Size size = _phone,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    widgetStore.run.answers.addAll({
      'backup.cancel': (_) => null,
      'backup.download': (_) => _refuse(),
      'backup.unpack': (_) => _refuse(),
    });
    final container = ProviderContainer(
      overrides: [viewSizeProvider.overrideWithBuild((_, _) => size)],
    );
    keepSettings(container);
    addTearDown(container.dispose);
    globalState.container = container;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(child: page),
      ),
    );
    await tester.pump();
    return container;
  }

  Future<(ProviderContainer, List<Object?>)> openSheet(
    WidgetTester tester, {
    Size size = _phone,
  }) async {
    final answers = <Object?>[];
    final container = await pumpPage(
      tester,
      Builder(
        builder: (context) => HostScaffold(
          body: TextButton(
            onPressed: () async => answers.add(
              await showFormSheet<bool>(
                context: context,
                builder: (_) =>
                    const RestoreSheet(file: BackupFile(name: 'backup.zip')),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
      size: size,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return (container, answers);
  }

  Future<void> tapRestore(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Restore'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore'));
    await tester.pump();
  }

  List<Object?> askedFor(String method) => [
    for (final (name, params) in widgetStore.channel.calls)
      if (name == method) params,
  ];

  for (final closes in [true, false]) {
    hostWidgets('a restore begins unless its sheet was closed: $closes', (
      tester,
    ) async {
      final saved = Completer<Object?>();
      await openSheet(tester);
      widgetStore.run.answers['settings.flush'] = (_) => saved.future;
      await tapRestore(tester);
      if (closes) {
        Navigator.of(tester.element(find.byType(RestoreSheet))).pop();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(RestoreSheet), findsNothing);
      }
      saved.complete(null);
      await tester.pumpAndSettle();

      expect(askedFor('backup.download'), closes ? isEmpty : hasLength(1));
    });
  }

  hostWidgets('a restore begins once it is confirmed', (tester) async {
    await openSheet(tester);
    const warning =
        'The profiles, proxies, rules, scripts and modules here are replaced '
        "by those in the backup. What it doesn't have is deleted";
    expect(find.text(warning), findsNothing);
    final before = widgetStore.channel.calls.length;

    await tester.tap(find.byTooltip('Restore'));
    await tester.pumpAndSettle();
    expect(find.text(warning), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(widgetStore.channel.calls.skip(before), isEmpty);

    await tapRestore(tester);
    await tester.pumpAndSettle();
    expect(askedFor('backup.download'), [
      {'name': 'backup.zip', 'all': true},
    ]);
  });

  for (final size in [_phone, _desktop]) {
    hostWidgets('the last row asks to delete the backup at $size', (
      tester,
    ) async {
      final (_, answers) = await openSheet(tester, size: size);

      await tester.ensureVisible(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(answers, [true]);
      expect(askedFor('backup.download'), isEmpty);
    });
  }

  group('a restore from a file', () {
    late Directory directory;

    setUp(() => directory = Directory.systemTemp.createTempSync('restore'));
    tearDown(() => directory.deleteSync(recursive: true));

    Future<void> pick(WidgetTester tester, Uri? uri) async {
      final former = FilePickerPlatform.instance;
      final picker = FilePickerPlatform.instance = _Picker(uri);
      addTearDown(() => FilePickerPlatform.instance = former);
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        paths,
        (_) async => directory.path,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          paths,
          null,
        ),
      );
      await pumpPage(tester, const BackupAndRestore());
      await tester.tap(find.text('Restore from a file'));
      for (var turn = 0; turn < 20; turn++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(picker.asked, 1);
    }

    File write(String name, List<int> bytes) =>
        File(join(directory.path, name))..writeAsBytesSync(bytes);

    hostWidgets('opens the sheet on the picked file, with nothing to delete', (
      tester,
    ) async {
      final file = write('mine.zip', [0x50, 0x4b, 3, 4, 0, 0]);
      await pick(tester, file.uri);
      await tester.pumpAndSettle();

      expect(find.byType(RestoreSheet), findsOneWidget);
      expect(find.text('mine.zip'), findsOneWidget);
      expect(find.text('Delete'), findsNothing);
      expect(askedFor('backup.unpack'), isEmpty);

      await tapRestore(tester);
      await tester.pumpAndSettle();
      expect(askedFor('backup.unpack'), [
        {'file': file.path, 'all': true},
      ]);
    });

    hostWidgets('opens nothing when no file is picked', (tester) async {
      await pick(tester, null);

      expect(find.byType(RestoreSheet), findsNothing);
      expect(find.text("This file can't be read"), findsNothing);
    });

    for (final (name, reason) in [
      ('notes.zip', 'Invalid backup file'),
      ('gone.zip', "This file can't be read"),
    ]) {
      hostWidgets('says why $name is refused and opens no sheet', (
        tester,
      ) async {
        write('notes.zip', 'plain text'.codeUnits);
        await pick(tester, Uri.file(join(directory.path, name)));

        expect(find.text(reason), findsOneWidget);
        expect(find.byType(RestoreSheet), findsNothing);
        await tester.pump(const Duration(seconds: 10));
        await tester.pumpAndSettle();
      });
    }
  });
}
