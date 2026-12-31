import 'dart:async';

import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/mitm_trust.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/list_item.dart';
import 'package:fl_clash/views/config/mitm_certificate.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

void main() {
  final cases = <String, ({MitmTrustCheck? check, String Function() label})>{
    'not generated': (
      check: const MitmTrustCheck.notGenerated(),
      label: () => currentAppLocalizations.mitmTrustNotGenerated,
    ),
    'not installed': (
      check: const MitmTrustCheck.notInstalled(),
      label: () => currentAppLocalizations.mitmTrustNotInstalled,
    ),
    'trusted': (
      check: const MitmTrustCheck.ready('AB:CD'),
      label: () => currentAppLocalizations.mitmTrustReady,
    ),
    'a failed read': (
      check: null,
      label: () => currentAppLocalizations.mitmTrustUnknown,
    ),
  };

  for (final MapEntry(key: name, value: expected) in cases.entries) {
    testWidgets('the certificate row keeps its height until $name shows', (
      tester,
    ) async {
      final read = Completer<MitmTrustCheck>();
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          mitmTrustStateProvider.overrideWithBuild((_, _) => read.future),
        ],
      );
      addTearDown(container.dispose);
      globalState.container = container;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TestApp(
            child: Column(children: [MitmCertificateItem(isAndroid: false)]),
          ),
        ),
      );
      final row = find.byType(ListItem<dynamic>);
      final height = tester.getSize(row).height;
      expect(
        find.text(currentAppLocalizations.mitmTrustNotGenerated),
        findsOneWidget,
      );

      final check = expected.check;
      if (check != null) {
        read.complete(check);
      } else {
        read.completeError(StateError('unread'));
      }
      await tester.pumpAndSettle();

      expect(find.text(expected.label()), findsOneWidget);
      expect(tester.getSize(row).height, height);
    });
  }
}
