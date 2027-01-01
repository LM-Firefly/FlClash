import 'package:fl_clash/l10n/l10n.dart';

import 'api/errors.dart';

/// Null for what did not come of a request over the network.
String? networkErrorMessage(Object error, AppLocalizations appLocalizations) {
  if (error is! CoreMethodException) {
    return null;
  }
  final statusCode = error.status;
  return switch (error.code) {
    'request_bad_response' when statusCode != null => _httpStatusMessage(
      statusCode,
      appLocalizations,
    ),
    'request_timeout' => appLocalizations.networkTimeoutError,
    'request_dns' => appLocalizations.networkHostLookupError,
    'request_tls' => appLocalizations.networkTlsError,
    'request_tls_unsupported' => appLocalizations.networkTlsUnsupportedError,
    'request_connection' => appLocalizations.networkConnectionError,
    'request_bad_response' || 'request_error' =>
      error.message.isEmpty
          ? appLocalizations.unknownNetworkError
          : appLocalizations.networkRequestFailed(error.message),
    _ => null,
  };
}

String _httpStatusMessage(int statusCode, AppLocalizations appLocalizations) {
  return switch (statusCode) {
    401 || 403 || 407 => appLocalizations.networkAccessDeniedError(statusCode),
    404 || 410 => appLocalizations.networkNotFoundError(statusCode),
    429 => appLocalizations.networkRateLimitedError,
    >= 500 && <= 599 => appLocalizations.networkServerError(statusCode),
    _ => appLocalizations.networkBadResponseError(statusCode),
  };
}
