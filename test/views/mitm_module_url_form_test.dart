import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/mitm_module_url_form.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/popup.dart';

import '../helpers/test_app.dart';

void main() {
  testWidgets('a refused link stays to be tried with another User-Agent', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    globalState.container = container;
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(400, 800));
    late BuildContext home;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Builder(
            builder: (context) {
              home = context;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    final l10n = home.appLocalizations;
    const url = 'https://example.com/new.sgmodule';
    final sent = <(String, String)>[];
    final refused = Completer<void>();
    unawaited(
      showMitmModuleUrlForm(
        home,
        title: l10n.importUrl,
        accepts: (url) => url.isUrl,
        save: (url, userAgent) async {
          sent.add((url, userAgent));
          if (sent.length == 1) {
            await refused.future;
            throw const MessageException('refused');
          }
        },
      ),
    );
    await tester.pumpAndSettle();
    Future<void> submit() {
      final byTooltip = find.byTooltip(l10n.submit);
      return tester.tap(
        byTooltip.evaluate().isEmpty ? find.text(l10n.submit) : byTooltip,
      );
    }

    await tester.enterText(find.byType(EditableText), url);
    await submit();
    await tester.pump();
    await tester.tap(find.text(l10n.userAgent));
    await tester.tap(find.text(l10n.defaultText));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Surge'), findsNothing);
    refused.complete();
    await tester.pumpAndSettle();
    expect(find.text('refused'), findsOneWidget);
    expect(find.text(url), findsOneWidget);

    expect(
      find.descendant(
        of: find.byType(PopupAnchor),
        matching: find.text(l10n.userAgent),
      ),
      findsNothing,
    );
    await tester.tap(find.text(l10n.userAgent));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Surge'));
    await tester.pumpAndSettle();
    await submit();
    await tester.pumpAndSettle();

    expect(sent, [(url, ''), (url, 'surge')]);
    expect(find.text(l10n.userAgent), findsNothing);
  });
}
