import 'dart:convert';
import 'dart:io';

/// How `services/host` words the trust of the CA, which it is tested with too.
Map<String, Object?> readTrustSample() =>
    json.decode(File('services/host/tests/wire/trust.json').readAsStringSync())
        as Map<String, Object?>;
