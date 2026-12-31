import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/rule.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/views/config/rules.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/scrollbar.dart';
import '../helpers/test_app.dart';
import '../helpers/test_database_providers.dart';
import '../helpers/test_profiles.dart';

const _size = Size(400, 800);

class _SystemAction extends SystemAction {
  @override
  Future<List<Package>> getPackages() async => ref.read(packagesProvider);

  @override
  Future<bool> isInstalledAppsPermissionGranted() async => true;
}

final _packages = [
  for (var i = 0; i < 300; i++)
    Package(
      packageName: 'com.example.app$i',
      label: 'App ${'$i'.padLeft(3, '0')}',
      system: false,
      internet: true,
      lastUpdateTime: 0,
    ),
];

// A catch-all has no content, so its row is a line shorter.
final _rules = [
  for (var i = 0; i < 5000; i++)
    i % 10 == 9
        ? Rule(id: i, ruleAction: RuleAction.MATCH, ruleTarget: 'exit$i')
        : Rule(id: i, content: '$i.example', ruleTarget: 'exit$i'),
];

Future<void> _pump(WidgetTester tester, Widget view, double scale) async {
  tester.view.physicalSize = _size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final container = ProviderContainer(
    overrides: [
      profilesProvider.overrideWith(TestProfiles.new),
      systemActionProvider.overrideWith(_SystemAction.new),
      globalRulesProvider.overrideWith(() => TestGlobalRules(_rules)),
    ],
  );
  addTearDown(container.dispose);
  globalState.container = container;
  container.read(viewSizeProvider.notifier).update((_) => _size);
  container.read(packagesProvider.notifier).value = _packages;
  container.read(vpnSettingProvider.notifier).value = const VpnProps().copyWith(
    accessControlProps: const AccessControlProps(enable: true),
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: TestApp(child: view),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final scale in [1.0, 1.5]) {
    for (final (name, view, row, last) in [
      ('300 apps', const AccessView(), PackageListItem, 'App 299'),
      ('5000 rules', const AddedRulesView(), RuleItem, 'exit4999'),
    ]) {
      testWidgets('the scrollbar drags $name to the last one and back at '
          '${scale}x, building only the rows it stops on', (tester) async {
        await _pump(tester, view, scale);
        final rows = find.byType(row);
        final scrollable = find
            .ancestor(of: rows.first, matching: find.byType(Scrollable))
            .first;
        final position = tester.state<ScrollableState>(scrollable).position;
        final perScreen = _size.height / tester.getSize(rows.first).height + 1;

        var built = 0;
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          if (!builtOnce && element.widget.runtimeType == row) built++;
        };
        addTearDown(() => debugOnRebuildDirtyWidget = null);

        final thumb = await revealScrollbarThumb(
          tester,
          scrollable: scrollable,
        );
        final gesture = await tester.startGesture(
          thumb,
          kind: PointerDeviceKind.mouse,
        );
        const steps = 20;
        final frames = <int>[];
        final offsets = <double>[];
        Future<void> dragBy(double dy) async {
          built = 0;
          await gesture.moveBy(Offset(0, dy));
          await tester.pump();
          frames.add(built);
          offsets.add(position.pixels);
        }

        for (var i = 0; i < steps; i++) {
          await dragBy(_size.height / steps);
        }
        expect(position.pixels, position.maxScrollExtent);
        expect(tester.getRect(rows.last).bottom, lessThan(_size.height));
        expect(
          find.descendant(of: rows.last, matching: find.text(last)),
          findsOneWidget,
        );
        final down = offsets.length;
        for (var i = 0; i < steps; i++) {
          await dragBy(-_size.height / steps);
        }
        expect(position.pixels, 0);
        await gesture.up();
        await tester.pumpAndSettle();
        debugOnRebuildDirtyWidget = null;

        expect(frames, everyElement(lessThanOrEqualTo(1.7 * perScreen)));
        for (var i = 1; i < offsets.length; i++) {
          expect(
            offsets[i],
            i < down
                ? greaterThanOrEqualTo(offsets[i - 1] - 0.01)
                : lessThanOrEqualTo(offsets[i - 1] + 0.01),
          );
        }
        for (final text in tester.renderObjectList<RenderParagraph>(
          find.descendant(of: rows.first, matching: find.byType(RichText)),
        )) {
          expect(text.size.height, text.getMaxIntrinsicHeight(double.infinity));
        }
        final rect = tester.getRect(rows.first);
        for (final text in tester.widgetList<Text>(
          find.descendant(of: rows.first, matching: find.byType(Text)),
        )) {
          final line = tester.getRect(find.byWidget(text));
          expect(line.top, greaterThanOrEqualTo(rect.top));
          expect(line.bottom, lessThanOrEqualTo(rect.bottom));
        }
      });
    }
  }
}
