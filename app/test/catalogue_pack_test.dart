import 'package:farmmantra/models/order.dart';
import 'package:farmmantra/services/api/http_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('trade names identify packs on later catalogue pages', () async {
    final pages = <String?>[];
    final api = HttpApiService(
      client: MockClient((request) async {
        final page = request.url.queryParameters['page'];
        pages.add(page);
        final body = page == '2'
            ? '{"last_page":2,"data":[{"id":2,"name":"Large","trade_name":"Sunrise","sku":"SUN-2","pack_size":"2 L","standard_price":20000}]}'
            : '{"last_page":2,"data":[{"id":1,"name":"Small","trade_name":"Sunrise","sku":"SUN-1","pack_size":"1 L","standard_price":11000}]}';
        return http.Response(
          body,
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final products = await api.getProducts();
    expect(pages, [null, '2']);
    expect(
      products.every((product) => product.matchesCatalogue('SUNRISE')),
      isTrue,
    );
    expect(products.last.sku, 'SUN-2');
    expect(products.last.displayPackSize, '2 L');
    expect(products.last.standardPrice, 20000);
  });

  test('saved order labels take precedence over a changed catalogue', () {
    final line = OrderItem.fromJson({
      'unit_price': 11000,
      'catalogue_snapshot': {
        'trade_name': 'Sunrise',
        'sku': 'SUN-1',
        'pack_size': '1 L',
      },
      'product': {
        'name': 'Revised name',
        'sku': 'SUN-2',
        'packaging_details': '2 L',
      },
    });
    expect(line.productName, 'Sunrise');
    expect(line.packLabel, 'SUN-1 · 1 L');
    expect(line.unitPrice, 11000);
  });
}
