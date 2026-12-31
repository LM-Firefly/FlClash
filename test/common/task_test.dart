import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

void main() {
  test('structured data is encoded as YAML', () async {
    expect(await encodeYamlTask({'enabled': true}), contains('enabled: true'));
  });

  test('a proxy name holding control characters stays readable YAML', () {
    const name = 'HK \x1b[31m\x00\x7f\r ';
    final encoded = writeYaml({
      'proxies': [
        {'name': name},
      ],
      'proxy-groups': [
        {
          'name': 'G',
          'proxies': [name],
        },
      ],
    });

    expect(encoded, isNot(contains('\x1b')));
    final config = loadYaml(encoded) as YamlMap;
    expect(config['proxies'].first['name'], name);
    expect(config['proxy-groups'].first['proxies'], [name]);
  });

  test('lastMatchTarget reads the last MATCH rule that names a target', () {
    expect(
      lastMatchTarget(['MATCH,A', 'DOMAIN,x.test,B', 'match,C', 'MATCH,']),
      'C',
    );
    expect(lastMatchTarget(['DOMAIN,x.test,B']), isNull);
  });

  test('log and list tasks produce stable mapped output', () async {
    final logs = [
      Log(
        logLevel: LogLevel.info,
        payload: 'first',
        dateTime: DateTime(2026, 7, 26, 10),
      ),
      Log(
        logLevel: LogLevel.error,
        payload: 'second',
        dateTime: DateTime(2026, 7, 26, 10, 0, 1),
      ),
    ];

    final encoded = await encodeLogsTask(logs);

    expect(encoded, contains('first'));
    expect(encoded, contains('\n'));
  });
}
