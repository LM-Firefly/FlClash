import 'dart:io';

typedef LookupTarget = ({String host, int port, bool isAddress});

final _rootDot = RegExp(r'[.。．｡]$');

/// What a typed domain, address or URL names, or null for none of them.
LookupTarget? lookupTargetOf(String input) {
  final text = input.trim();
  final bare = InternetAddress.tryParse(text);
  if (bare != null) {
    return (host: bare.address, port: 443, isAddress: true);
  }
  if (text.contains(RegExp(r'\s'))) {
    return null;
  }
  final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
  if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
    return null;
  }
  final port = uri.hasPort
      ? uri.port
      : uri.isScheme('http')
      ? 80
      : 443;
  if (port < 1 || port > 65535) {
    return null;
  }
  final String host;
  try {
    host = Uri.decodeComponent(uri.host).replaceFirst(_rootDot, '');
  } on Object {
    return null;
  }
  if (host.isEmpty) {
    return null;
  }
  return (
    host: host,
    port: port,
    isAddress: InternetAddress.tryParse(host) != null,
  );
}
