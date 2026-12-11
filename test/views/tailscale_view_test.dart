import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/tailscale.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../helpers/core_mocks.dart';
import '../helpers/test_app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ProviderContainer> pumpView(
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer(
      overrides: [
        tailnetDefaultHostnameProvider.overrideWith((_) async => 'mi-11'),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(800, 1600));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(
          locale: Locale('en'),
          child: TailscaleView(isAndroid: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  String? hintOfDialog(WidgetTester tester) =>
      tester.widget<InputDialog>(find.byType(InputDialog)).hintText;

  testWidgets('an empty field says what leaving it empty means', (
    tester,
  ) async {
    final container = await pumpView(tester);
    const controlServer = 'Optional, empty uses official Tailscale';
    const authKey = 'Optional, empty signs in by browser';

    for (final (title, text, hint) in [
      (
        'Device name',
        'Optional, empty uses mi-11',
        'Optional, empty uses mi-11',
      ),
      ('Control server', controlServer, controlServer),
      ('Auth key', authKey, 'Optional'),
    ]) {
      expect(find.text(text), findsOneWidget);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(hintOfDialog(tester), hint);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }

    container
        .read(tailscaleSettingProvider.notifier)
        .update(
          (state) => state.copyWith(
            hostname: 'laptop',
            controlUrl: 'https://hs.example.com',
            authKey: 'secret',
          ),
        );
    await tester.pumpAndSettle();

    expect(find.text('laptop'), findsOneWidget);
    expect(find.text('https://hs.example.com'), findsOneWidget);
    expect(find.text('••••••••'), findsOneWidget);
    expect(find.textContaining('empty uses'), findsNothing);
    expect(find.text(authKey), findsNothing);
  });

  testWidgets('signing out says when the saved auth key stops being used', (
    tester,
  ) async {
    final container = await pumpView(
      tester,
      overrides: [
        coreHandlerProvider.overrideWithValue(coreMocks().controller),
        tailnetPhaseProvider.overrideWithValue(TailnetPhase.connected),
      ],
    );

    for (final (authKey, ephemeral, told) in [
      ('', false, false),
      ('secret', false, true),
      ('secret', true, false),
    ]) {
      container
          .read(tailscaleSettingProvider.notifier)
          .update(
            (state) => state.copyWith(authKey: authKey, ephemeral: ephemeral),
          );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('leaves the tailnet', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('auth key won’t be used', findRichText: true),
        told ? findsOneWidget : findsNothing,
        reason: 'authKey "$authKey", ephemeral $ephemeral',
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }
  });
}
