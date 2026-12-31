import 'dart:io';

import 'package:fl_clash/common/constant.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';

void main() {
  const name = 'usage.sqlite';
  const files = {name, '$name-wal', '$name-shm', '$name-journal'};

  String read(String path) =>
      File(join('android/app/src/main', path)).readAsStringSync();

  Set<String> excluded(String xml, String section) {
    final block = RegExp('<$section>(.*?)</$section>', dotAll: true);
    final scope = block.firstMatch(xml)?.group(1) ?? '';
    return RegExp(
      r'<exclude domain="file" path="([^"]+)"',
    ).allMatches(scope).map((match) => match.group(1)!).toSet();
  }

  test('the traffic statistics stay out of every Android backup', () {
    final manifest = read('AndroidManifest.xml');
    expect(manifest, contains('android:fullBackupContent="@xml/backup_rules"'));
    expect(
      manifest,
      contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
    );

    expect(
      excluded(read('res/xml/backup_rules.xml'), 'full-backup-content'),
      containsAll(files),
    );
    final extraction = read('res/xml/data_extraction_rules.xml');
    expect(excluded(extraction, 'cloud-backup'), containsAll(files));
    expect(excluded(extraction, 'device-transfer'), containsAll(files));
  });

  test('what the smart groups learned stays on the device', () {
    const learned = 'smart.cache';
    final extraction = read('res/xml/data_extraction_rules.xml');
    expect(
      excluded(read('res/xml/backup_rules.xml'), 'full-backup-content'),
      contains(learned),
    );
    expect(excluded(extraction, 'cloud-backup'), contains(learned));
    expect(excluded(extraction, 'device-transfer'), contains(learned));
  });

  test('the geo databases leave the cloud backup its room', () {
    const left = {'GEOIP.dat', 'geoip.metadb', 'GeoIP.dat', 'GeoSite.dat'};
    const geo = {MMDB, GEOSITE, ASN, ...left};
    expect(
      excluded(read('res/xml/backup_rules.xml'), 'full-backup-content'),
      containsAll(geo),
    );
    final extraction = read('res/xml/data_extraction_rules.xml');
    expect(excluded(extraction, 'cloud-backup'), containsAll(geo));
    expect(excluded(extraction, 'device-transfer').intersection(geo), isEmpty);
  });
}
