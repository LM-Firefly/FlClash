import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/widgets.dart';

import 'app_ports.dart';

String compactError(Object error) => error.toString();

class CommonPrint {
  static CommonPrint? _instance;

  CommonPrint._internal();

  factory CommonPrint() {
    _instance ??= CommonPrint._internal();
    return _instance!;
  }

  void log(String? text, {LogLevel logLevel = LogLevel.info}) {
    final payload = '[APP] $text';
    debugPrint(payload);
    logPort?.call(logLevel, payload);
  }
}

final commonPrint = CommonPrint();
