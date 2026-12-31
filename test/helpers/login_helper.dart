import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Completes the login gate (username + Gmail) so a test can continue on
/// the dashboard.
///
/// Assumes the splash screen has already been advanced past — see
/// `pump(const Duration(milliseconds: 2700))` plus `pumpAndSettle()`.
Future<void> completeLogin(WidgetTester tester) async {
  final Finder username = find.byKey(const Key('login-username-field'));
  expect(
    username,
    findsOneWidget,
    reason: 'the splash screen should have handed over to the login form',
  );

  await tester.enterText(username, 'bijaya_subedi');
  await tester.enterText(
    find.byKey(const Key('login-gmail-field')),
    'bijaya.subedi@gmail.com',
  );

  final Finder signIn = find.byKey(const Key('login-sign-in-button'));
  await tester.ensureVisible(signIn);
  await tester.pumpAndSettle();
  await tester.tap(signIn);
  await tester.pumpAndSettle();
}
