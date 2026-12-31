import 'dart:io';

import 'package:hooks/hooks.dart';
import 'package:setup_hooks/setup_hooks.dart';

Future<void> main(List<String> args) => build(args, (input, output) async {
  await CoreBuilder(
    build: (_) async {
      stdout.writeln('built');
      return const BuildReport(
        inputs: [],
        inputDirectories: [],
        outputDirectory: '/set',
        current: '/current',
      );
    },
  ).run(input: input, output: output);
});
