import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// User preferences and profile details, persisted with the history.
///
/// Kept tiny on purpose: what the profile screen can actually change —
/// the display name/e-mail, whether signature previews are stored with
/// each record, and whether a configured backend may be used instead of
/// the on-device engine.
class AppSettings extends ChangeNotifier {
  AppSettings._();

  static final AppSettings instance = AppSettings._();

  static const String _usernameKey = 'settings.username';
  static const String _nameKey = 'settings.name';
  static const String _emailKey = 'settings.email';
  static const String _previewsKey = 'settings.keepPreviews';
  static const String _cloudKey = 'settings.cloudComparison';

  static const String defaultName = 'Bijaya Subedi';
  static const String defaultEmail = 'bijaya.subedi@signacheck.app';
  static const String defaultUsername = 'bijaya_subedi';

  String _username = defaultUsername;
  String _name = defaultName;
  String _email = defaultEmail;
  bool _keepPreviews = true;
  bool _cloudComparison = true;
  bool _loaded = false;
  Future<void>? _loading;

  bool get isLoaded => _loaded;

  /// Account details captured by the login form.
  String get username => _username;
  String get name => _name;
  String get email => _email;

  /// Store small previews of the compared signatures with each record.
  bool get keepPreviews => _keepPreviews;

  /// Send comparisons to the backend when one was configured at build
  /// time (`--dart-define=SIGNACHECK_API_URL=...`); otherwise the
  /// on-device engine always runs.
  bool get cloudComparison => _cloudComparison;

  /// Initials shown on the dashboard avatar, e.g. "Bijaya Subedi" -> "BS".
  String get initials {
    final List<String> words = _name
        .split(RegExp(r'\s+'))
        .where((String word) => word.isNotEmpty)
        .toList(growable: false);
    if (words.isEmpty) return 'SC';

    String firstLetter(String word) =>
        String.fromCharCode(word.runes.first).toUpperCase();

    final String first = firstLetter(words.first);
    if (words.length == 1) return first;
    return '$first${firstLetter(words.last)}';
  }

  /// Loads persisted settings once; later calls await the same attempt.
  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _username = prefs.getString(_usernameKey) ?? defaultUsername;
      _name = prefs.getString(_nameKey) ?? defaultName;
      _email = prefs.getString(_emailKey) ?? defaultEmail;
      _keepPreviews = prefs.getBool(_previewsKey) ?? true;
      _cloudComparison = prefs.getBool(_cloudKey) ?? true;
    } catch (_) {
      // No usable storage: keep the defaults.
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> setUsername(String value) async {
    final String trimmed = value.trim();
    if (trimmed.isEmpty || trimmed == _username) return;
    _username = trimmed;
    notifyListeners();
    await _write(_usernameKey, _username);
  }

  Future<void> setName(String value) async {
    final String trimmed = value.trim();
    if (trimmed.isEmpty || trimmed == _name) return;
    _name = trimmed;
    notifyListeners();
    await _write(_nameKey, _name);
  }

  Future<void> setEmail(String value) async {
    final String trimmed = value.trim();
    if (trimmed.isEmpty || trimmed == _email) return;
    _email = trimmed;
    notifyListeners();
    await _write(_emailKey, _email);
  }

  Future<void> setKeepPreviews(bool value) async {
    if (value == _keepPreviews) return;
    _keepPreviews = value;
    notifyListeners();
    await _write(_previewsKey, value);
  }

  Future<void> setCloudComparison(bool value) async {
    if (value == _cloudComparison) return;
    _cloudComparison = value;
    notifyListeners();
    await _write(_cloudKey, value);
  }

  Future<void> _write(String key, Object value) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      if (value is bool) {
        await prefs.setBool(key, value);
      } else if (value is String) {
        await prefs.setString(key, value);
      }
    } catch (_) {
      // Best effort: the session keeps the new value either way.
    }
  }

  /// Test hook: return to defaults and allow a fresh load.
  @visibleForTesting
  void resetForTest() {
    _username = defaultUsername;
    _name = defaultName;
    _email = defaultEmail;
    _keepPreviews = true;
    _cloudComparison = true;
    _loaded = false;
    _loading = null;
  }
}
