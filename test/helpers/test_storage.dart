import 'package:shared_preferences/shared_preferences.dart';

import 'package:signacheck/services/app_settings.dart';
import 'package:signacheck/services/history_store.dart';

/// Registers an in-memory `shared_preferences` store and resets the
/// settings singleton for **one** test.
///
/// Must run in `setUp` (per test), not just `setUpAll`, for two reasons:
///
/// 1. The real plugin has no platform channel in the test environment, so
///    `SharedPreferences.getInstance()` never completes without a mock.
///    Anything awaiting it — saving a comparison to history, pre-filling
///    the login form — would hang forever.
/// 2. `setMockInitialValues` also clears the prefs singleton's cached
///    completer, and `resetForTest` clears `AppSettings._loading`. Dart
///    delivers a listener attached to an *already-completed* future as a
///    microtask in **the future's own zone** — and each widget test runs
///    in its own zone, whose fake clock is discarded when the test ends.
///    A load future created in test 1 and awaited from test 2 therefore
///    never resumes (this stalled the compare flow's `_saveToHistory`).
///    Resetting per test makes every storage future fresh in the current
///    test's zone, so awaits attach while it is still pending.
void primeStorage() {
  SharedPreferences.setMockInitialValues({});
  AppSettings.instance.resetForTest();
  HistoryStore.instance.resetForTest();
}
