class AppEnvironment {
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL');

  static bool isValidApiUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment;
  }

  static bool get apiConfigured => isValidApiUrl(apiBaseUrl);
}
