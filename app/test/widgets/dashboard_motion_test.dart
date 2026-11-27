import 'package:farmmantra/widgets/common/dashboard_alert.dart';
import 'package:farmmantra/widgets/common/dashboard_donut.dart';
import 'package:farmmantra/widgets/common/dashboard_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget body, {bool reduceMotion = false}) => MaterialApp(
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
    child: child!,
  ),
  home: Scaffold(
    body: Padding(padding: const EdgeInsets.all(16), child: body),
  ),
);

void main() {
  testWidgets(
    'compact chart centers open details and only the second animates',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var opened = false;
      await tester.pumpWidget(
        _app(
          DashboardChartPair(
            primary: DashboardDonut(
              title: 'Sales target',
              value: '82%',
              actionLabel: 'View targets',
              onTap: () {},
              segments: dashboardRatioSlices(
                .82,
                filled: 'Done',
                remaining: 'Gap',
              ),
            ),
            secondary: DashboardDonut(
              title: 'Payments this month',
              value: 'UGX 8.6M',
              actionLabel: 'View payments',
              onTap: () => opened = true,
              segments: dashboardPaymentSlices(1200000, 8600000),
            ),
          ),
        ),
      );

      expect(
        tester.getTopLeft(find.text('Sales target')).dx,
        lessThan(tester.getTopLeft(find.text('Payments this month')).dx),
      );
      expect(find.byTooltip('Pause chart rotation'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.tap(find.byTooltip('Pause chart rotation'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Play chart rotation'), findsOneWidget);
      expect(find.text('UGX 8.6M'), findsOneWidget);
      await tester.tap(find.byTooltip('View payments'));
      expect(opened, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'acknowledging stops the pulse until the alert revision changes',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      var opens = 0;
      Widget alert(String revision) => _app(
        DashboardLink(
          icon: Icons.inventory_2_outlined,
          title: 'Low-stock items',
          urgent: true,
          alertId: 'stock',
          alertVersion: revision,
          onTap: () => opens++,
        ),
        reduceMotion: true,
      );
      await tester.pumpWidget(alert('warehouse-A'));
      await tester.pumpAndSettle();
      expect(find.byType(DashboardCriticalIcon), findsOneWidget);
      await tester.tap(find.text('Low-stock items'));
      await tester.pumpAndSettle();
      expect(opens, 1);
      expect(find.byType(DashboardCriticalIcon), findsNothing);
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(alert('warehouse-A'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
      await tester.pumpWidget(alert('warehouse-B'));
      await tester.pumpAndSettle();
      expect(find.byType(DashboardCriticalIcon), findsOneWidget);
    },
  );

  testWidgets(
    'overflowing sort chips move while the labelled control stays fixed',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 650));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      String? selected;
      Widget strip({required bool reduceMotion}) => _app(
        DashboardSortStrip(
          options: const ['Newest', 'Stock level', 'Warehouse', 'Franchise'],
          selected: 'Newest',
          onSelected: (value) => selected = value,
        ),
        reduceMotion: reduceMotion,
      );
      await tester.pumpWidget(strip(reduceMotion: false));
      final sort = find.widgetWithText(OutlinedButton, 'Sort');
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      final initial = position.pixels;
      final fixed = tester.getCenter(sort);
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump(const Duration(milliseconds: 40));
      expect(position.pixels, greaterThan(initial));
      expect(tester.getCenter(sort), fixed);

      await tester.pumpWidget(strip(reduceMotion: true));
      await tester.tap(sort);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Warehouse'));
      await tester.pumpAndSettle();
      expect(selected, 'Warehouse');
      expect(tester.takeException(), isNull);
    },
  );
}
