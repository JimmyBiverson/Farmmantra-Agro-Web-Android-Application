import 'package:farmmantra/core/enums/user_role.dart';
import 'package:farmmantra/features/operations/presentation/operations_dashboards.dart';
import 'package:farmmantra/widgets/common/dashboard_donut.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _renderDashboard(
  WidgetTester tester,
  UserRole role,
  Map<String, dynamic> summary,
) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: Scaffold(
        body: RoleOperationsDashboard(
          role: role,
          summary: summary,
          onRefresh: () async {},
          onSync: () async {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('office invoice sorting keeps chart totals and latest sale', (
    tester,
  ) async {
    await _renderDashboard(tester, UserRole.officeSales, const {
      'office_sales_today': 1200,
      'office_sales_by_tier': {'retailer': 900, 'farmer': 300},
      'office_recent_sales': [
        {'id': 2, 'sale_number': 'INV-2', 'final_amount': 300},
        {'id': 1, 'sale_number': 'INV-1', 'final_amount': 900},
      ],
    });
    DashboardDonut recentChart() => tester
        .widget<DashboardChartPair>(find.byType(DashboardChartPair))
        .secondary;

    expect(recentChart().segments.map((slice) => slice.label), [
      'INV-2',
      'INV-1',
    ]);
    final total = recentChart().value;
    await tester.tap(find.text('Amount').hitTestable().first);
    await tester.pumpAndSettle();
    expect(recentChart().segments.map((slice) => slice.label), [
      'INV-1',
      'INV-2',
    ]);
    expect(recentChart().value, total);
    expect(find.text('Latest sale'), findsOneWidget);
    expect(find.textContaining('INV-2 ·'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('operations count results exclude uncounted outlets', (
    tester,
  ) async {
    await _renderDashboard(tester, UserRole.operationsManager, const {
      'outlets_checked': 2,
      'outlets_total': 3,
      'stock_check_outlets': [
        {
          'name': 'Reconciled outlet',
          'variances': 0,
          'counted_at': '2026-11-27',
        },
        {'name': 'Variance outlet', 'variances': 3, 'counted_at': '2026-11-26'},
        {'name': 'Pending outlet'},
      ],
    });
    final chart = tester.widget<DashboardChartPair>(
      find.byType(DashboardChartPair),
    );
    expect(chart.primary.value, '2/3');
    expect(chart.secondary.value, '1/2');
    expect(chart.secondary.segments.map((slice) => slice.amount), [1, 1]);

    await tester.tap(find.text('Sort'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Variance'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Variance outlet')).dy,
      lessThan(tester.getTopLeft(find.text('Reconciled outlet')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('retailer donut opens only this week’s retailer visits', (
    tester,
  ) async {
    await _renderDashboard(tester, UserRole.fieldAgronomist, const {
      'activity_totals': [
        {
          'period': 'This week',
          'verified': 2,
          'planned': 3,
          'retail_verified': 1,
          'retail_planned': 2,
        },
      ],
      'field_progress': [
        {
          'period': 'This week',
          'title': 'Retail visit',
          'activity': 'Retailer visit',
        },
        {
          'period': 'This week',
          'title': 'Crop advice',
          'activity': 'Crop clinic',
        },
        {
          'period': 'Last week',
          'title': 'Earlier retailer visit',
          'activity': 'Retailer visit',
        },
      ],
    });
    await tester.tap(find.byTooltip('View retailer visits'));
    await tester.pumpAndSettle();
    expect(find.text('Retailer visits'), findsOneWidget);
    expect(find.text('Retail visit'), findsOneWidget);
    expect(find.text('Crop advice'), findsNothing);
    expect(find.text('Earlier retailer visit'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
