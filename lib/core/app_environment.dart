import 'package:flutter/foundation.dart';

class AppEnvironment {
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const devApiHost = String.fromEnvironment('DEV_API_HOST');

  static bool isValidApiUrl(String value, {bool release = kReleaseMode}) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        (uri.scheme == 'https' ||
            (!release &&
                uri.scheme == 'http' &&
                (const [
                      'localhost',
                      '127.0.0.1',
                      '::1',
                      '10.0.2.2',
                    ].contains(uri.host) ||
                    (devApiHost.isNotEmpty && uri.host == devApiHost)))) &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment;
  }

  static bool get apiConfigured => isValidApiUrl(apiBaseUrl);
}
