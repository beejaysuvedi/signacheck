import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:signacheck/main.dart';
import 'package:signacheck/models/captured_signature.dart';
import 'package:signacheck/models/comparison_record.dart';
import 'package:signacheck/services/app_settings.dart';
import 'package:signacheck/services/history_store.dart';
import 'package:signacheck/services/signature_comparison.dart';
import 'package:signacheck/services/signature_session.dart';

import 'helpers/async_helper.dart';
import 'helpers/login_helper.dart';
import 'helpers/test_images.dart';
import 'helpers/test_storage.dart';

/// Profile tab: editing the account (with validation) and its persistence
/// across a restart, the data section (clear history) and the preference
/// switches, plus signing out.
///
/// Signing out itself is covered end-to-end in `login_flow_test.dart`.
void main() {
  // Per test: an in-memory store plus fresh settings/history loads, so
  // every storage future belongs to the current test's zone (see
  // helpers/test_storage.dart).
  setUp(primeStorage);

  Future<void> pumpToDashboard(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SignaCheckApp());
    await tester.pump(const Duration(milliseconds: 2700));
    await tester.pumpAndSettle();
    await completeLogin(tester);
  }

  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  ComparisonRecord makeRecord({
    required String id,
    required ComparisonVerdict verdict,
    required double similarity,
  }) {
    return ComparisonRecord(
      id: id,
      dateTime: DateTime(2026, 12, 20, 10, 30),
      verdict: verdict,
      similarity: similarity,
      method: 'Drawn',
      shapeDifference: 6,
      sizeDifference: 4,
      positionDifference: 2,
    );
  }

  testWidgets('Edit profile validates, saves and survives a restart',
      (WidgetTester tester) async {
    await pumpToDashboard(tester);
    await openTab(tester, 'Profile');

    expect(find.text('@bijaya'), findsOneWidget);
    expect(find.text('bijaya'), findsOneWidget); // Account row
    expect(find.text('bijaya.subedi@gmail.com'), findsOneWidget);

    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit profile'), findsOneWidget);

    final Finder fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    expect(fields, findsNWidgets(3)); // username, name, email

    // An invalid Gmail address keeps the dialog open with an error.
    await tester.enterText(fields.at(2), 'not-an-email');
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Edit profile'), findsOneWidget);
    expect(
      find.text('Enter a valid address, e.g. name@gmail.com'),
      findsOneWidget,
    );

    // A too-short username is rejected as well.
    await tester.enterText(fields.at(0), 'ab');
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Edit profile'), findsOneWidget);
    expect(find.text('Username needs at least 3 characters'), findsOneWidget);

    // …and so is one with anything beyond letters.
    await tester.enterText(fields.at(0), 'bad_user!');
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Edit profile'), findsOneWidget);
    expect(find.text('Use letters only'), findsOneWidget);

    // Valid details save and close the dialog.
    await tester.enterText(fields.at(0), 'newuser');
    await tester.enterText(fields.at(1), 'Ada Lovelace');
    await tester.enterText(fields.at(2), 'ada.lovelace@gmail.com');
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Edit profile'), findsNothing);

    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(find.text('@newuser'), findsOneWidget);
    expect(find.text('newuser'), findsOneWidget);
    expect(find.text('ada.lovelace@gmail.com'), findsOneWidget);
    expect(AppSettings.instance.username, 'newuser');
    expect(AppSettings.instance.name, 'Ada Lovelace');
    expect(AppSettings.instance.email, 'ada.lovelace@gmail.com');

    // Restart: a fresh load from disk brings the edited details back…
    AppSettings.instance.resetForTest();
    await AppSettings.instance.ensureLoaded();
    expect(AppSettings.instance.username, 'newuser');
    expect(AppSettings.instance.name, 'Ada Lovelace');
    expect(AppSettings.instance.email, 'ada.lovelace@gmail.com');

    // …and the login form comes back prefilled with them.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(const SignaCheckApp());
    await tester.pump(const Duration(milliseconds: 2700));
    await tester.pumpAndSettle();

    final TextFormField usernameField = tester.widget<TextFormField>(
      find.byKey(const Key('login-username-field')),
    );
    final TextFormField gmailField = tester.widget<TextFormField>(
      find.byKey(const Key('login-gmail-field')),
    );
    expect(usernameField.controller!.text, 'newuser');
    expect(gmailField.controller!.text, 'ada.lovelace@gmail.com');

    // The remembered details sign straight in.
    await tester.tap(find.byKey(const Key('login-sign-in-button')));
    await tester.pumpAndSettle();
    await openTab(tester, 'Profile');

    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(find.text('@newuser'), findsOneWidget);
    expect(find.text('ada.lovelace@gmail.com'), findsOneWidget);
  });

  testWidgets('Clear history from the profile empties the store',
      (WidgetTester tester) async {
    HistoryStore.instance.seedForTest(<ComparisonRecord>[
      makeRecord(
        id: 'SC-7001',
        verdict: ComparisonVerdict.verySimilar,
        similarity: 97,
      ),
      makeRecord(
        id: 'SC-7002',
        verdict: ComparisonVerdict.different,
        similarity: 25,
      ),
    ]);

    await pumpToDashboard(tester);
    await openTab(tester, 'Profile');

    await tester.scrollUntilVisible(find.text('Clear history'), 300);
    expect(find.textContaining('2 · '), findsOneWidget); // data row

    // Cancelling keeps everything.
    await tester.tap(find.text('Clear history'));
    await tester.pumpAndSettle();
    expect(find.text('Clear all data?'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Cancel'),
      ),
    );
    await tester.pumpAndSettle();
    expect(HistoryStore.instance.count, 2);
    expect(find.textContaining('2 · '), findsOneWidget);

    // Confirming wipes the store and the row reports "None". The store
    // persists through an isolate, so wait for the snackbar instead of
    // pumping blindly (see helpers/async_helper.dart).
    await tester.tap(find.text('Clear history'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Clear'),
      ),
    );
    await pumpUntil(
      tester,
      () => find.text('History cleared.').evaluate().isNotEmpty,
      reason: 'the "History cleared." snackbar',
    );

    expect(find.text('History cleared.'), findsOneWidget);
    expect(HistoryStore.instance.isEmpty, isTrue);

    // Let the SnackBar auto-dismiss so no timer outlives the test.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(find.text('None'), findsOneWidget);
    expect(find.textContaining('2 · '), findsNothing);
  });

  testWidgets('Preference switches change the settings and persist',
      (WidgetTester tester) async {
    await pumpToDashboard(tester);
    await openTab(tester, 'Profile');

    await tester.scrollUntilVisible(find.text('Keep signature previews'), 300);
    final Finder previewSwitch = find.byType(Switch).first;
    final Finder cloudSwitch = find.byType(Switch).last;
    expect(tester.widget<Switch>(previewSwitch).value, isTrue);
    expect(tester.widget<Switch>(cloudSwitch).value, isTrue);

    await tester.tap(previewSwitch);
    await tester.pumpAndSettle();
    expect(AppSettings.instance.keepPreviews, isFalse);
    expect(tester.widget<Switch>(previewSwitch).value, isFalse);

    await tester.tap(cloudSwitch);
    await tester.pumpAndSettle();
    expect(AppSettings.instance.cloudComparison, isFalse);
    expect(tester.widget<Switch>(cloudSwitch).value, isFalse);

    // A fresh load from disk keeps both switches where they were left.
    AppSettings.instance.resetForTest();
    await AppSettings.instance.ensureLoaded();
    await tester.pump();
    expect(AppSettings.instance.keepPreviews, isFalse);
    expect(AppSettings.instance.cloudComparison, isFalse);
    expect(tester.widget<Switch>(previewSwitch).value, isFalse);
    expect(tester.widget<Switch>(cloudSwitch).value, isFalse);
  });

  testWidgets('Sign out clears the session and returns to the login gate',
      (WidgetTester tester) async {
    await pumpToDashboard(tester);

    // A capture left over from the signed-in session.
    SignatureSession.drawn = CapturedSignature(
      bytes: buildSignatureCurve(),
      source: SignatureSource.drawn,
      capturedAt: DateTime(2026, 12, 25, 9, 0),
    );

    await openTab(tester, 'Profile');
    await tester.scrollUntilVisible(find.text('Sign out'), 300);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Smart Signature Comparison'), findsNothing);

    // The signed-in user's captures do not survive the sign-out.
    expect(SignatureSession.drawn, isNull);
    expect(SignatureSession.uploaded, isNull);
    expect(SignatureSession.slotA, isNull);
    expect(SignatureSession.slotB, isNull);
  });
}
