import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/connection/connection_condition_form.dart';
import 'package:fl_clash/features/connection/connection_conditions.dart';
import 'package:fl_clash/features/connection/connection_filters.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

TrackerInfo _connection(int id, DecryptionOutcome? outcome) => TrackerInfo(
  id: id,
  start: DateTime.utc(2026),
  metadata: Metadata(
    network: 'tcp',
    host: 'example.com',
    decryption: outcome == null ? null : ConnectionDecryption(outcome: outcome),
  ),
  chains: const ['Proxy'],
  rule: 'MATCH',
  rulePayload: '',
);

Finder _inDialog(String text) =>
    find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

void main() {
  Future<BuildContext> pumpBlock(
    WidgetTester tester,
    ConnectionFilterController controller, {
    String language = 'en',
  }) async {
    tester.view.physicalSize = const Size(600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() => loadAppLocalizations(const Locale('en')));
    late BuildContext context;
    await tester.pumpWidget(
      TestApp(
        locale: Locale(language),
        child: Builder(
          builder: (inner) {
            context = inner;
            return ListenableBuilder(
              listenable: controller,
              builder: (_, _) => ConditionBlock.showsFor(controller)
                  ? ConditionBlock(controller: controller)
                  : const SizedBox.shrink(),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return context;
  }

  Future<void> tapInDialog(WidgetTester tester, String text) async {
    await tester.tap(_inDialog(text));
    await tester.pumpAndSettle();
  }

  Future<void> openDialog(
    WidgetTester tester,
    BuildContext context,
    ConnectionFilterController controller, {
    Object? editing,
  }) async {
    unawaited(
      showConditionDialog<TrackerInfo>(
        context,
        controller: controller,
        editing: editing,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a decryption result picked from the list leaves out the others '
      'whose names hold it', (tester) async {
    final controller = connectionFilters();
    addTearDown(controller.dispose);
    final connections = [
      _connection(1, DecryptionOutcome.decrypted),
      _connection(2, DecryptionOutcome.relayed),
      _connection(3, DecryptionOutcome.relayed),
      _connection(4, DecryptionOutcome.failed),
      _connection(5, null),
    ];
    controller.offer(connections);
    final context = await pumpBlock(tester, controller);

    for (final (value, excludes, shown) in [
      ('Decrypted', false, [1]),
      ('Not decrypted', false, [2, 3]),
      ('Decryption failed', false, [4]),
      ('Decrypted', true, [2, 3, 4, 5]),
    ]) {
      await openDialog(tester, context, controller);
      await tapInDialog(tester, 'Decryption');
      if (excludes) {
        await tapInDialog(tester, 'Excludes');
      }
      await tapInDialog(tester, value);
      expect(_inDialog('Connections shown: ${shown.length}'), findsOneWidget);
      await tapInDialog(tester, 'Add');

      expect(
        [for (final tracker in controller.apply(connections)) tracker.id],
        shown,
        reason: '$value, excludes: $excludes',
      );
      controller.restore(const RecordFilterProps());
    }
  });

  testWidgets('a decryption result picked from the list holds in another '
      'language once saved, and one typed stays the text it was', (
    tester,
  ) async {
    final connections = [
      _connection(1, DecryptionOutcome.decrypted),
      _connection(2, DecryptionOutcome.relayed),
    ];
    for (final (picks, value, shown) in [
      (true, '已解密', [1]),
      (false, 'Decrypted', <int>[]),
    ]) {
      final controller = connectionFilters()..offer(connections);
      addTearDown(controller.dispose);
      final context = await pumpBlock(tester, controller);
      await openDialog(tester, context, controller);
      await tapInDialog(tester, 'Decryption');
      if (picks) {
        await tapInDialog(tester, 'Decrypted');
      } else {
        await tapInDialog(tester, 'Equals');
        await tester.enterText(find.byType(EditableText), 'Decrypted');
        await tester.pumpAndSettle();
      }
      await tapInDialog(tester, 'Add');
      expect(controller.apply(connections).map((tracker) => tracker.id), [1]);

      final restored = connectionFilters()
        ..offer(connections)
        ..restore(
          RecordFilterProps.fromJson(
            jsonDecode(jsonEncode(controller.props)) as Map<String, Object?>,
          ),
        );
      addTearDown(restored.dispose);
      await pumpBlock(tester, restored, language: 'zh');

      expect(restored.apply(connections).map((tracker) => tracker.id), shown);
      expect(find.text('等于 $value'), findsOneWidget);
    }
  });

  testWidgets('editing a picked decryption result keeps it as it is until its '
      'text or its match changes', (tester) async {
    final picked = ConnectionCondition(
      ConnectionField.decryption,
      '',
      match: ConditionMatch.equals,
      outcome: DecryptionOutcome.relayed,
    );
    final controller = connectionFilters()..addCondition(picked);
    addTearDown(controller.dispose);
    final context = await pumpBlock(tester, controller);

    await openDialog(tester, context, controller, editing: picked);
    expect(_inDialog('Not decrypted'), findsOneWidget);
    await tapInDialog(tester, 'Save');
    expect(controller.conditions, [picked]);

    await openDialog(tester, context, controller, editing: picked);
    await tapInDialog(tester, 'Not equal');
    await tapInDialog(tester, 'Save');
    final excluding = controller.conditions.single;
    expect(excluding.excludes, isTrue);
    expect(excluding.outcome, DecryptionOutcome.relayed);

    await openDialog(tester, context, controller, editing: excluding);
    await tapInDialog(tester, 'Contains');
    await tapInDialog(tester, 'Save');
    expect(controller.conditions, [
      ConnectionCondition(ConnectionField.decryption, 'Not decrypted'),
    ]);
  });
}
