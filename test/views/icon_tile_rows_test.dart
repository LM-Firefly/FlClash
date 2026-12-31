import 'package:fl_clash/features/connection/dns_queries.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/about.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';

void main() {
  void expectRoomAround(WidgetTester tester, Finder row, double room) {
    final tile = find.descendant(
      of: row,
      matching: find.byWidgetPredicate(
        (widget) => widget is SizedBox && widget.width == 40,
      ),
    );
    final outer = tester.getRect(row);
    final inner = tester.getRect(tile.first);
    expect(inner.top - outer.top, room);
    expect(outer.bottom - inner.bottom, room);
  }

  testWidgets('the update rows keep room around their icon tiles', (
    tester,
  ) async {
    globalState.packageInfo = PackageInfo(
      appName: 'FlClash',
      packageName: 'com.follow.clash',
      version: '1.2.3',
      buildNumber: '1',
    );
    await tester.pumpWidget(
      const TestApp(wrapInProviderScope: true, child: AboutView()),
    );

    final rows = find.byType(ListRow);
    expectRoomAround(tester, rows.at(0), 11);
    expectRoomAround(tester, rows.at(1), 11);
  });

  testWidgets('a DNS query without an answer keeps room around its type', (
    tester,
  ) async {
    await tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        child: HostScaffold(
          body: ListView(
            children: [
              DnsQueryRow(
                dnsQuery: DnsQuery(
                  domain: 'a.test',
                  type: 'A',
                  time: DateTime(0),
                ),
                onPressed: () {},
              ),
            ],
          ),
        ),
      ),
    );

    expectRoomAround(tester, find.byType(ListRow), 10);
  });
}
