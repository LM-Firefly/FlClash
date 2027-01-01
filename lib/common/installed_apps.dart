import 'dart:convert';
import 'dart:isolate';

import 'package:fl_clash/models/models.dart';
import 'package:system/system.dart';

Future<List<Package>> readInstalledApps(InstalledAppsApi apps) async {
  final text = await apps.all();
  return Isolate.run(() => _packagesOf(text));
}

Future<List<String>> readChineseApps(InstalledAppsApi apps) async {
  final text = await apps.chinese();
  return Isolate.run(() => (json.decode(text) as List).cast<String>());
}

List<Package> _packagesOf(String text) => {
  for (final app in json.decode(text) as List) Package.fromJson(app),
}.toList();
