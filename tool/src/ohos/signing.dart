import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'tree.dart';

const localSettingsFile = 'ohos/signing.local.json';

const _signingKeys = [
  'bundleName',
  'certificate',
  'profile',
  'keystore',
  'keyAlias',
  'passwordFile',
];

const _keys = [..._signingKeys, 'device'];

/// What is particular to the machine that builds, null without the file.
Map<String, String>? localSettings(String checkout) {
  final file = File(p.join(checkout, localSettingsFile));
  if (!file.existsSync()) return null;
  Object? decoded;
  try {
    decoded = jsonDecode(file.readAsStringSync());
  } on FormatException {
    decoded = null;
  }
  if (decoded is! Map ||
      !decoded.entries.every(
        (entry) => _keys.contains(entry.key) && entry.value is String,
      )) {
    throw OhosBuildException(
      '${file.path} must be a JSON object of strings under ${_keys.join(', ')}',
    );
  }
  return decoded.cast<String, String>();
}

/// The settings signing needs, and installing the device too: a phone is never guessed.
Map<String, String> signingSettings(String checkout, {required bool install}) {
  final settings = localSettings(checkout) ?? const {};
  final missing = [
    for (final key in install ? _keys : _signingKeys)
      if ((settings[key] ?? '').isEmpty) key,
  ];
  if (missing.isNotEmpty) {
    throw OhosBuildException('$localSettingsFile lacks ${missing.join(', ')}');
  }
  return settings;
}

/// [settings] name files from `ohos/`, or anywhere by an absolute path.
List<String> signArguments(
  String checkout,
  Map<String, String> settings, {
  required String password,
  required String input,
  required String output,
}) {
  String file(String key) => p.join(checkout, 'ohos', settings[key]!);
  return [
    'sign-app',
    ...['-mode', 'localSign', '-signAlg', 'SHA256withECDSA', '-signCode', '1'],
    ...['-keyAlias', settings['keyAlias']!, '-keyPwd', password],
    ...['-keystoreFile', file('keystore'), '-keystorePwd', password],
    ...['-appCertFile', file('certificate'), '-profileFile', file('profile')],
    ...['-inFile', input, '-outFile', output],
  ];
}

/// Over what is installed: nothing is uninstalled, so the data stays.
List<String> installArguments(String device, String hap) => [
  '-t',
  device,
  'install',
  '-r',
  hap,
];

String masked(String output, String secret) =>
    secret.isEmpty ? output : output.replaceAll(secret, '***');
