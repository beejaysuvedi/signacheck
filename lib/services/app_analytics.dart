import 'dart:async';
import 'dart:ui';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../firebase_options.dart';

/// Privacy-conscious facade over Firebase Analytics and Crashlytics.
///
/// Every call is best effort and must never interrupt the application:
///
///  * Firebase may not be initialized at all (unit tests, missing or
///    invalid configuration) — failures are swallowed silently.
///  * Only coarse feature-usage counters are sent. Never signature
///    images, image paths, document contents, comparison scores or
///    verdicts, usernames, e-mail addresses or anything else that could
///    identify a person or reveal signature data.
///  * Events fire from explicit user actions or one-shot state changes
///    (`initState`, async completion), never from `build`, so widget
///    rebuilds cannot duplicate them.
///
/// Firebase initialization and the Crashlytics error hooks are wired in
/// [AppAnalytics.initialize], called once from `main()`.
class AppAnalytics {
  AppAnalytics._();

  /// Once-per-install flag guarding [accountRegistered].
  static const String _registeredKey = 'analytics.accountRegistered';

  /// Boots Firebase and installs the Crashlytics error hooks. Called
  /// once from `main()` before `runApp`.
  ///
  /// Never throws and never delays the app meaningfully: if the
  /// configuration is missing or invalid the app runs exactly as
  /// before, simply without telemetry. Collection settings follow the
  /// Firebase Console defaults (no forced opt-in or opt-out is written
  /// on the device).
  static Future<bool> initialize() async {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    } catch (_) {
      // Missing or unusable configuration: continue without Firebase.
      return false;
    }

    try {
      // Flutter framework errors (build/layout/render exceptions).
      FlutterError.onError = (FlutterErrorDetails details) {
        unawaited(recordFlutterError(details));
        // Keep the normal console output for the running app.
        FlutterError.presentError(details);
      };
      // Uncaught asynchronous errors (Dart zone errors).
      PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
        unawaited(recordError(error, stack, fatal: true));
        return true; // handled — the app keeps running.
      };
    } catch (_) {
      // Hook installation must never break startup either.
    }

    unawaited(appOpened());
    return true;
  }

  /// Sends [name] with optional primitive [parameters]; returns whether
  /// the SDK accepted it. Never throws.
  static Future<bool> _log(
    String name, [
    Map<String, Object>? parameters,
  ]) async {
    try {
      await FirebaseAnalytics.instance.logEvent(
        name: name,
        parameters: parameters,
      );
      return true;
    } catch (_) {
      // Not initialized (tests, missing configuration) or the send
      // failed — analytics stays invisible to the user either way.
      return false;
    }
  }

  // -------------------------------------------------------------------------
  // Session / account
  // -------------------------------------------------------------------------

  /// The application process started (cold start). Firebase also
  /// auto-collects its own `app_open` on foreground transitions; this
  /// explicit call marks the moment `main()` finished booting.
  static Future<void> appOpened() => _log('app_open');

  /// The sign-in gate accepted the submitted details. Carries no
  /// parameters on purpose — usernames and e-mails never leave the
  /// device.
  static Future<void> loginCompleted() => _log('login_completed');

  /// The first successful sign-in on this installation, recorded at
  /// most once per install. The flag is written only after the SDK
  /// accepted the event, so a failed attempt is retried on the next
  /// sign-in instead of being silently dropped.
  static Future<void> accountRegistered() async {
    // Assigned exactly once at runtime (either the read succeeds or the
    // catch path runs), but the compiler sees both paths, so it cannot
    // be `final`.
    bool alreadySent;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      alreadySent = prefs.getBool(_registeredKey) ?? false;
    } catch (_) {
      alreadySent = false;
    }
    if (alreadySent) return;

    if (await _log('account_registered')) {
      try {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_registeredKey, true);
      } catch (_) {
        // Best effort: at worst the event may be attempted once more.
      }
    }
  }

  // -------------------------------------------------------------------------
  // Signature capture
  // -------------------------------------------------------------------------

  /// A signature was drawn on the canvas and captured.
  static Future<void> signatureDrawn() => _log('signature_drawn');

  /// A gallery photo was enhanced and accepted as a signature.
  static Future<void> signatureUploaded() => _log('signature_uploaded');

  /// A camera capture was cropped and processed into usable ink.
  static Future<void> cameraScanCompleted() => _log('camera_scan_completed');

  // -------------------------------------------------------------------------
  // Comparison / history / reports
  // -------------------------------------------------------------------------

  /// Two signatures were submitted to the comparison engine.
  /// [methodA] and [methodB] are the coarse capture methods only
  /// (`drawn`, `uploaded`, `scanned`) — never image data.
  static Future<void> comparisonStarted({
    required String methodA,
    required String methodB,
  }) =>
      _log('comparison_started', <String, Object>{
        'method_a': methodA,
        'method_b': methodB,
      });

  /// The comparison finished. [success] is the only outcome reported;
  /// similarity scores and verdicts never leave the device.
  static Future<void> comparisonCompleted({
    required String methodA,
    required String methodB,
    required bool success,
  }) =>
      _log('comparison_completed', <String, Object>{
        'method_a': methodA,
        'method_b': methodB,
        'status': success ? 'success' : 'failure',
      });

  /// The difference-map overlay on the results screen was shown.
  static Future<void> differenceMapViewed() => _log('difference_map_viewed');

  /// The comparison history screen was opened.
  static Future<void> comparisonHistoryViewed() =>
      _log('comparison_history_viewed');

  /// The summary report was copied to the clipboard.
  static Future<void> reportGenerated() => _log('report_generated');

  // -------------------------------------------------------------------------
  // Crash recording (hooks installed by [initialize])
  // -------------------------------------------------------------------------

  /// Records a Flutter framework error to Crashlytics; never throws.
  static Future<void> recordFlutterError(FlutterErrorDetails details) async {
    try {
      await FirebaseCrashlytics.instance.recordFlutterError(details);
    } catch (_) {
      // Crashlytics unavailable (tests, missing configuration).
    }
  }

  /// Records an uncaught error to Crashlytics; never throws. [fatal]
  /// marks it for the crash (not non-fatal) reports.
  static Future<void> recordError(
    Object error,
    StackTrace stack, {
    bool fatal = false,
  }) async {
    try {
      await FirebaseCrashlytics.instance.recordError(
        error,
        stack,
        fatal: fatal,
      );
    } catch (_) {
      // Crashlytics unavailable (tests, missing configuration).
    }
  }
}
