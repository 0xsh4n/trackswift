// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenledger/ui/auth_screen.dart';

void main() {
  testWidgets('signup requests a link and shows the inbox screen', (
    tester,
  ) async {
    String? submittedEmail;
    String? submittedPassword;
    await tester.pumpWidget(
      MaterialApp(
        home: AuthScreen(
          onSignIn: (_, _) async => true,
          onSignUp: (email, password) async {
            submittedEmail = email;
            submittedPassword = password;
            return true;
          },
          onResend: (_) async => true,
          onRecover: () {},
          onCode: () {},
          busy: false,
          error: null,
        ),
      ),
    );
    await tester.tap(find.text('New to TrackSwift? Create an account'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).first,
      'owner@example.com',
    );
    await tester.enterText(find.byType(TextFormField).last, 'password123');
    await tester.ensureVisible(find.text('Create account'));
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    expect(submittedEmail, 'owner@example.com');
    expect(submittedPassword, 'password123');
    expect(find.text('Check your inbox'), findsOneWidget);
    expect(find.text('Resend verification link'), findsOneWidget);
  });
}
