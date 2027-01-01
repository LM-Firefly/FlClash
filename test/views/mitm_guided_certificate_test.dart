import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/mitm_trust_guided.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/views/config/mitm.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/mitm_fakes.dart';

class _GuidedStore extends FakeMitmTrustStore implements GuidedMitmTrustStore {
  _GuidedStore(super.trust, {this.opensPage = false, this.followsUp = false})
    : super(removeOutcome: MitmRemoveOutcome.userStore);

  final bool opensPage;
  final bool followsUp;
  var opened = 0;

  @override
  String remainingSteps(
    AppLocalizations appLocalizations,
    MitmCertificate ca,
  ) => 'left ${ca.subject}';

  @override
  ({String message, Future<void> Function() openSettings})? followUp(
    AppLocalizations appLocalizations,
    MitmCertificate ca,
  ) => followsUp
      ? (message: 'next ${ca.subject}', openSettings: () async => opened++)
      : null;

  @override
  String untrustedLabel(AppLocalizations appLocalizations) => 'not yet';

  @override
  Future<MitmInstallOutcome> install(MitmCertificate ca) async {
    installed.add(ca);
    return MitmInstallOutcome.prompted;
  }

  @override
  String installSteps(AppLocalizations appLocalizations, MitmCertificate ca) =>
      'install ${ca.subject}';

  @override
  String removeSteps(AppLocalizations appLocalizations, MitmCertificate ca) =>
      'remove ${ca.subject}';

  @override
  Future<void> Function()? openRemovePage(MitmCertificate ca) =>
      opensPage ? () async => opened++ : null;
}

void main() {
  final harness = MitmViewHarness();
  final install = 'install ${testMitmCertificate.subject}';
  final remove = 'remove ${testMitmCertificate.subject}';
  final left = 'left ${testMitmCertificate.subject}';
  final next = 'next ${testMitmCertificate.subject}';

  Finder button(String label) => find.widgetWithText(TextButton, label);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  caWidgets('the steps are read before the app is left', (tester) async {
    final store = _GuidedStore(MitmTrust.untrusted);
    await harness.pumpView(
      tester,
      certificate: testMitmCertificate,
      store: store,
    );
    expect(find.text(left), findsOneWidget);
    expect(find.text(install), findsNothing);
    expect(find.text('not yet'), findsOneWidget);

    final item = find.text(currentAppLocalizations.installCertificate);
    await tap(tester, item);
    expect(find.text(install), findsOneWidget);
    await tap(tester, button(currentAppLocalizations.cancel));
    expect(store.installed, isEmpty);

    await tap(tester, item);
    await tap(tester, button(currentAppLocalizations.installCertificate));
    expect(store.installed, [testMitmCertificate]);
    expect(find.text(next), findsNothing);
  });

  caWidgets('the rest follows once the certificate is handed over', (
    tester,
  ) async {
    final store = _GuidedStore(MitmTrust.untrusted, followsUp: true);
    await harness.pumpView(
      tester,
      certificate: testMitmCertificate,
      store: store,
    );
    await tap(tester, find.text(currentAppLocalizations.installCertificate));
    await tap(tester, button(currentAppLocalizations.installCertificate));

    expect(find.text(next), findsOneWidget);
    await tap(tester, button(currentAppLocalizations.openSettings));
    expect(store.opened, 1);
  });

  caWidgets('coming back to a trusted certificate says so', (tester) async {
    final store = _GuidedStore(MitmTrust.untrusted);
    await harness.pumpView(
      tester,
      certificate: testMitmCertificate,
      store: store,
    );
    final success = find.text(
      currentAppLocalizations.installCertificateSuccess,
    );

    Future<void> comeBack() async {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
    }

    await comeBack();
    expect(success, findsNothing);
    expect(find.text(left), findsOneWidget);

    store.trust = MitmTrust.ready;
    await comeBack();
    expect(success, findsOneWidget);
    expect(find.text(left), findsNothing);
  });

  caWidgets('a trusted certificate needs no steps', (tester) async {
    await harness.pumpView(
      tester,
      certificate: testMitmCertificate,
      store: _GuidedStore(MitmTrust.ready),
    );
    expect(find.text(left), findsNothing);
  });

  for (final opensPage in [false, true]) {
    caWidgets('removing tells how'
        '${opensPage ? ' and opens the page' : ''}', (tester) async {
      final store = _GuidedStore(MitmTrust.ready, opensPage: opensPage);
      await harness.pumpView(
        tester,
        certificate: testMitmCertificate,
        store: store,
      );
      await tap(tester, find.text(currentAppLocalizations.removeCertificate));
      await tap(tester, button(currentAppLocalizations.removeCertificate));

      expect(find.text(remove), findsOneWidget);
      final open = button(currentAppLocalizations.openSettings);
      expect(open, opensPage ? findsOneWidget : findsNothing);
      if (opensPage) {
        await tap(tester, open);
        expect(store.opened, 1);
      }
    });
  }

  caWidgets('a VPN left with the old certificate asks for a restart', (
    tester,
  ) async {
    await harness.pumpView(
      tester,
      certificate: testMitmCertificate,
      view: const MitmSection(),
    );
    final notice = find.text(currentAppLocalizations.mitmRunStaleTip);
    expect(notice, findsNothing);

    harness.container.read(mitmRunStaleProvider.notifier).value = true;
    await tester.pumpAndSettle();
    expect(notice, findsOneWidget);

    await tap(tester, notice);
    expect(notice, findsNWidgets(2));
  });
}
