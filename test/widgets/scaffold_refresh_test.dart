import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

class _Page extends StatefulWidget {
  const _Page();

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  var refreshes = 0;
  var refreshing = false;
  var loading = false;

  void set({bool? refreshing, bool? loading}) => setState(() {
    this.refreshing = refreshing ?? this.refreshing;
    this.loading = loading ?? this.loading;
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      title: 'Page',
      isLoading: loading,
      refresh: ScaffoldRefresh(
        onRefresh: () => refreshes++,
        refreshing: refreshing,
        label: 'Update',
      ),
      body: ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        children: const [SizedBox(height: 60, child: Text('row'))],
      ),
    );
  }
}

const _phone = Size(390, 800);
const _wide = Size(1400, 900);

late ProviderContainer _container;

void _resize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  _container.read(viewSizeProvider.notifier).value = size;
}

Future<_PageState> _pump(WidgetTester tester, {required bool phone}) async {
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  _container = ProviderContainer();
  addTearDown(_container.dispose);
  _resize(tester, phone ? _phone : _wide);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: _container,
      child: const TestApp(child: _Page()),
    ),
  );
  await tester.pump();
  return tester.state<_PageState>(find.byType(_Page));
}

bool _barLoading(WidgetTester tester) =>
    tester.widget<LoadingBar>(find.byType(LoadingBar)).active;

final _pullIndicator = find.descendant(
  of: find.byType(PullRefresh),
  matching: find.byType(ActivityIndicator),
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  testWidgets('a phone shows a refresh in the pull\'s gap, never the bar, and '
      'keeps the bar for the page\'s other loading', (tester) async {
    final page = await _pump(tester, phone: true);
    expect(find.byTooltip('Update'), findsNothing);
    expect(tester.widget<PullRefresh>(find.byType(PullRefresh)).enabled, true);

    page.set(refreshing: true);
    await _settle(tester);
    expect(_pullIndicator, findsOneWidget);
    expect(_barLoading(tester), false);

    page.set(refreshing: false, loading: true);
    await _settle(tester);
    expect(_pullIndicator, findsNothing);
    expect(_barLoading(tester), true);
  });

  testWidgets('a wide window refreshes from a bar button and shows it in the '
      'bar\'s line', (tester) async {
    final page = await _pump(tester, phone: false);
    expect(tester.widget<PullRefresh>(find.byType(PullRefresh)).enabled, false);

    await tester.tap(find.byTooltip('Update'));
    await tester.pump();
    expect(page.refreshes, 1);

    page.set(refreshing: true);
    await _settle(tester);
    expect(_pullIndicator, findsNothing);
    expect(_barLoading(tester), true);

    page.set(refreshing: false);
    await _settle(tester);
    expect(_barLoading(tester), false);
  });

  testWidgets('a window crossing to a phone moves a refresh under way from '
      'the bar to the pull', (tester) async {
    final page = await _pump(tester, phone: false);
    page.set(refreshing: true);
    await _settle(tester);
    expect(_barLoading(tester), true);

    _resize(tester, _phone);
    await _settle(tester);
    expect(_barLoading(tester), false);
    expect(find.text('row'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
