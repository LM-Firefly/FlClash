import 'package:fl_clash/common/preferences.dart';
import 'package:flutter_test/flutter_test.dart' show addTearDown;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

/// Backs [preferences] with a fresh in-memory store holding [values].
Future<void> mockPreferences([Map<String, Object> values = const {}]) {
  SharedPreferences.setMockInitialValues(values);
  return preferences.rebind();
}

class UnreadableStore extends InMemorySharedPreferencesStore {
  bool clears = true;
  bool isCleared = false;

  UnreadableStore() : super.empty();

  @override
  Future<Map<String, Object>> getAll() => throw const FormatException();

  @override
  Future<bool> clear() async => isCleared = clears;
}

/// Backs [preferences] with a store that cannot be read until the test ends.
Future<UnreadableStore> mockUnreadablePreferences() async {
  final store = UnreadableStore();
  SharedPreferences.resetStatic();
  SharedPreferencesStorePlatform.instance = store;
  await preferences.rebind();
  addTearDown(mockPreferences);
  return store;
}
