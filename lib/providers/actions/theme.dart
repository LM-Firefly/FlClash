part of '../action.dart';

@Riverpod(keepAlive: true)
class ThemeAction extends _$ThemeAction {
  @override
  void build() {}

  void updateBrightness() {
    runAfterFrame(() {
      ref.read(systemBrightnessProvider.notifier).value =
          WidgetsBinding.instance.platformDispatcher.platformBrightness;
    });
  }

  /// Read by `plugins/bridge/rust/src/blank/opening.rs`.
  void keepPageColors() => ref.listen(pageColorsProvider, (_, page) {
    ref
        .read(themeSettingProvider.notifier)
        .update(
          (theme) => theme.copyWith(pageLight: page.light, pageDark: page.dark),
        );
  }, fireImmediately: true);

  void updateViewSize(Size size) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(viewSizeProvider.notifier).value = size;
    });
  }
}
