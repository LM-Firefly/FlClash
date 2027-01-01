import 'package:url_launcher/url_launcher.dart';

import 'system.dart';

/// In the browser. Left to itself, HarmonyOS's plugin asks for a page of the
/// app that shows it.
Future<bool> openWebPage(Uri url, {bool? isOhos}) => launchUrl(
  url,
  mode: isOhos ?? system.isOhos
      ? LaunchMode.externalApplication
      : LaunchMode.platformDefault,
);
