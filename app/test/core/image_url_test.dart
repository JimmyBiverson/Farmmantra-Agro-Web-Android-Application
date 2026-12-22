import 'package:farmmantra/core/constants/api_endpoints.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:farmmantra/core/utils/image_url.dart';

void main() {
  group('resolveImageUrl', () {
    test('preserves external media and rewrites localhost for devices', () {
      expect(
        resolveImageUrl('https://cdn.example.com/p.png'),
        'https://cdn.example.com/p.png',
      );
      expect(
        resolveImageUrl('https://cdn.example.com/images/p.png'),
        'https://cdn.example.com/images/p.png',
      );
      expect(
        resolveImageUrl('http://localhost/x.png'),
        '${Uri.parse(ApiEndpoints.baseUrl).origin}/x.png',
      );
    });

    test('builds full URL for relative storage paths', () {
      expect(
        resolveImageUrl('products/SEED-001.png'),
        '${Uri.parse(ApiEndpoints.baseUrl).origin}/storage/products/SEED-001.png',
      );
    });

    test('uses the configured host for migrated Farmmantra uploads', () {
      final origin = Uri.parse(ApiEndpoints.baseUrl).origin;
      expect(
        resolveImageUrl(
          'https://retired-host.example.invalid/product-asset/products/a.png?v=3',
        ),
        '$origin/product-asset/products/a.png?v=3',
      );
      expect(
        resolveImageUrl(
          'https://retired-host.example.invalid/images/farmmantra-icon.png',
        ),
        '$origin/images/farmmantra-icon.png',
      );
      expect(
        resolveImageUrl('https://app.farmmantra.ug/storage/avatars/a.png'),
        '$origin/storage/avatars/a.png',
      );
    });

    test('preserves leading-slash paths', () {
      expect(
        resolveImageUrl('/storage/avatars/a.png'),
        '${Uri.parse(ApiEndpoints.baseUrl).origin}/storage/avatars/a.png',
      );
    });

    test('handles null and empty values', () {
      expect(resolveImageUrl(null), '');
      expect(resolveImageUrl(''), '');
      expect(resolveImageUrl('   '), '');
    });

    test('preserves public media route paths', () {
      for (final path in [
        'site-asset/site/logo.png',
        'product-asset/products/photo.png',
        'images/farmmantra-icon.png',
      ]) {
        expect(
          resolveImageUrl('/$path'),
          '${Uri.parse(ApiEndpoints.baseUrl).origin}/$path',
        );
      }
    });
  });
}
