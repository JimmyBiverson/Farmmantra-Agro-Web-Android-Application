import 'package:flutter/foundation.dart' show kDebugMode;

class ApiEndpoints {
  ApiEndpoints._();

  // Debug builds can explicitly override API_BASE_URL for local testing:
  // Chrome/web:       http://localhost:8000/api/v1
  // Android emulator: http://10.0.2.2:8000/api/v1
  // Physical device:  http://<your-pc-ip>:8000/api/v1
  static const String _hostedApi = 'https://app.farmmantra.ug/api/v1';
  static const String _configuredBase = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: _hostedApi,
  );
  static final String baseUrl = resolveBaseUrl(
    kDebugMode ? _configuredBase : _hostedApi,
  );

  // A stale build-time override must never ship an APK pointed at another host.
  static String resolveBaseUrl(
    String configured, {
    bool release = !kDebugMode,
  }) => release ? _hostedApi : normalizeBaseUrl(configured);

  static String normalizeBaseUrl(String configured) {
    final base = configured.trim().replaceFirst(RegExp(r'/+$'), '');
    if (base.isEmpty) return _hostedApi;

    final uri = Uri.tryParse(base);
    if (uri != null &&
        uri.host.isNotEmpty &&
        (uri.scheme == 'https' || uri.scheme == 'http')) {
      final path = uri.path.replaceFirst(RegExp(r'/+$'), '');
      final apiPath = switch (path) {
        '' || '/dashboard' || '/login' || '/api' => '/api/v1',
        _ => path,
      };
      return '${uri.origin}$apiPath';
    }
    return base;
  }

  static Uri websiteUri(String path) => Uri.parse(baseUrl).resolve(path);

  static bool isSiteUri(Uri url) {
    final base = Uri.parse(baseUrl);
    return url.scheme == base.scheme &&
        url.host == base.host &&
        url.port == base.port &&
        url.userInfo.isEmpty;
  }

  // Auth
  static const String login = '/login';
  static const String logout = '/logout';
  static const String me = '/me';
  static const String updateProfile = '/profile';
  static const String changePassword = '/change-password';

  // Master Data
  static const String categories = '/categories';
  static const String products = '/products';

  // Notifications
  static const String notifications = '/notifications';
  static const String notificationsReadAll = '/notifications/read-all';
  static const String notificationsUnreadCount = '/notifications/unread-count';

  // Stock Movements
  static const String stockMovements = '/stock-movements';

  // Chat
  static const String conversations = '/conversations';
}
