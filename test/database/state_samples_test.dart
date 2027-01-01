import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqlite3/sqlite3.dart';

import '../drift/database.dart' as fl;
import '../helpers/app_paths.dart';
import 'state_commands.dart' show expectStateSample, rowsIn, seededDatabase;

/// The databases `services/host` is tested against and what this code makes of
/// them. With `UPDATE_STATE_SAMPLES=1` it writes the expected results.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final samples = join('services', 'host', 'tests');
  final update = Platform.environment['UPDATE_STATE_SAMPLES'] == '1';

  setUp(() async {
    final home = await Directory.systemTemp.createTemp('state_samples');
    addTearDown(() => home.delete(recursive: true));
    await useAppPaths(home);
  });

  Future<(Database, fl.Database)> open(String? sample) async {
    final raw = sqlite3.openInMemory();
    addTearDown(raw.close);
    if (sample != null) {
      raw.execute('PRAGMA foreign_keys = OFF');
      raw.execute(File(join(samples, '$sample.sql')).readAsStringSync());
    }
    final database = fl.Database(
      NativeDatabase.opened(raw, closeUnderlyingOnClose: false),
    );
    addTearDown(database.close);
    await database.customSelect('SELECT 1').get();
    return (raw, database);
  }

  void expectGolden(String name, Object found) {
    final file = File(join(samples, '$name.json'));
    if (update) {
      const encoder = JsonEncoder.withIndent(' ');
      file.writeAsStringSync('${encoder.convert(found)}\n');
    }
    expect(found, json.decode(file.readAsStringSync()));
  }

  test('the names a row may hold', () {
    List<String> names(Iterable<Enum> values) => [
      for (final value in values) value.name,
    ];
    List<String> actions(bool Function(RuleAction) test) =>
        names(RuleAction.values.where(test));
    expectGolden('names', {
      'profile types': names(ProfileType.values),
      'rule actions': names(RuleAction.values),
      'rule actions with commas': actions((action) => action.hasCommaPayload),
      'rule actions with params': actions((action) => action.hasParams),
      'rule actions with rules in them': actions((action) => action.nestsRules),
      'rule actions with quotes': actions((action) => action.quotesPayload),
      'group types': [for (final type in GroupType.values) type.value],
      'rule set behaviors': names(RuleProviderBehavior.values),
      'rule set formats': names(RuleProviderFormat.values),
      'module user agents': mitmModuleUserAgents.keys.toList(),
      'refusing nodes': [
        ...RuleTarget.baseTargetNames.where(RuleTarget.rejects),
        ...RuleTarget.rejectReplies,
      ],
    });
  });

  test('the files an erase leaves', () async {
    final paths = [
      for (final name in const [ASN, MMDB, GEOSITE]) name,
      'FlClash.lock',
      join(await appPath.dataDirPath, 'shared_preferences.json'),
      for (final suffix in const ['', '-shm', '-wal']) 'usage.sqlite$suffix',
    ];
    expectGolden('kept', [for (final path in paths) basename(path)]);
  });

  test('a new database', () async {
    final (raw, _) = await open(null);
    expectGolden('upgrade/new', dumpOf(raw));
  });

  test('the rows the commands start from', () async {
    final raw = sqlite3.openInMemory();
    addTearDown(raw.close);
    final database = await seededDatabase(raw);
    addTearDown(database.close);
    expectStateSample('seed', rowsIn(raw));
  });

  final upgrades = [
    for (final file in Directory(join(samples, 'upgrade')).listSync())
      if (extension(file.path) == '.sql') basenameWithoutExtension(file.path),
  ]..sort();
  for (final name in upgrades) {
    test('the upgrade of $name', () async {
      final (raw, _) = await open('upgrade/$name');
      expectGolden('upgrade/$name', dumpOf(raw));
    });
  }

  for (final (backup, name) in [
    ('upgrade/v0.9.6-pre.3', 'current'),
    ('upgrade/v0.8.99-pre.1', 'older'),
  ]) {
    final result = 'restore/$name-replace';
    test(result, () async {
      final (_, source) = await open(backup);
      final (raw, live) = await open('restore/live');
      await live.restore(
        await source.readSnapshot(includeIconSets: name != 'older'),
        isOverride: true,
      );
      expectGolden(result, dumpOf(raw));
    });
  }
}

Map<String, Object?> dumpOf(Database raw) {
  final entities = raw.select(
    'SELECT type, name, sql FROM sqlite_master WHERE sql IS NOT NULL '
    'ORDER BY type, name',
  );
  return {
    'version': raw.userVersion,
    'schema': {
      for (final row in entities) '${row['type']} ${row['name']}': row['sql'],
    },
    'rows': {
      for (final row in entities)
        if (row['type'] == 'table')
          row['name'] as String: [
            for (final values in raw.select(
              'SELECT * FROM "${row['name']}" ORDER BY 1, 2',
            ))
              {...values},
          ],
    },
  };
}
