// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
}
