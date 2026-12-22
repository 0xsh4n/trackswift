// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenledger/ui/organization_form.dart';

void main() {
  test('suggests a valid company ID from a display name', () {
    expect(suggestedHandle('Acme Team!'), 'acme_team');
    expect(suggestedHandle('123 Shop'), 'company_123_shop');
    expect(suggestedHandle(''), 'company');
    expect(suggestedHandle('A'), 'a__');
  });

  testWidgets('suggests and checks a company ID', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OrganizationForm(
            suggest: (name) async => suggestedHandle(name) + '_2',
            available: (_) async => true,
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField).first, 'Acme Team');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('acme_team_2'), findsOneWidget);
    expect(find.text('Available'), findsOneWidget);
  });
}
