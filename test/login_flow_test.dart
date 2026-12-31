import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:signacheck/main.dart';
import 'package:signacheck/services/app_settings.dart';

import 'helpers/test_storage.dart';

/// Login gate flows: validation, signing in, persistence across an app
/// restart, editing the account from the profile tab and signing out.
void main() {
  // Per test: an in-memory store plus fresh settings loads, so every
  // storage future belongs to the current test's zone (see
  // helpers/test_storage.dart).
  setUp(primeStorage);

  const Size phone = Size(390, 844);

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = phone * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SignaCheckApp());
    await tester.pump(const Duration(milliseconds: 2700));
    await tester.pumpAndSettle();
  }

  Future<void> fillAndSignIn(
    WidgetTester tester, {
    required String username,
    required String gmail,
  }) async {
    await tester.enterText(
      find.byKey(const Key('login-username-field')),
      username,
    );
    await tester.enterText(
      find.byKey(const Key('login-gmail-field')),
      gmail,
    );
    await tester.tap(find.byKey(const Key('login-sign-in-button')));
    await tester.pumpAndSettle();
  }

  Finder fieldWithKey(String key) => find.byKey(Key(key));

  testWidgets('Validation rejects bad usernames and Gmail addresses',
      (WidgetTester tester) async {
    await pumpApp(tester);
    expect(find.text('Welcome back'), findsOneWidget);

    // Both fields empty: both messages appear, nothing navigates.
    await tester.enterText(fieldWithKey('login-username-field'), '');
    await tester.enterText(fieldWithKey('login-gmail-field'), '');
    await tester.tap(find.byKey(const Key('login-sign-in-button')));
    await tester.pumpAndSettle();
    expect(find.text('Enter your username'), findsOneWidget);
    expect(find.text('Enter your Gmail address'), findsOneWidget);
    expect(find.text('Welcome back'), findsOneWidget);

    // Too short, then illegal characters.
    await tester.enterText(fieldWithKey('login-username-field'), 'ab');
    await tester.tap(find.byKey(const Key('login-sign-in-button')));
    await tester.pumpAndSettle();
    expect(find.text('Username needs at least 3 characters'), findsOneWidget);

    await tester.enterText(fieldWithKey('login-username-field'), 'bad user!');
    await tester.tap(find.byKey(const Key('login-sign-in-button')));
    await tester.pumpAndSettle();
    expect(
      find.text('Use letters only'),
      findsOneWidget,
    );

    // A malformed Gmail address, then a non-Gmail one.
    await tester.enterText(fieldWithKey('login-username-field'), 'validuser');
    await tester.enterText(fieldWithKey('login-gmail-field'), 'not-an-email');
    await tester.tap(find.byKey(const Key('login-sign-in-button')));
    await tester.pumpAndSettle();
    expect(
      find.text('Enter a valid address, e.g. name@gmail.com'),
      findsOneWidget,
    );
    expect(find.text('Welcome back'), findsOneWidget);

    await tester.enterText(fieldWithKey('login-gmail-field'), 'name@yahoo.com');
    await tester.tap(find.byKey(const Key('login-sign-in-button')));
    await tester.pumpAndSettle();
    expect(
      find.text('Only @gmail.com addresses are accepted'),
      findsOneWidget,
    );
    expect(find.text('Welcome back'), findsOneWidget);

    // Valid details finally reach the dashboard.
    await fillAndSignIn(
      tester,
      username: 'validuser',
      gmail: 'valid.user@gmail.com',
    );
    expect(find.text('Smart Signature Comparison'), findsOneWidget);
    expect(find.text('Welcome back'), findsNothing);
  });

  testWidgets('Sign in stores username and Gmail, prefilled after restart',
      (WidgetTester tester) async {
    await pumpApp(tester);
    await fillAndSignIn(
      tester,
      username: 'bijaya',
      gmail: 'bijaya.subedi@gmail.com',
    );
    expect(find.text('Smart Signature Comparison'), findsOneWidget);

    // Saved into settings…
    expect(AppSettings.instance.username, 'bijaya');
    expect(AppSettings.instance.email, 'bijaya.subedi@gmail.com');

    // …and persisted: a fresh load from storage (simulating an app
    // restart) brings the same details back and pre-fills the form.
    AppSettings.instance.resetForTest();
    await AppSettings.instance.ensureLoaded();
    expect(AppSettings.instance.username, 'bijaya');
    expect(AppSettings.instance.email, 'bijaya.subedi@gmail.com');

    // Tear the running app down so the next pump boots from scratch —
    // pumpWidget alone would reuse the live navigator stack.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(const SignaCheckApp());
    await tester.pump(const Duration(milliseconds: 2700));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);
    final TextFormField usernameField = tester.widget<TextFormField>(
      find.byKey(const Key('login-username-field')),
    );
    final TextFormField gmailField = tester.widget<TextFormField>(
      find.byKey(const Key('login-gmail-field')),
    );
    expect(usernameField.controller!.text, 'bijaya');
    expect(gmailField.controller!.text, 'bijaya.subedi@gmail.com');

    // The remembered details sign straight in.
    await tester.tap(find.byKey(const Key('login-sign-in-button')));
    await tester.pumpAndSettle();
    expect(find.text('Smart Signature Comparison'), findsOneWidget);
  });

  testWidgets('Profile shows the account and edits update it',
      (WidgetTester tester) async {
    await pumpApp(tester);
    await fillAndSignIn(
      tester,
      username: 'bijaya',
      gmail: 'bijaya.subedi@gmail.com',
    );

    // Open the Profile tab from the bottom navigation.
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('@bijaya'), findsOneWidget);
    expect(find.text('bijaya'), findsOneWidget);

    // Edit the username through the dialog.
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit profile'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'bijaya'),
      'subedi',
    );
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('@subedi'), findsOneWidget);
    expect(find.text('subedi'), findsOneWidget);
    expect(AppSettings.instance.username, 'subedi');
  });

  testWidgets('Sign out returns to the login gate', (WidgetTester tester) async {
    await pumpApp(tester);
    await fillAndSignIn(
      tester,
      username: 'bijaya',
      gmail: 'bijaya.subedi@gmail.com',
    );

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();

    // Back at the gate, and the dashboard is gone from the stack.
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Smart Signature Comparison'), findsNothing);
    expect(find.byKey(const Key('login-sign-in-button')), findsOneWidget);
  });
}
