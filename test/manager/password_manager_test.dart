import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/manager/password_manager.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host.dart';
import '../helpers/test_app.dart';

void main() {
  hostWidgets('asks for its own client, until the host takes it back', (
    tester,
  ) async {
    final run = widgetStore.run;
    final answers = <JsonMap>[];
    run.answers['run.password'] = answers.add;
    final own = host.client.session!.client;
    await tester.pumpWidget(
      const TestApp(
        wrapInProviderScope: true,
        child: PasswordManager(child: SizedBox()),
      ),
    );

    run.askPassword(PasswordRequest(number: 1, client: own + 1));
    await tester.pumpAndSettle();
    expect(find.byType(InputDialog), findsNothing);

    run.askPassword(PasswordRequest(number: 2, client: own));
    await tester.pumpAndSettle();
    expect(find.byType(InputDialog), findsOneWidget);
    run.askPassword(null);
    await tester.pumpAndSettle();
    expect(find.byType(InputDialog), findsNothing);
    expect(answers, isEmpty);

    run.askPassword(PasswordRequest(number: 3, client: own));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'secret');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();
    expect(answers, [
      {'number': 3, 'password': 'secret'},
    ]);
  });
}
