import 'dart:io';

import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestState store;
  late ProviderContainer container;

  setUp(() async {
    final home = Directory.systemTemp.createTempSync('page_colors');
    addTearDown(() => home.deleteSync(recursive: true));
    await useAppPaths(home);
    store = await useTestHost();
    container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(themeActionProvider.notifier).keepPageColors();
  });

  Future<Object?> stored() async {
    await container.pump();
    await host.flushSettings();
    final theme = store.storedConfig['themeProps'] as Map;
    return (theme['pageLight'], theme['pageDark']);
  }

  int page(Brightness brightness) => SurfaceLevel.page
      .colorOf(container.read(genColorSchemeProvider(brightness)))
      .toARGB32();

  void change(ThemeProps Function(ThemeProps) by) =>
      container.read(themeSettingProvider.notifier).update(by);

  test('what the host keeps is the page of each theme there is', () async {
    final seen = <Object?>{};
    Future<void> check() async {
      final kept = await stored();
      expect(kept, (page(Brightness.light), page(Brightness.dark)));
      expect(seen.add(kept), isTrue, reason: 'the change shows on the page');
    }

    await check();
    change((theme) => theme.copyWith(primaryColor: 0xFF1565C0));
    await check();
    change((theme) => theme.copyWith(colorStyle: ColorStyle.tinted));
    await check();
    change((theme) => theme.copyWith(pureBlack: true));
    await check();
    expect(page(Brightness.dark), 0xFF000000);
    change((theme) => theme.copyWith(primaryColor: null, pureBlack: false));
    container
        .read(dynamicColorProvider.notifier)
        .seed(accentColor: const Color(0xFF00897B));
    await check();
  });

  test('colors that stay are not written again', () async {
    final kept = await stored();
    int edits() =>
        store.channel.calls.where((it) => it.$1 == 'settings.edit').length;
    final before = edits();

    container.read(themeActionProvider.notifier).keepPageColors();
    container.invalidate(pageColorsProvider);
    expect(await stored(), kept);
    expect(edits(), before);

    change((theme) => theme.copyWith(themeMode: ThemeMode.dark));
    expect(await stored(), kept);
    expect(edits(), before + 1, reason: 'the mode alone');
  });
}
