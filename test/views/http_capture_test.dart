import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/connection/http_capture.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

void main() {
  testWidgets('the limit menu lists a limit of its own among the options', (
    tester,
  ) async {
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        child: TestApp(
          child: Consumer(
            builder: (context, widgetRef, _) {
              ref = widgetRef;
              ref.watch(patchClashConfigProvider);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    List<PopupMenuItem> items() =>
        captureLimitItems(ref, currentAppLocalizations);

    ref
        .read(patchClashConfigProvider.notifier)
        .update(
          (state) =>
              state.copyWith(mitm: state.mitm.copyWith(captureEntries: 3000)),
        );
    expect(items().first.section?.title, 'Maximum records');
    expect(items().map((item) => item.label), [
      '500',
      '1000',
      '2000',
      '3000',
      '5000',
      '10000',
      '20000',
    ]);
    expect(items().singleWhere((item) => item.checked!).label, '3000');

    items().last.onPressed!();
    expect(ref.read(patchClashConfigProvider).mitm.captureLimit, 20000);
    await tester.pump();
  });
}
