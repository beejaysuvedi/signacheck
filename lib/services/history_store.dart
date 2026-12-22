import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/comparison_record.dart';

/// Persistent store for completed comparisons.
///
/// Records are kept newest-first in `shared_preferences` as a single JSON
/// list. Every mutation writes immediately, so a comparison survives a
/// restart, and the list is capped at [maxRecords] so the payload (which
/// includes small previews) can never grow without bound.
///
/// Storage failures are deliberately non-fatal: the store falls back to
/// whatever it has in memory and keeps working, because a history that
/// cannot be saved must never break a comparison that already succeeded.
class HistoryStore extends ChangeNotifier {
  HistoryStore._();

  /// The instance the app (and the screens) share.
  static final HistoryStore instance = HistoryStore._();

  static const String _recordsKey = 'history.records';
  static const String _sequenceKey = 'history.sequence';

  /// Newest records kept on disk.
  static const int maxRecords = 30;

  /// First id handed out is `SC-1001`.
  static const int _firstSequence = 1000;

  List<ComparisonRecord> _records = <ComparisonRecord>[];
  int _sequence = _firstSequence;
  bool _loaded = false;
  Future<void>? _loading;

  /// True once the first load attempt has finished (successfully or not).
  bool get isLoaded => _loaded;

  /// Saved records, newest first.
  List<ComparisonRecord> get records => List.unmodifiable(_records);

  int get count => _records.length;

  bool get isEmpty => _records.isEmpty;

  /// Loads the persisted history exactly once; later calls await the same
  /// attempt. Safe to call from `main`, from `initState` and from tests.
  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final int sequence = prefs.getInt(_sequenceKey) ?? _firstSequence;
      final String? raw = prefs.getString(_recordsKey);
      final List<ComparisonRecord> loaded = <ComparisonRecord>[];

      final Object? decoded = raw == null || raw.isEmpty ? null : jsonDecode(raw);
      if (decoded is List) {
        for (final Object? item in decoded) {
          if (item is! Map) continue;
          try {
            loaded.add(
              ComparisonRecord.fromJson(Map<String, dynamic>.from(item)),
            );
          } on FormatException {
            // Skip a single unreadable entry instead of losing the rest.
          }
        }
      }

      _records = loaded;
      _sequence = sequence < _firstSequence ? _firstSequence : sequence;
    } catch (_) {
      // No usable storage (unit tests, restricted platforms): start empty.
    }
    _loaded = true;
    notifyListeners();
  }

  /// Persists a finished comparison, assigning it the next id.
  ///
  /// Returns the stored record. Never throws.
  Future<ComparisonRecord> add(ComparisonRecord record) async {
    await ensureLoaded();
    final ComparisonRecord stored = record.id.isEmpty
        ? record.withId('SC-${_sequence + 1}')
        : record;
    if (record.id.isEmpty) _sequence += 1;

    _records = <ComparisonRecord>[
      stored,
      ..._records.take(maxRecords - 1),
    ];
    await _persist();
    notifyListeners();
    return stored;
  }

  /// Removes a single record (used by the detail screen).
  Future<void> remove(String id) async {
    await ensureLoaded();
    if (!_records.any((ComparisonRecord record) => record.id == id)) return;
    _records = _records
        .where((ComparisonRecord record) => record.id != id)
        .toList(growable: false);
    await _persist();
    notifyListeners();
  }

  /// Empties the history (profile screen "clear history").
  Future<void> clear() async {
    await ensureLoaded();
    if (_records.isEmpty && _sequence == _firstSequence) return;
    _records = <ComparisonRecord>[];
    await _persist();
    notifyListeners();
  }

  /// Bytes the saved history currently occupies on disk (approximate).
  int get storageBytes {
    if (_records.isEmpty) return 0;
    try {
      final String payload = jsonEncode(
        _records.map((ComparisonRecord record) => record.toJson()).toList(),
      );
      return utf8.encode(payload).length;
    } on Object {
      return 0;
    }
  }

  Future<void> _persist() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _recordsKey,
        jsonEncode(
          _records
              .map((ComparisonRecord record) => record.toJson())
              .toList(growable: false),
        ),
      );
      await prefs.setInt(_sequenceKey, _sequence);
    } catch (_) {
      // Best effort: the in-memory history still works for this session.
    }
  }

  /// Test hook: drop everything and allow a fresh load.
  @visibleForTesting
  void resetForTest() {
    _records = <ComparisonRecord>[];
    _sequence = _firstSequence;
    _loaded = false;
    _loading = null;
  }

  /// Test hook: install records without touching storage.
  @visibleForTesting
  void seedForTest(List<ComparisonRecord> records) {
    _records = List<ComparisonRecord>.unmodifiable(records);
    _loaded = true;
    _loading = Future<void>.value();
    notifyListeners();
  }
}
