import 'dart:async';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/views/config/mitm.dart';
import 'package:fl_clash/views/config/mitm_certificate.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/mitm_fakes.dart';

const _group = MitmSection();

void main() {
  final harness = MitmViewHarness();

  setUpAll(() {
    registerFallbackValue(<String, Object?>{});
  });

  Finder button(String label) => find.widgetWithText(TextButton, label);

  group('without a certificate the certificate row', () {
    Future<void> tapRow(WidgetTester tester) async {
      await harness.pumpView(tester, view: _group);
      expect(
        find.text(currentAppLocalizations.mitmTrustNotGenerated),
        findsOneWidget,
      );
      await tester.tap(find.text(currentAppLocalizations.certificate));
      await tester.pumpAndSettle();
    }

    caWidgets('asks before generating one', (tester) async {
      await tapRow(tester);

      expect(
        find.text(currentAppLocalizations.mitmNoCertificateTip),
        findsOneWidget,
      );
      expect(caMaker.asked, 0);
    });

    caWidgets('generates one and opens it once confirmed', (tester) async {
      await tapRow(tester);
      await tester.tap(button(currentAppLocalizations.generate));
      await tester.pumpAndSettle();

      expect(caMaker.asked, 1);
      expect(find.text(testMitmCertificate.subject), findsOneWidget);
      expect(
        find.text(currentAppLocalizations.regenerateCertificate),
        findsOneWidget,
      );
    });

    caWidgets('waits for a certificate being made instead of asking again', (
      tester,
    ) async {
      final made = Completer<MitmCertificate>();
      await tapRow(tester);
      caMaker.make = () => made.future;
      await tester.tap(button(currentAppLocalizations.generate));
      await tester.pumpAndSettle();

      await tester.tap(find.text(currentAppLocalizations.certificate));
      await tester.pumpAndSettle();
      expect(
        find.text(currentAppLocalizations.mitmNoCertificateTip),
        findsNothing,
      );

      made.complete(testMitmCertificate);
      await tester.pumpAndSettle();
      expect(caMaker.asked, 1);
      expect(find.text(testMitmCertificate.subject), findsWidgets);
    });

    caWidgets('a failed read offers no generation until a read finds none', (
      tester,
    ) async {
      await harness.pumpView(tester, view: _group);
      when(() => harness.mocks.api.mitmCertificate()).thenAnswer(
        (_) => Future.error(
          const CoreMethodException(code: 'core_error', message: 'no core'),
        ),
      );
      harness.container.invalidate(mitmCaProvider);
      await tester.pumpAndSettle();

      await tester.tap(find.text(currentAppLocalizations.certificate));
      await tester.pumpAndSettle();
      expect(
        find.text(currentAppLocalizations.mitmNoCertificateTip),
        findsNothing,
      );
      expect(find.textContaining('no core'), findsOneWidget);
      await tester.tap(button(currentAppLocalizations.confirm));
      await tester.pumpAndSettle();

      when(
        () => harness.mocks.api.mitmCertificate(),
      ).thenAnswer((_) async => null);
      await tester.tap(find.text(currentAppLocalizations.certificate));
      await tester.pumpAndSettle();
      expect(
        find.text(currentAppLocalizations.mitmNoCertificateTip),
        findsOneWidget,
      );
      expect(caMaker.asked, 0);
    });

    caWidgets('a read that recovers lets only one entry make a certificate', (
      tester,
    ) async {
      await harness.pumpView(tester, view: _group);
      when(() => harness.mocks.api.mitmCertificate()).thenAnswer(
        (_) => Future.error(
          const CoreMethodException(code: 'core_error', message: 'no core'),
        ),
      );
      harness.container.invalidate(mitmCaProvider);
      await tester.pump(const Duration(seconds: 20));
      when(
        () => harness.mocks.api.mitmCertificate(),
      ).thenAnswer((_) async => null);
      final made = Completer<MitmCertificate>();
      caMaker.make = () => made.future;

      await tester.tap(find.text(currentAppLocalizations.certificate));
      await tester.pumpAndSettle();
      await tester.tap(button(currentAppLocalizations.generate));
      await tester.pump(const Duration(minutes: 1));
      await harness.toggleEnable(tester);
      await tester.tap(button(currentAppLocalizations.confirm));
      await tester.pump(const Duration(minutes: 1));

      expect(caMaker.asked, 1);
      made.complete(testMitmCertificate);
      await tester.pumpAndSettle();
      expect(harness.saved().enable, isTrue);
    });

    caWidgets('a second entry waits for a read already running again', (
      tester,
    ) async {
      await harness.pumpView(tester, view: _group);
      when(() => harness.mocks.api.mitmCertificate()).thenAnswer(
        (_) => Future.error(
          const CoreMethodException(code: 'core_error', message: 'no core'),
        ),
      );
      harness.container.invalidate(mitmCaProvider);
      await tester.pumpAndSettle();
      final read = Completer<Map<String, Object?>?>();
      when(
        () => harness.mocks.api.mitmCertificate(),
      ).thenAnswer((_) => read.future);
      clearInteractions(harness.mocks.api);

      await tester.tap(find.text(currentAppLocalizations.certificate));
      await tester.pump();
      await harness.toggleEnable(tester);
      await tester.tap(button(currentAppLocalizations.confirm));
      await tester.pump();

      verify(() => harness.mocks.api.mitmCertificate()).called(1);
      read.complete(testMitmCertificate.toJson());
      await tester.pumpAndSettle();
      expect(harness.saved().enable, isTrue);
    });

    caWidgets('generates nothing when cancelled', (tester) async {
      await tapRow(tester);
      await tester.tap(button(currentAppLocalizations.cancel));
      await tester.pumpAndSettle();

      expect(caMaker.asked, 0);
      expect(find.text(testMitmCertificate.subject), findsNothing);
    });
  });

  caWidgets('status opens at the content inset', (tester) async {
    await harness.pumpView(tester, certificate: testMitmCertificate);
    final sheet = find.byType(MitmCertificateSheet);
    final status = find.widgetWithText(
      DecorationListItem,
      currentAppLocalizations.status,
    );
    expect(
      tester.getTopLeft(status).dy - tester.getTopLeft(sheet).dy,
      tester.element(sheet).contentTopPadding,
    );
  });

  caWidgets('the certificate sheet stays open and rechecks on coming back', (
    tester,
  ) async {
    final store = FakeMitmTrustStore(MitmTrust.notInstalled);
    await harness.pumpView(
      tester,
      certificate: testMitmCertificate,
      store: store,
      view: _group,
    );
    await tester.tap(find.text(currentAppLocalizations.certificate));
    await tester.pumpAndSettle();
    expect(find.text(testMitmCertificate.subject), findsOneWidget);

    store.trust = MitmTrust.ready;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();

    expect(find.text(testMitmCertificate.subject), findsOneWidget);
    expect(find.text(currentAppLocalizations.mitmTrustReady), findsNWidgets(2));
    expect(find.text(currentAppLocalizations.installCertificate), findsNothing);
  });

  group('the certificate sheet', () {
    Finder install() => find.text(currentAppLocalizations.installCertificate);

    Finder remove() => find.text(currentAppLocalizations.removeCertificate);

    Color? statusColor(WidgetTester tester, String status) =>
        tester.widget<Text>(find.text(status)).style?.color;

    ColorScheme colors(WidgetTester tester) =>
        tester.element(find.text(testMitmCertificate.subject)).colorScheme;

    Future<void> removeFromSheet(WidgetTester tester) async {
      await tester.tap(remove());
      await tester.pumpAndSettle();
      await tester.tap(button(currentAppLocalizations.removeCertificate));
      await tester.pumpAndSettle();
    }

    caWidgets('refreshes trust after a partial installation fails', (
      tester,
    ) async {
      final store = FakeMitmTrustStore(
        MitmTrust.notInstalled,
        installTrust: MitmTrust.untrusted,
        installError: const MessageException('certutil missing'),
      );
      await harness.pumpView(
        tester,
        certificate: testMitmCertificate,
        store: store,
      );

      await tester.tap(install());
      await tester.pumpAndSettle();

      expect(store.installed, [testMitmCertificate]);
      expect(find.text('certutil missing'), findsOneWidget);
      expect(
        find.text(currentAppLocalizations.mitmTrustUntrusted),
        findsOneWidget,
      );
      expect(caMaker.trusted, isNull);
    });

    caWidgets('installs where FlClash has a trust store', (tester) async {
      final store = FakeMitmTrustStore(MitmTrust.notInstalled);
      await harness.pumpView(
        tester,
        certificate: testMitmCertificate,
        store: store,
      );
      expect(
        tester
            .element(find.text(currentAppLocalizations.status))
            .getInheritedWidgetOfExactType<ItemPositionProvider>()
            ?.position,
        ItemPosition.startAndEnd,
      );
      expect(
        statusColor(tester, currentAppLocalizations.mitmTrustNotInstalled),
        colors(tester).warning,
      );
      expect(caMaker.trusted, isNull);

      await tester.tap(install());
      await tester.pumpAndSettle();

      expect(store.installed, [testMitmCertificate]);
      expect(find.text(currentAppLocalizations.mitmTrustReady), findsOneWidget);
      expect(
        statusColor(tester, currentAppLocalizations.mitmTrustReady),
        colors(tester).onSurfaceVariant,
      );
      expect(caMaker.trusted, testMitmCertificate.fingerprint);
      expect(install(), findsNothing);
    });

    caWidgets('trusts a certificate the store holds untrusted', (tester) async {
      final store = FakeMitmTrustStore(MitmTrust.untrusted);
      await harness.pumpView(
        tester,
        certificate: testMitmCertificate,
        store: store,
      );

      await tester.tap(install());
      await tester.pumpAndSettle();

      expect(store.installed, [testMitmCertificate]);
    });

    caWidgets('offers no installing or removal in a Developer build', (
      tester,
    ) async {
      await harness.pumpView(
        tester,
        certificate: testMitmCertificate,
        store: FakeMitmTrustStore(MitmTrust.ready),
        developerBuild: true,
      );

      expect(install(), findsNothing);
      expect(remove(), findsNothing);
      expect(
        find.text(currentAppLocalizations.exportCertificate),
        findsOneWidget,
      );
    });

    caWidgets('shows what the certificate is', (tester) async {
      await harness.pumpView(
        tester,
        certificate: testMitmCertificate,
        store: FakeMitmTrustStore(MitmTrust.ready),
      );

      expect(install(), findsNothing);
      expect(
        find.text(currentAppLocalizations.validUntil('2036-10-22')),
        findsOneWidget,
      );
      expect(find.text(testMitmCertificate.fingerprint), findsOneWidget);
    });

    caWidgets('asks before removing a trusted certificate', (tester) async {
      final store = FakeMitmTrustStore(MitmTrust.ready);
      await harness.pumpView(
        tester,
        certificate: testMitmCertificate,
        store: store,
      );

      await tester.tap(remove());
      await tester.pumpAndSettle();

      expect(
        tester.widget<AlertDialog>(find.byType(AlertDialog)).destructive,
        isTrue,
      );
      await tester.tap(button(currentAppLocalizations.cancel));
      await tester.pumpAndSettle();
      expect(store.removed, isEmpty);
    });

    caWidgets('offers no removal while the trust is unknown', (tester) async {
      await harness.pumpView(
        tester,
        certificate: testMitmCertificate,
        store: FakeMitmTrustStore(MitmTrust.notGenerated),
      );

      expect(remove(), findsNothing);
    });

    caWidgets('removing takes it out of the store and keeps the CA', (
      tester,
    ) async {
      final store = FakeMitmTrustStore(MitmTrust.ready);
      await harness.pumpView(
        tester,
        certificate: testMitmCertificate,
        store: store,
      );

      await removeFromSheet(tester);

      expect(store.removed, [testMitmCertificate]);
      expect(
        find.text(currentAppLocalizations.mitmTrustNotInstalled),
        findsOneWidget,
      );
      expect(
        find.text(currentAppLocalizations.removeCertificateSuccess),
        findsOneWidget,
      );
      expect(caMaker.trusted, isNull);
      expect(caMaker.asked, 0);

      await tester.tap(install());
      await tester.pumpAndSettle();
      expect(store.installed, [testMitmCertificate]);
    });

    caWidgets('a cancelled system prompt leaves the certificate trusted', (
      tester,
    ) async {
      final store = FakeMitmTrustStore(
        MitmTrust.ready,
        removeOutcome: MitmRemoveOutcome.failed,
      );
      await harness.pumpView(
        tester,
        certificate: testMitmCertificate,
        store: store,
      );

      await removeFromSheet(tester);

      expect(
        find.text(currentAppLocalizations.mitmSystemStoreRemoveFailed),
        findsOneWidget,
      );
      expect(find.text(currentAppLocalizations.mitmTrustReady), findsOneWidget);
      expect(caMaker.trusted, testMitmCertificate.fingerprint);
    });

    caWidgets('sends a user certificate to the system settings', (
      tester,
    ) async {
      final store = FakeMitmTrustStore(
        MitmTrust.ready,
        removeOutcome: MitmRemoveOutcome.userStore,
      );
      await harness.pumpView(
        tester,
        certificate: testMitmCertificate,
        store: store,
        view: const MitmCertificateSheet(isAndroid: true),
      );

      await removeFromSheet(tester);

      expect(
        find.text(currentAppLocalizations.mitmRemoveInSettings),
        findsOneWidget,
      );
      expect(
        find.text(
          currentAppLocalizations.mitmRemoveUserCertificateTip(
            testMitmCertificate.subject,
          ),
        ),
        findsOneWidget,
      );
      expect(button(currentAppLocalizations.cancel), findsOneWidget);
      expect(button(currentAppLocalizations.openSettings), findsOneWidget);
      expect(find.text(currentAppLocalizations.mitmTrustReady), findsOneWidget);
    });

    caWidgets('says a system certificate needs root to be removed', (
      tester,
    ) async {
      final store = FakeMitmTrustStore(
        MitmTrust.ready,
        removeOutcome: MitmRemoveOutcome.needsRoot,
      );
      await harness.pumpView(
        tester,
        certificate: testMitmCertificate,
        store: store,
        view: const MitmCertificateSheet(isAndroid: true),
      );

      await removeFromSheet(tester);

      expect(
        find.text(currentAppLocalizations.mitmCannotRemove),
        findsOneWidget,
      );
      expect(
        find.text(currentAppLocalizations.mitmRemoveSystemCertificateTip),
        findsOneWidget,
      );
      expect(button(currentAppLocalizations.openSettings), findsNothing);
      expect(find.text(currentAppLocalizations.mitmTrustReady), findsOneWidget);
    });
  });

  caWidgets('a trusted certificate is decrypted with', (tester) async {
    await harness.pumpView(
      tester,
      certificate: testMitmCertificate,
      store: FakeMitmTrustStore(MitmTrust.ready),
    );

    expect(caMaker.trusted, testMitmCertificate.fingerprint);
  });

  caWidgets('regenerating swaps the trusted certificate', (tester) async {
    final store = FakeMitmTrustStore(MitmTrust.ready);
    await harness.pumpView(
      tester,
      certificate: testMitmCertificate,
      store: store,
    );
    caMaker.make = () => renewedMitmCertificate;

    await tester.tap(find.text(currentAppLocalizations.regenerateCertificate));
    await tester.pumpAndSettle();
    await tester.tap(button(currentAppLocalizations.confirm));
    await tester.pumpAndSettle();

    expect(store.removed, [testMitmCertificate]);
    expect(store.installed, [renewedMitmCertificate]);
    expect(find.text(renewedMitmCertificate.subject), findsOneWidget);
    expect(caMaker.trusted, renewedMitmCertificate.fingerprint);
  });

  caWidgets('refreshes at once share one check', (tester) async {
    final store = FakeMitmTrustStore(MitmTrust.ready);
    await harness.pumpView(
      tester,
      certificate: testMitmCertificate,
      store: store,
    );
    final before = store.checks;

    final trust = harness.container.read(mitmTrustStateProvider.notifier);
    await Future.wait([trust.refresh(), trust.refresh()]);

    expect(store.checks, before + 1);
  });

  caWidgets('regenerating in a Developer build leaves the trust store alone', (
    tester,
  ) async {
    final store = FakeMitmTrustStore(MitmTrust.ready);
    await harness.pumpView(
      tester,
      certificate: testMitmCertificate,
      store: store,
      developerBuild: true,
    );
    caMaker.make = () => renewedMitmCertificate;

    await tester.tap(find.text(currentAppLocalizations.regenerateCertificate));
    await tester.pumpAndSettle();
    await tester.tap(button(currentAppLocalizations.confirm));
    await tester.pumpAndSettle();

    expect(store.removed, isEmpty);
    expect(store.installed, isEmpty);
    expect(
      find.text(
        currentAppLocalizations.mitmOldCertificateLeftTip(
          testMitmCertificate.subject,
        ),
      ),
      findsOneWidget,
    );
  });
}
