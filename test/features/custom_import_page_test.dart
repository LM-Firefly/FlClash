import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/custom_profile_import.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/custom/custom.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';
import '../helpers/host.dart';
import '../helpers/local_network.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

final class _Upload extends PlatformFile {
  @override
  Future<Uint8List> readAsBytes() async => Uint8List(1);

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

final _skipped = [
  'dns.nameserver: 1.1.1.1#en0',
  for (var i = 0; i < 1049; i++) 'field-$i',
];

class _ImportAction extends ProfilesAction {
  int imports = 0;
  Future<void> Function() answer = () async {};
  final deleted = <int>[];
  bool bringsRouting = true;

  @override
  Future<CustomProfileImport> readCustomImport(
    int profileId,
    Uint8List bytes,
  ) async => (
    proxyProviders: const <ImportedProvider>[],
    ruleProviders: const <ImportedProvider>[],
    proxies: const <Map<String, dynamic>>[],
    profileProxies: const <String>{},
    proxyGroups: const <ProxyGroup>[],
    rules: [if (bringsRouting) Rule.parse('MATCH,DIRECT')],
    overrides: const ProfileOverrides(dnsOverrideKeys: {.enable}),
    outboundNames: const <String, String>{},
    ruleSetNames: const <String, String>{},
    skipped: _skipped,
  );

  @override
  Future<List<String>> importCustomProfile(
    int profileId,
    CustomProfileImport config,
  ) async {
    await answer();
    imports++;
    return config.skipped;
  }

  @override
  Future<void> deleteProfile(int id) async => deleted.add(id);
}

class _Rules extends ProfileRules {
  @override
  Stream<List<Rule>> build(int profileId) => Stream.value(const []);
}

class _Groups extends ProxyGroups {
  @override
  Stream<List<ProxyGroup>> build(int profileId) => Stream.value(const []);
}

class _Dialers extends ProxyDialers {
  @override
  Stream<Map<int, String>> build(int profileId) => Stream.value(const {});
}

class _Proxies extends CustomProxies {
  @override
  Stream<List<CustomProxy>> build() => Stream.value(const []);
}

class _NoSetup extends SetupAction {
  @override
  void autoApplyEdits() {}
}

void main() {
  late _ImportAction action;
  late Profile profile;

  setUp(() async {
    await useAppPaths(Directory.systemTemp);
    final previous = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = previous);
    FilePickerPlatform.instance = _Picker();
    action = _ImportAction();
  });

  Future<void> open(
    WidgetTester tester, {
    required bool isNew,
    List<String>? asked,
  }) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    profile = Profile.custom(label: 'mine').copyWith(
      overrides: ProfileOverrides(
        dnsOverrideKeys: {if (!isNew) DnsOverrideKey.enable},
      ),
    );
    final container = ProviderContainer(
      overrides: [
        profilesActionProvider.overrideWith(() => action),
        if (asked != null)
          systemActionProvider.overrideWith(
            () => LocalNetworkSystemAction(asked, granted: false),
          ),
        profilesProvider.overrideWith(() => TestProfiles([profile])),
        currentProfileIdProvider.overrideWithBuild((_, _) => null),
        profileRulesProvider.overrideWith2((_) => _Rules()),
        proxyGroupsProvider.overrideWith2((_) => _Groups()),
        proxyDialersProvider.overrideWith2((_) => _Dialers()),
        customProfileDataProvider(
          profile.id,
        ).overrideWithValue(const CustomProfileData()),
        setupActionProvider.overrideWith(_NoSetup.new),
        customProxiesProvider.overrideWith(_Proxies.new),
        customProxyCoreErrorsProvider.overrideWith((_) async => const {}),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.listen(proxyDialersProvider(profile.id), (_, _) {});
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(1400, 1000));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Builder(
            builder: (context) => FilledButton(
              onPressed: () => BaseNavigator.push(
                context,
                CustomProfileView(profileId: profile.id, isNew: isNew),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> import(WidgetTester tester) async {
    final l = currentAppLocalizations;
    await tester.tap(find.byTooltip(l.import));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.importFile));
    for (var frame = 0; frame < 17; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('only a confirmed import that is done says what was skipped', (
    tester,
  ) async {
    await open(tester, isNew: false);
    final l = currentAppLocalizations;
    for (final (i, choice) in [l.cancel, l.replace, l.replace].indexed) {
      action.answer = () async {
        if (i == 1) throw const FormatException('refused');
      };
      await import(tester);
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
      final accepted = i == 2;
      expect(action.imports, accepted ? 1 : 0);
      expect(
        find.text(skippedImportText(_skipped), findRichText: true),
        accepted ? findsOneWidget : findsNothing,
      );
      if (i > 0) await tester.tap(find.text(l.confirm));
      await tester.pumpAndSettle();
    }
    final text = skippedImportText(_skipped);
    expect(text, allOf(contains('1050'), contains('1.1.1.1#en0')));
    expect(text, allOf(contains('field-6'), isNot(contains('field-7'))));
  });

  testWidgets('settings alone are imported without asking to replace', (
    tester,
  ) async {
    await open(tester, isNew: false);
    action.bringsRouting = false;
    await import(tester);
    await tester.pumpAndSettle();
    expect(action.imports, 1);
    expect(find.text(currentAppLocalizations.replace), findsNothing);
  });

  for (final refused in [false, true]) {
    testWidgets(
      'a new profile left ${refused ? 'after a refused' : 'during an'} '
      'import is ${refused ? 'dropped' : 'kept'}',
      (tester) async {
        await open(tester, isNew: true);
        final l = currentAppLocalizations;
        final answer = Completer<void>();
        action.answer = () => answer.future;
        await import(tester);
        if (refused) {
          answer.completeError(const FormatException('refused'));
          await tester.pumpAndSettle();
          await tester.tap(find.text(l.confirm));
          await tester.pumpAndSettle();
        }
        unawaited(globalState.navigatorKey.currentState!.maybePop());
        for (var frame = 0; frame < 10; frame++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        if (!refused) {
          await tester.tap(find.text(l.cancel));
          for (var frame = 0; frame < 10; frame++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
        }
        expect(find.byType(CustomProfileView), findsNothing);
        expect(action.deleted, refused ? [profile.id] : isEmpty);
        if (!refused) answer.complete();
        await tester.pumpAndSettle();
      },
    );
  }

  hostWidgets('a local link is not read without the permission', (
    tester,
  ) async {
    final read = <Uri>[];
    widgetStore.run.serve((url) {
      read.add(url);
      return null;
    });
    final asked = <String>[];
    await open(tester, isNew: false, asked: asked);
    final l = currentAppLocalizations;

    await tester.tap(find.byTooltip(l.import));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.importUrl));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'http://nas.local/a.yaml');
    await tester.tap(find.text(l.submit));
    await tester.pumpAndSettle();

    expect(asked, ['ask']);
    expect(read, isEmpty);
    expect(find.text(l.localImportPermissionDenied), findsOne);
  });
}
