import 'package:code_forge/code_forge.dart' show CodeForge;
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/editor.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/views/profiles/custom/custom_proxy_pem_field.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/glyph_finders.dart';
import '../helpers/test_app.dart';
import '../plugins/code_forge/support.dart' show initEditorNative, settle;

const _size = Size(1200, 1000);

class _InstalledApps extends SystemAction {
  @override
  Future<List<Package>> getPackages() async => ref.read(packagesProvider);

  @override
  Future<bool> isInstalledAppsPermissionGranted() async => true;
}

void main() {
  setUpAll(initEditorNative);

  Future<void> pump(WidgetTester tester, Widget page, bool canPaste) async {
    tester.view
      ..physicalSize = _size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        noProfiles,
        viewSizeProvider.overrideWithBuild((_, _) => _size),
        systemActionProvider.overrideWith(_InstalledApps.new),
        customProxyProvider.overrideWithBuild(
          (_, _) => const CustomProxy(id: 1, definition: {'type': 'openvpn'}),
        ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: PasteScope(
          canPaste: canPaste,
          child: TestApp(child: page),
        ),
      ),
    );
    await settle(tester);
  }

  for (final canPaste in [true, false]) {
    final paste = canPaste ? findsOneWidget : findsNothing;

    group(canPaste ? 'offered' : 'left out where the app cannot paste', () {
      testWidgets('in the editor menu', (tester) async {
        await pump(
          tester,
          const EditorPage(title: 'Editor', content: 'a: b', readOnly: false),
          canPaste,
        );
        final editor = find.byType(CodeForge);
        for (var i = 0; i < 40 && editor.evaluate().isEmpty; i++) {
          await settle(tester, 1);
        }
        await settle(tester, 4);
        await tester.tapAt(
          tester.getCenter(editor),
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        await settle(tester, 4);
        final l10n = currentAppLocalizations;
        expect(find.text(l10n.selectAll), findsOneWidget);
        expect(find.text(l10n.paste), paste);
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

      testWidgets('in the access control menu', (tester) async {
        await pump(tester, const AccessView(), canPaste);
        await tester.tap(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byGlyph(AppGlyphs.more),
          ),
        );
        await settle(tester, 8);
        final l10n = currentAppLocalizations;
        await tester.tap(find.text(l10n.action).last);
        await settle(tester, 8);
        expect(find.text(l10n.clipboardExport), findsOneWidget);
        expect(find.text(l10n.clipboardImport), paste);
        await tester.pumpWidget(const SizedBox.shrink());
      });

      testWidgets('beside a certificate', (tester) async {
        await pump(
          tester,
          const ProxyPemView(title: 'CA', field: ProxyField.ca),
          canPaste,
        );
        final l10n = currentAppLocalizations;
        expect(find.byTooltip(l10n.clearText), findsOneWidget);
        expect(find.byTooltip(l10n.paste), paste);
      });
    });
  }
}
