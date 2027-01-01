import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';
import '../helpers/custom_providers_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final home = Directory.systemTemp.createTempSync('custom_providers');
    addTearDown(() => home.deleteSync(recursive: true));
    await useAppPaths(home);
  });

  late TestProvidersAction actions;

  Future<void> addFrom(WidgetTester tester, String source) async {
    await tester.tap(find.byTooltip(currentAppLocalizations.add));
    await tester.pumpAndSettle();
    await tester.tap(find.text(source).last);
    await tester.pumpAndSettle();
  }

  testWidgets('a provider is added once the form is saved', (tester) async {
    actions = await pumpProvidersView(tester, groups: usingSub);
    final l = currentAppLocalizations;

    await addFrom(tester, 'sub');
    expect(find.text(l.addProxyProvider), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(l.addProxyProvider), findsNothing);
    expect(actions.saved, isEmpty);

    await addFrom(tester, 'sub');
    await tester.tap(providerSaveButton());
    await tester.pumpAndSettle();
    expect(actions.saved, [(from: null, name: 'sub(1)', source: 'sub')]);
    expect(find.text('sub(1)'), findsOneWidget);
    expect(find.text(l.unused), findsOneWidget);
  });

  testWidgets('a name in use is refused in the form', (tester) async {
    actions = await pumpProvidersView(tester, groups: usingSub);
    final l = currentAppLocalizations;
    await addFrom(tester, 'sub');

    for (final (name, problem) in [
      ('sub', l.existsTip(l.name)),
      ('g', l.customIssueDuplicateName('g')),
      ('default', l.customIssueReservedName('default')),
      ('', l.customIssueEmptyName),
    ]) {
      await tester.enterText(providerNameField(), name);
      await tester.pump();
      expect(find.text(problem), findsOneWidget, reason: name);
      await tester.tap(providerSaveButton());
      await tester.pumpAndSettle();
    }
    expect(actions.saved, isEmpty);
  });

  testWidgets('a name the app numbers keeps off what nothing lists', (
    tester,
  ) async {
    actions = await pumpProvidersView(
      tester,
      groups: usingSub,
      overrides: const ProfileOverrides(
        proxyProviders: {'sub(1)': ProxyProviderOptions(filter: 'kept')},
      ),
    );
    await addFrom(tester, 'sub');

    await tester.tap(providerSaveButton());
    await tester.pumpAndSettle();

    expect(actions.saved.single.name, 'sub(2)');
    expect(providersOverrides().proxyProviders['sub(1)']?.filter, 'kept');
  });

  testWidgets('the first one of a profile starts with what was stored for its '
      'name', (tester) async {
    actions = await pumpProvidersView(
      tester,
      overrides: const ProfileOverrides(
        proxyProviders: {'sub': ProxyProviderOptions(filter: 'kept')},
      ),
    );
    await addFrom(tester, 'sub');

    await tester.tap(providerSaveButton());
    await tester.pumpAndSettle();

    expect(actions.saved.single.name, 'sub');
    expect(providersOverrides().proxyProviders['sub']?.filter, 'kept');
  });

  testWidgets('the form stays, taking no input, until the host answers', (
    tester,
  ) async {
    actions = await pumpProvidersView(tester, groups: usingSub);
    final l = currentAppLocalizations;
    await tester.tap(find.text('sub'));
    await tester.pumpAndSettle();
    final answer = actions.answer = Completer<void>();

    await tester.tap(providerSaveButton());
    await tester.pump();
    await tester.enterText(providerNameField(), 'typed late');
    await tester.tap(find.text(l.delete), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(find.text(l.editProxyProvider), findsOneWidget);
    expect(find.text('typed late'), findsNothing);
    expect(find.text(l.confirmDeleteProxyProvider('sub')), findsNothing);

    answer.completeError(StateError('refused'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, l.confirm));
    await tester.pumpAndSettle();
    expect(find.text(l.editProxyProvider), findsOneWidget);
  });

  testWidgets('saving from outside a page over the form leaves that page', (
    tester,
  ) async {
    actions = await pumpProvidersView(
      tester,
      groups: usingSub,
      size: const Size(400, 800),
    );
    final l = currentAppLocalizations;
    await tester.tap(find.text('sub'));
    await tester.pumpAndSettle();
    await tester.enterText(providerNameField(), 'changed');
    await tester.ensureVisible(find.text(l.addSettingEntry));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.addSettingEntry));
    await tester.pumpAndSettle();
    final offered = tester.getCenter(find.text(l.testInterval));
    final answer = actions.answer = Completer<void>();

    await tester.tapAt(const Offset(200, 40));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, l.confirm));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((widget) => widget is SelectionSheet),
      findsNothing,
    );
    await tester.tapAt(offered);
    await tester.pumpAndSettle();
    expect(find.text(l.testInterval), findsNothing);

    answer.complete();
    await tester.pumpAndSettle();
    expect(find.text(l.editProxyProvider), findsNothing);
  });

  testWidgets('a provider of a profile that is gone takes another', (
    tester,
  ) async {
    actions = await pumpProvidersView(
      tester,
      overrides: const ProfileOverrides(
        proxyProviders: {'old': ProxyProviderOptions(source: 'gone')},
      ),
    );
    final l = currentAppLocalizations;
    expect(find.byType(InfoMessageButton), findsOneWidget);

    await tester.tap(find.text('old'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.source));
    await tester.pumpAndSettle();
    await tester.tap(find.text('sub').last);
    await tester.pumpAndSettle();
    await tester.tap(providerSaveButton());
    await tester.pumpAndSettle();

    expect(actions.saved, [(from: 'old', name: 'old', source: 'sub')]);
    expect(find.byType(InfoMessageButton), findsNothing);
  });

  testWidgets('deleting waits for a yes', (tester) async {
    actions = await pumpProvidersView(tester, groups: usingSub);
    final l = currentAppLocalizations;

    Future<void> ask() async {
      await tester.tap(find.text('sub'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.delete));
      await tester.pumpAndSettle();
    }

    await ask();
    expect(find.text(l.confirmDeleteProxyProvider('sub')), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, l.cancel));
    await tester.pumpAndSettle();
    expect(actions.deleted, isEmpty);

    await ask();
    await tester.tap(find.widgetWithText(TextButton, l.delete));
    await tester.pumpAndSettle();
    expect(actions.deleted, ['sub']);
  });

  testWidgets('a cut off name shows whole under the pointer', (tester) async {
    final name = 'a very long provider name ' * 8;
    actions = await pumpProvidersView(
      tester,
      overrides: ProfileOverrides(
        proxyProviders: {name: const ProxyProviderOptions(source: 'sub')},
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);

    await mouse.moveTo(tester.getCenter(find.text(name)));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(find.text(name), findsNWidgets(2));
  });
}
