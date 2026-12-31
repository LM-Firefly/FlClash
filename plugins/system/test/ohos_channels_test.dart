import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _definitions = ['links', 'ohos'];

void main() {
  test('HarmonyOS answers the channels the generated Dart uses', () {
    final generated = {
      for (final name in _definitions)
        for (final match in RegExp(
          r"'dev\.flutter\.pigeon\.system\.(\w+\.\w+)\$",
        ).allMatches(File('lib/src/generated/$name.g.dart').readAsStringSync()))
          match[1],
    };
    final byHand = {
      for (final file in Directory('ohos/src/main/ets').listSync())
        for (final match in RegExp(
          r"new PigeonChannel\(\w+, '(\w+\.\w+)'\)",
        ).allMatches((file as File).readAsStringSync()))
          match[1],
    };

    expect(generated, isNotEmpty);
    expect(byHand, generated);
  });

  test(
    'what crosses to HarmonyOS is text, which needs no codec of its own',
    () {
      for (final name in _definitions) {
        final definition = File('pigeons/$name.dart').readAsStringSync();
        final types =
            RegExp(
                  r'^ {2}(?:@\w+\s+)?([\w<>?]+) \w+\(([^)]*)\);',
                  multiLine: true,
                )
                .allMatches(definition)
                .expand(
                  (method) => [
                    method[1]!,
                    for (final argument in method[2]!.split(','))
                      if (argument.trim().isNotEmpty)
                        argument.trim().split(' ').first,
                  ],
                );

        expect(types, isNotEmpty);
        expect(
          types.where(
            (type) => !const {
              'void',
              'String',
              'String?',
              'List<String>',
            }.contains(type),
          ),
          isEmpty,
        );
      }
    },
  );
}
