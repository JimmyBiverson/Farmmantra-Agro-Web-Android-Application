import 'package:farmmantra/models/inventory.dart';
import 'package:farmmantra/models/order.dart';
import 'package:farmmantra/providers/auth_provider.dart';
import 'package:farmmantra/providers/inventory_provider.dart';
import 'package:farmmantra/providers/order_provider.dart';
import 'package:farmmantra/screens/staff/staff_dashboard.dart';
import 'package:farmmantra/services/api/mock_api_service.dart';
import 'package:farmmantra/services/storage/local_storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StaffApi extends MockApiService {
  @override
  Future<List<Order>> getOrders({
    String? status,
    String? franchiseId,
    String? deliveryStatus,
  }) async => [];

  @override
  Future<List<InventoryItem>> getInventory({String? franchiseId}) async => [];

  @override
  Future<Map<String, dynamic>> getStaffDashboardStats() async => {
    'summary': {'overdue_dispatch_orders': 1, 'low_stock_products': 2},
    'open_order_counts': {
      'total': 6,
      'awaiting_review': 1,
      'in_progress': 2,
      'dispatched': 3,
    },
  };
}

void main() {
  testWidgets('staff shortcuts open filtered orders and inventory', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    Uri? orderRequest;
    final api = _StaffApi();
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(
                create: (_) => AuthProvider(
                  apiService: api,
                  storage: LocalStorageService(),
                ),
              ),
              ChangeNotifierProvider(
                create: (_) => OrderProvider(apiService: api),
              ),
              ChangeNotifierProvider(
                create: (_) => InventoryProvider(apiService: api),
              ),
            ],
            child: const MaterialApp(home: Scaffold(body: StaffDashboard())),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Dispatched 3', findRichText: true));
        await tester.pumpAndSettle();
        expect(find.text('Dispatched orders'), findsOneWidget);
        expect(
          orderRequest?.queryParameters['delivery_status'],
          'out_for_delivery',
        );
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Overdue orders'));
        await tester.pumpAndSettle();
        expect(orderRequest?.queryParameters['overdue'], '1');
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Franchise stock'));
        await tester.pumpAndSettle();
        expect(find.text('Weekly stock report'), findsOneWidget);
        expect(find.byTooltip('Print franchise stock report'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Low-stock alerts'));
        await tester.pumpAndSettle();
        expect(find.text('No warehouse stock alerts'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
      () => MockClient((request) async {
        orderRequest = request.url;
        return http.Response('{"data":[]}', 200);
      }),
    );
  });
}
