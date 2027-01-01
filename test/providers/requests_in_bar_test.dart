import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a phone keeps requests in the bar once capture turns off on the page, '
      'until it is left', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(viewSizeProvider, (_, _) {});
    container.listen(currentPageLabelProvider, (_, _) {});
    container.listen(patchClashConfigProvider, (_, _) {});
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(390, 800));
    void capture(bool on) => container
        .read(patchClashConfigProvider.notifier)
        .update(
          (state) => state.copyWith(
            mitm: state.mitm.copyWith(enable: true, capture: on),
          ),
        );
    void open(PageLabel page) =>
        container.read(currentPageLabelProvider.notifier).value = page;
    final inBar = container.listen(requestsInBarProvider, (_, _) {});

    open(PageLabel.requests);
    expect(inBar.read(), isFalse);
    capture(true);
    expect(inBar.read(), isTrue);
    capture(false);
    expect(inBar.read(), isTrue);
    open(PageLabel.dashboard);
    expect(inBar.read(), isFalse);
    open(PageLabel.requests);
    expect(inBar.read(), isFalse);

    open(PageLabel.dashboard);
    capture(true);
    expect(inBar.read(), isTrue);
    capture(false);
    expect(inBar.read(), isFalse);
  });
}
