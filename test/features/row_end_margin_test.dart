import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/features/ip_quality/ip_quality.dart';
import 'package:fl_clash/host/web_dav.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/web_dav/backup_row.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/shown_quality.dart';
import '../helpers/test_app.dart';

void main() {
  const iPhone = Size(402, 874);
  const ip = '203.0.113.9';

  // Measured within the row, which a floating sheet scales with its content.
  double drawnMarginOf(WidgetTester tester, Finder control) {
    final row = tester.renderObject<RenderBox>(
      find.ancestor(of: control, matching: find.byType(DecorationListItem)),
    );
    final box = tester.renderObject<RenderBox>(control);
    final right = box
        .localToGlobal(Offset(box.size.width, 0), ancestor: row)
        .dx;
    return row.size.width - right + Switch.edgeInset;
  }

  testWidgets('the switch of a form row and of a rule stand 20 from the edge '
      'on a 402 wide iPhone', (tester) async {
    await tester.pumpWidget(
      TestApp(
        overrides: [testViewSize(tester, iPhone)],
        child: Surface(
          child: ListView(
            children: [
              SwitchFormRow(title: 'form', value: true, onChanged: (_) {}),
              RuleItem(
                rule: const Rule(
                  ruleAction: RuleAction.DOMAIN,
                  content: 'example.com',
                  ruleTarget: 'DIRECT',
                ),
                toggle: (value: true, onChanged: (_) {}),
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byType(Switch), findsNWidgets(2));
    for (var index = 0; index < 2; index++) {
      expect(drawnMarginOf(tester, find.byType(Switch).at(index)), 20);
    }
  });

  testWidgets('the Hide IP switch stands 20 from the edge on a 402 wide '
      'iPhone', (tester) async {
    await tester.pumpWidget(
      TestApp(
        overrides: [
          testViewSize(tester, iPhone),
          ipQualityProvider(ip).overrideWith(() => ShownQuality(failedQuality)),
        ],
        child: Builder(
          builder: (context) => FilledButton(
            onPressed: () => showIpQualitySheet(context, ip: ip),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final hideIp = find.byType(Switch);
    await tester.scrollUntilVisible(
      hideIp,
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();

    expect(drawnMarginOf(tester, hideIp), 20);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('the size of a backup stays in place while backups are picked', (
    tester,
  ) async {
    final overrides = [testViewSize(tester, iPhone)];
    for (final isSelected in [null, false, true]) {
      await tester.pumpWidget(
        TestApp(
          overrides: overrides,
          child: Surface(
            child: ListView(
              children: [
                BackupRow(
                  file: const BackupFile(name: 'backup.zip', size: 2048),
                  isSelected: isSelected,
                ),
              ],
            ),
          ),
        ),
      );
      final row = tester.getRect(find.byType(DecorationListItem));
      final size = tester.getRect(find.text(2048.traffic.show));
      expect(row.right - size.right, 20);
    }
  });
}
