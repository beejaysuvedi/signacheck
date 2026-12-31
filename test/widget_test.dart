import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:signacheck/main.dart';

import 'helpers/login_helper.dart';
import 'helpers/test_storage.dart';

void main() {
  setUp(primeStorage);
  testWidgets('Splash shows brand, then login gates the dashboard',
      (WidgetTester tester) async {
    await tester.pumpWidget(const SignaCheckApp());

    // Splash content
    expect(find.text('SignaCheck'), findsOneWidget);
    expect(find.text('Every Signature Tells a Story.'), findsOneWidget);
    expect(find.text('Developed by Bijaya Subedi'), findsOneWidget);

    // Advance past the splash delay (2.6s) plus the transition.
    await tester.pump(const Duration(milliseconds: 2700));
    await tester.pumpAndSettle();

    // The login gate asks for a username and a Gmail address.
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Username'), findsOneWidget);
    expect(find.text('Gmail'), findsOneWidget);

    await completeLogin(tester);

    // Dashboard content
    expect(find.text('SignaCheck'), findsWidgets);
    expect(find.text('Smart Signature Comparison'), findsOneWidget);
    expect(find.text('Start Comparison'), findsOneWidget);
    expect(find.text('What you can do'), findsOneWidget);

    // The dashboard scrolls; bring the lower sections into view.
    await tester.scrollUntilVisible(
      find.text('Recent comparisons'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Recent comparisons'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
  });
}
