// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenledger/ui/track_reports.dart';
import 'package:kitchenledger/ui/track_surfaces.dart';
import 'package:kitchenledger/ui/track_theme.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('report summary fits narrow screens in ${brightness.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTrackTheme(brightness),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(2),
            ),
            child: const Scaffold(
              body: SingleChildScrollView(
                child: TrackReportSummary(
                  sales: '₹ 12,500',
                  expenses: '₹ 2,500',
                  profit: '₹ 10,000',
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Profit'), findsOneWidget);
      expect(find.text('₹ 10,000'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('menu sheet shows grouped items and selects target', (
    tester,
  ) async {
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTrackTheme(Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => showTrackMenuSheet(
                context: context,
                selectedId: '/sell',
                badge: 'Owner',
                items: const [
                  TrackMenuItem(
                    id: '/sell',
                    label: 'Sell',
                    icon: Icons.point_of_sale_outlined,
                    selectedIcon: Icons.point_of_sale,
                    group: 'Workspace',
                  ),
                  TrackMenuItem(
                    id: '/reports',
                    label: 'Reports',
                    icon: Icons.bar_chart_outlined,
                    selectedIcon: Icons.bar_chart,
                    group: 'Operations',
                  ),
                ],
                onSelect: (id) => picked = id,
              ),
              child: const Text('Open menu'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open menu'));
    await tester.pumpAndSettle();
    expect(find.text('Workspace'), findsOneWidget);
    expect(find.text('Operations'), findsOneWidget);
    expect(find.text('Owner'), findsOneWidget);
    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();
    expect(picked, '/reports');
    expect(tester.takeException(), isNull);
  });

  test('computePeriodRange calculates day, month, quarter, and year', () {
    expect(computePeriodRange(ReportPeriod.day, '2026-11-18'), (
      from: '2026-11-18',
      to: '2026-11-18',
    ));
    expect(computePeriodRange(ReportPeriod.month, '2026-11-18'), (
      from: '2026-11-01',
      to: '2026-11-18',
    ));
    expect(computePeriodRange(ReportPeriod.quarter, '2026-11-18'), (
      from: '2026-10-01',
      to: '2026-11-18',
    ));
    expect(computePeriodRange(ReportPeriod.year, '2026-11-18'), (
      from: '2026-01-01',
      to: '2026-11-18',
    ));
  });

  testWidgets('P&L card, sales chart, and pre-export sheet work', (
    tester,
  ) async {
    ReportExportOptions? exported;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTrackTheme(Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TrackPnlCard(
                  salesMinor: 25000,
                  expensesMinor: 5000,
                  formatMoney: (m) => 'USD ${(m / 100).toStringAsFixed(2)}',
                ),
                TrackSalesChart(
                  points: const [
                    TrackDailyPoint('2026-11-17', 12000),
                    TrackDailyPoint('2026-11-18', 13000),
                  ],
                  formatMoney: (m) => 'USD ${(m / 100).toStringAsFixed(2)}',
                ),
                FilledButton(
                  onPressed: () async {
                    exported = await showReportExportSheet(
                      context,
                      initialPdf: true,
                      hasHours: false,
                    );
                  },
                  child: const Text('Export'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('Profit & Loss'), findsOneWidget);
    expect(find.text('80.0% margin'), findsOneWidget);
    expect(find.text('USD 200.00'), findsOneWidget);

    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle();
    expect(find.text('Export settings'), findsOneWidget);
    await tester.tap(find.text('CSV'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Top items'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share CSV'));
    await tester.pumpAndSettle();

    expect(exported, isNotNull);
    expect(exported!.pdf, isFalse);
    expect(exported!.includePnl, isTrue);
    expect(exported!.includeTopItems, isFalse);
    expect(tester.takeException(), isNull);
  });
}
