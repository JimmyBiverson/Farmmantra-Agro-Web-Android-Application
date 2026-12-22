import 'package:flutter/foundation.dart' show kDebugMode;

import '../constants/api_endpoints.dart';

/// Resolves a server-relative image path (e.g. `products/x.png`,
/// `storage/avatars/y.png`) or full server URL to a valid image URL for the mobile app.
String resolveImageUrl(dynamic raw) {
  if (raw == null) return '';
  final value = raw.toString().trim();
  if (value.isEmpty) return '';

  final baseHost = ApiEndpoints.baseUrl.replaceFirst(
    RegExp(r'/api(?:/v1)?/?$'),
    '',
  );
  final baseUri = Uri.tryParse(baseHost);

  // If it's a full http(s) URL
  if (value.startsWith('http://') || value.startsWith('https://')) {
    final valUri = Uri.tryParse(value);
    if (baseUri != null &&
        valUri != null &&
        baseUri.hasAuthority &&
        (baseUri.scheme == 'http' || baseUri.scheme == 'https')) {
      // Rebase application-owned media routes without retaining a retired host.
      // Generic external CDN image URLs are left unchanged.
      final isFarmmantraMedia =
          valUri.path.startsWith('/site-asset/') ||
          valUri.path.startsWith('/product-asset/') ||
          valUri.path.startsWith('/images/farmmantra-') ||
          const [
            '/storage/avatars/',
            '/storage/products/',
            '/storage/categories/',
            '/storage/slides/',
            '/storage/news/',
            '/storage/knowledge/',
            '/storage/site/',
            '/storage/settings/',
          ].any((prefix) => valUri.path.startsWith(prefix));
      final useApiOrigin =
          valUri.host == 'localhost' ||
          valUri.host == '127.0.0.1' ||
          valUri.host.endsWith('.test') ||
          valUri.host.endsWith('.local') ||
          valUri.host == baseUri.host ||
          valUri.host == 'app.farmmantra.ug' ||
          isFarmmantraMedia;

      if (useApiOrigin) {
        return value.replaceFirst(RegExp(r'^https?://[^/?#]+'), baseUri.origin);
      }
    }
    return kDebugMode ? value : '';
  }

  // If it's a relative path
  String cleanPath = value.startsWith('/') ? value.substring(1) : value;
  if (cleanPath.startsWith('site-asset/') ||
      cleanPath.startsWith('product-asset/') ||
      cleanPath.startsWith('images/')) {
    return '$baseHost/$cleanPath';
  }
  if (cleanPath.startsWith('storage/')) {
    cleanPath = cleanPath.substring(8);
  }

  return '$baseHost/storage/$cleanPath';
}
