import 'dart:convert';
import 'dart:io';

import 'package:code_forge/code_forge.dart' show CodeForgeControllerEditing;
import 'package:file_picker/file_picker.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/edit.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' show join;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../helpers/app_paths.dart';
import '../helpers/context_menu.dart';
import '../helpers/record_host.dart';
import '../plugins/code_forge/support.dart' show initEditorNative;
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';
import '../helpers/host_scaffold.dart';

final class _Upload extends PlatformFile {
  @override
  String get name => 'upload.yaml';

  @override
  Future<Uint8List> readAsBytes() async => utf8.encode('mixed-port: 9000');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Picker extends FilePickerPlatform {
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
  }) async => _Upload();
}

/// The edit page disposes the profile by scheduling an auto-apply; keep that a
/// no-op so the setup machinery never runs in a widget test.
class _NoopSetupAction extends SetupAction {
  @override
  void autoApplyProfile() {}
}

Profile _urlProfile() =>
    Profile.normal(label: 'test', url: 'https://example.com/sub');

/// Pumps [EditProfileView] inside a page route (as `showExtend` does), with an
/// outside focus node so escape behavior can be asserted.
Future<FocusNode> pumpEditProfile(
  WidgetTester tester, {
  Profile? profile,
  List<Override> overrides = const [],
  Future<FileInfo?> Function(Profile profile)? fileInfoReader,
  bool readsDisk = false,
}) async {
  tester.view.physicalSize = const Size(900, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final container = ProviderContainer(
    overrides: [
      setupActionProvider.overrideWith(() => _NoopSetupAction()),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  // Unmount the widget tree before the container is disposed so State.dispose
  // (which reads a provider) runs against a live container. Teardowns run LIFO,
  // so this must be registered after `container.dispose`.
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
  });
  globalState.container = container;
  container.read(viewSizeProvider.notifier).value = const Size(900, 800);

  final outsideFocus = FocusNode();
  addTearDown(outsideFocus.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: HostApp(
        navigatorKey: globalState.navigatorKey,
        builder: (context, child) {
          return wrapAppScopes(context, child!);
        },
        home: HostScaffold(
          body: Column(
            children: [
              Focus(focusNode: outsideFocus, child: const SizedBox()),
              Expanded(
                child: Navigator(
                  pages: [
                    const RootPage(child: SizedBox.shrink()),
                    RootPage(
                      child: Builder(
                        builder: (context) => HostScaffold(
                          body: EditProfileView(
                            profile: profile ?? _urlProfile(),
                            fileInfoReader: readsDisk
                                ? null
                                : fileInfoReader ??
                                      (_) async => FileInfo(
                                        size: 0,
                                        lastModified: DateTime.utc(
                                          2026,
                                          11,
                                          21,
                                          8,
                                        ),
                                      ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  onDidRemovePage: (_) {},
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();

  outsideFocus.requestFocus();
  await tester.pump();
  return outsideFocus;
}

bool _isInAppBar() {
  final context = FocusManager.instance.primaryFocus?.context;
  return context?.findAncestorWidgetOfExactType<AppBar>() != null;
}

bool _isTextFieldFocused() {
  final context = FocusManager.instance.primaryFocus?.context;
  return context?.findAncestorWidgetOfExactType<EditableText>() != null;
}

bool _saveEnabled(WidgetTester tester) {
  final save = find.ancestor(
    of: find.byTooltip('Save'),
    matching: find.byType(IconButton),
  );
  return tester.widget<IconButton>(save).onPressed != null;
}

void main() {
  group('profile draft', () {
    const profile = Profile(
      id: 7,
      label: 'Local',
      autoUpdateDuration: Duration.zero,
    );
    late File file;

    setUp(() async {
      final home = Directory.systemTemp.createTempSync('profile-draft-');
      addTearDown(() => home.deleteSync(recursive: true));
      await useAppPaths(home);
      await initEditorNative();
      RecordHost();
      file = await profile.file;
      file
        ..createSync(recursive: true)
        ..writeAsStringSync('mixed-port: 7890');
      final picker = FilePickerPlatform.instance;
      addTearDown(() => FilePickerPlatform.instance = picker);
      FilePickerPlatform.instance = _Picker();
    });

    Future<void> open(WidgetTester tester) async {
      await pumpEditProfile(
        tester,
        profile: profile,
        overrides: [
          profilesProvider.overrideWith(() => TestProfiles([profile])),
        ],
      );
      await tester.pumpAndSettle();
    }

    Future<void> pumpUntil(WidgetTester tester, bool Function() ready) async {
      for (var i = 0; i < 100 && !ready(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(ready(), isTrue);
    }

    Future<void> edit(
      WidgetTester tester,
      String initial,
      String edited,
    ) async {
      await tester.tap(find.text(currentAppLocalizations.profile));
      final view = find.byType(EditorView);
      String? loaded() => view.evaluate().isEmpty
          ? null
          : tester.state<EditorViewState>(view).controller?.text;
      await pumpUntil(tester, () => loaded() != null);
      expect(loaded(), initial);
      final page = find.byType(EditorPage);
      tester.state<EditorViewState>(view).controller!.replaceText(edited);
      await tester.pumpAndSettle();
      final save = find.byTooltip(currentAppLocalizations.save);
      await tester.tap(find.descendant(of: page, matching: save));
      await pumpUntil(tester, () => page.evaluate().isEmpty);
      await tester.pumpAndSettle();
    }

    testWidgets('restoring the disk text clears the profile draft', (
      tester,
    ) async {
      await open(tester);
      final original = file.readAsStringSync();
      const draft = 'mixed-port: 9000';
      await edit(tester, original, draft);
      expect(_saveEnabled(tester), isTrue);
      await edit(tester, draft, original);
      expect(_saveEnabled(tester), isFalse);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(EditProfileView), findsNothing);
    });

    testWidgets('edits the upload and saves it over the disk copy', (
      tester,
    ) async {
      await open(tester);
      final row = find.text(currentAppLocalizations.profile);
      await rightClick(tester, row);
      await tester.pumpAndSettle();
      await tester.tap(find.text(currentAppLocalizations.upload));
      await tester.pumpAndSettle();
      const edited = 'mixed-port: 9000\nmode: rule';
      await edit(tester, 'mixed-port: 9000', edited);
      await tester.tap(find.byTooltip(currentAppLocalizations.save));
      await pumpUntil(
        tester,
        () =>
            globalState.container
                .read(profilesProvider)
                .single
                .lastUpdateDate !=
            null,
      );
      expect(file.readAsStringSync(), edited);
    });
  });

  group('a subscription', () {
    late Directory home;
    // Asking the profile for its file would wait on the disk mid-test.
    File configOf(Profile profile) =>
        File(join(home.path, profilesDirectoryName, '${profile.id}.yaml'));

    setUp(() async {
      home = Directory.systemTemp.createTempSync('profile-remote-');
      addTearDown(() => home.deleteSync(recursive: true));
      await useAppPaths(home);
      globalState.packageInfo = PackageInfo(
        appName: 'FlClash',
        packageName: 'com.follow.clash',
        version: '1.0.0',
        buildNumber: '1',
      );
    });

    testWidgets('F2209 without a config gets none from being looked at', (
      tester,
    ) async {
      final profile = _urlProfile();
      await pumpEditProfile(tester, profile: profile, readsDisk: true);
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(configOf(profile).existsSync(), isFalse);
      expect(find.text(currentAppLocalizations.profile), findsOneWidget);
    });
  });

  testWidgets('reverting name and minutes clears unsaved changes', (
    tester,
  ) async {
    await pumpEditProfile(tester);
    final name = find.byType(EditableText).first;
    await tester.pumpAndSettle();
    expect(_saveEnabled(tester), isFalse);
    expect(isKeptOpen, isFalse);
    await tester.enterText(name, 'Renamed');
    await tester.pumpAndSettle();
    expect(_saveEnabled(tester), isTrue);
    expect(isKeptOpen, isTrue);
    await tester.enterText(name, 'test');
    await tester.pump();
    expect(_saveEnabled(tester), isFalse);
    expect(isKeptOpen, isFalse);
    final interval = find.byType(EditableText).last;
    final minutes = tester.widget<EditableText>(interval).controller.text;
    await tester.enterText(interval, '');
    await tester.pump();
    expect(_saveEnabled(tester), isTrue);
    await tester.enterText(interval, '0$minutes');
    await tester.pump();
    expect(_saveEnabled(tester), isFalse);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(EditProfileView), findsNothing);
  });

  testWidgets('profile back protects a changed name', (tester) async {
    await pumpEditProfile(tester);
    final name = find.byType(EditableText).first;
    await tester.enterText(name, 'Renamed');
    await tester.pump();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Renamed'), findsOneWidget);
  });

  testWidgets('a padded secret tracks edits and reverts', (tester) async {
    final profile = _urlProfile().copyWith(ageSecretKey: ' old ');
    await pumpEditProfile(tester, profile: profile);
    expect(_saveEnabled(tester), isFalse);
    final secret = find.descendant(
      of: find.byType(FormRowSecretTextField),
      matching: find.byType(EditableText),
    );
    await tester.enterText(secret, 'sample');
    await tester.pump();
    expect(_saveEnabled(tester), isTrue);
    await Navigator.maybePop(tester.element(secret));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.enterText(secret, 'old');
    await tester.pump();
    expect(_saveEnabled(tester), isFalse);
    await Navigator.maybePop(tester.element(secret));
    await tester.pumpAndSettle();
    expect(find.byType(EditProfileView), findsNothing);
  });

  testWidgets('invalid edits stay for a retry from the back prompt', (
    tester,
  ) async {
    final profile = _urlProfile();
    await pumpEditProfile(
      tester,
      profile: profile,
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles([profile])),
      ],
    );
    final name = find.byType(EditableText).first;
    await tester.enterText(name, '');
    await tester.pump();
    await tester.tap(find.byTooltip('Save'));
    await tester.pumpAndSettle();
    expect(
      find.text(currentAppLocalizations.profileNameNullValidationDesc),
      findsOneWidget,
    );
    await tester.enterText(name, 'Updated');
    await tester.pump();
    await Navigator.maybePop(tester.element(name));
    await tester.pumpAndSettle();
    await tester.tap(find.text(currentAppLocalizations.confirm));
    await tester.pumpAndSettle();
    expect(
      globalState.container.read(profilesProvider).single.label,
      'Updated',
    );
    expect(find.byType(EditProfileView), findsNothing);
  });

  testWidgets('tabbing into the edit page reaches the form past its bar', (
    tester,
  ) async {
    final outsideFocus = await pumpEditProfile(tester);
    expect(FocusManager.instance.primaryFocus, outsideFocus);

    for (var i = 0; i < 4 && !_isTextFieldFocused(); i++) {
      if (i > 0) {
        expect(_isInAppBar(), isTrue);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(_isTextFieldFocused(), isTrue);
    expect(find.byTooltip('Save'), findsOneWidget);
  });

  testWidgets(
    'the profile file row shows its size and update time without chips',
    (tester) async {
      await pumpEditProfile(tester);
      await tester.pump(commonDuration);
      final row = find.widgetWithText(
        DecorationListItem,
        currentAppLocalizations.profile,
      );
      expect(row, findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.byType(LastUpdateTimeText)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text(0.traffic.show)),
        findsOneWidget,
      );
    },
  );

  testWidgets('the keyboard neither corrects nor learns the subscription url', (
    tester,
  ) async {
    await pumpEditProfile(tester);

    final url = tester.widget<EditableText>(
      find.descendant(
        of: find.widgetWithText(FormRow, currentAppLocalizations.url),
        matching: find.byType(EditableText),
      ),
    );
    expect(url.autocorrect, isFalse);
    expect(url.enableIMEPersonalizedLearning, isFalse);
  });

  testWidgets('turning updates back off ignores an invalid interval', (
    tester,
  ) async {
    await pumpEditProfile(
      tester,
      profile: _urlProfile().copyWith(autoUpdate: false),
    );
    final toggle = find.byType(Switch).first;
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    final interval = find.byType(EditableText).last;
    await tester.enterText(interval, '');
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(_saveEnabled(tester), isFalse);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(EditProfileView), findsNothing);
  });

  testWidgets('saving with auto update off ignores an emptied interval', (
    tester,
  ) async {
    final profile = _urlProfile();
    await pumpEditProfile(
      tester,
      profile: profile,
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles([profile])),
      ],
    );
    final interval = find.byType(EditableText).last;

    await tester.enterText(interval, '');
    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    await tester.tap(find.byTooltip('Save'));
    await tester.pump();

    expect(tester.takeException(), isNull);
    final saved = globalState.container.read(profilesProvider).single;
    expect(saved.autoUpdate, isFalse);
    expect(saved.autoUpdateDuration, profile.autoUpdateDuration);
  });
}
