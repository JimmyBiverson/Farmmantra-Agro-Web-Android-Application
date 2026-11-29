import 'dart:convert';

import 'package:farmmantra/features/operations/data/operations_api.dart';
import 'package:farmmantra/models/product.dart';
import 'package:farmmantra/screens/warehouse/warehouse_receiving_screen.dart';
import 'package:farmmantra/services/api/api_service.dart';
import 'package:farmmantra/services/api/mock_api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

class _Catalog extends MockApiService {
  @override
  Future<List<Product>> getProducts({String? categoryId}) async => [
    Product.fromJson({'id': 12, 'name': 'Field Mix', 'sku': 'FM-12'}),
  ];
}

void main() {
  testWidgets(
    'submits a local purchase with accepted quantity and damage reason',
    (tester) async {
      Map<String, dynamic>? submitted;
      final api = OperationsApi(
        token: 'warehouse-test',
        client: MockClient((request) async {
          expect(request.url.path, endsWith('/staff/warehouse-receipts'));
          expect(request.method, 'POST');
          submitted = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            '{"data":{"receipt_number":"WR-001"}}',
            201,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      await tester.pumpWidget(
        Provider<ApiService>(
          create: (_) => _Catalog(),
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) =>
                          Scaffold(body: WarehouseReceivingScreen(api: api)),
                    ),
                  ),
                  child: const Text('Open Stock In'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Stock In'));
      await tester.pumpAndSettle();

      final dropdowns = find.byType(DropdownButtonFormField<String>);
      await tester.tap(dropdowns.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Local Purchase').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(dropdowns.last);
      await tester.tap(dropdowns.last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Field Mix · FM-12').last);
      await tester.pumpAndSettle();

      Future<void> enter(String label, String value) async {
        final field = find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.labelText == label,
        );
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
        await tester.pump();
      }

      await enter('Supplier', 'Local Supplier');
      await enter('Invoice reference', 'INV-45');
      await enter('Batch / lot', 'B-12');
      await enter('Quantity received', '10');
      await enter('Quantity accepted', '8');
      await enter('Damage or discrepancy reason', 'Two units damaged');
      await tester.ensureVisible(find.text('Review and post'));
      await tester.tap(find.text('Review and post'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm physical receipt'), findsOneWidget);
      expect(submitted, isNull);
      await tester.tap(find.text('Post receipt'));
      await tester.pumpAndSettle();

      expect(submitted?['source'], 'local_purchase');
      expect(submitted?['reference'], 'INV-45');
      expect(submitted?['idempotency_key'], startsWith('android-'));
      expect((submitted?['items'] as List).single, {
        'product_id': '12',
        'batch_number': 'B-12',
        'received_quantity': '10',
        'accepted_quantity': '8',
        'notes': 'Two units damaged',
      });
      expect(find.text('Receipt WR-001 posted'), findsOneWidget);
    },
  );
}
