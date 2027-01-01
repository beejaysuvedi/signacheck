import 'dart:convert';
import 'dart:isolate';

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

  /// Bytes the persisted payload last occupied, measured by whichever
  /// isolate encoded or decoded it. Reading it is free: encoding the whole
  /// history on the UI thread (as a sync getter used to) janks every
  /// screen that shows it.
  int _storageBytes = 0;

  /// Serialises writes so two quick mutations can never encode — or write
  /// the same list twice — at the same time.
  Future<void> _pendingWrite = Future<void>.value();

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
      final String raw = prefs.getString(_recordsKey) ?? '';

      // Decoding runs in an isolate: the payload holds up to [maxRecords]
      // records with three base64 images each, and `jsonDecode` plus
      // `base64Decode` over that is far too much work for the thread that
      // is drawing the screen triggering the load. An empty history (the
      // fresh-install case) has nothing to decode, so it skips the spawn.
      final ({List<ComparisonRecord> records, int bytes}) decoded =
          raw.isEmpty
              ? (records: const <ComparisonRecord>[], bytes: 0)
              : await Isolate.run(() => decodeHistoryPayload(raw));

      _records = decoded.records;
      _storageBytes = decoded.bytes;
      _sequence = sequence < _firstSequence ? _firstSequence : sequence;
    } catch (_) {
      // No usable storage (unit tests, restricted platforms): start empty.
      _records = <ComparisonRecord>[];
      _storageBytes = 0;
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
  ///
  /// Free to read: the size is measured by the isolate that encodes the
  /// payload, never by encoding again on the UI thread.
  int get storageBytes => _storageBytes;

  /// Queues the write behind any write already in flight, so mutations
  /// are applied in order and only one encode runs at a time.
  Future<void> _persist() =>
      _pendingWrite = _pendingWrite.then<void>((_) => _write());

  Future<void> _write() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final List<ComparisonRecord> snapshot = List<ComparisonRecord>.unmodifiable(
        _records,
      );

      // Encoding happens in an isolate: three base64 images per record
      // times [maxRecords] records is a multi-millisecond payload, and it
      // used to run on the UI thread right as the results screen opened.
      // Clearing the history leaves nothing to encode, so that case
      // writes the empty list directly instead of spawning an isolate.
      final ({String payload, int bytes}) encoded = snapshot.isEmpty
          ? (payload: '[]', bytes: 2)
          : await Isolate.run(() => encodeHistoryPayload(snapshot));
      _storageBytes = snapshot.isEmpty ? 0 : encoded.bytes;

      await prefs.setString(_recordsKey, encoded.payload);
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
    _storageBytes = 0;
    _loaded = false;
    _loading = null;
    _pendingWrite = Future<void>.value();
  }

  /// Test hook: install records without touching storage.
  @visibleForTesting
  void seedForTest(List<ComparisonRecord> records) {
    _records = List<ComparisonRecord>.unmodifiable(records);
    _storageBytes = records.isEmpty ? 0 : encodeHistoryPayload(records).bytes;
    _loaded = true;
    _loading = Future<void>.value();
    notifyListeners();
  }
}

/// Decodes the persisted payload away from the UI thread.
///
/// Returns the records plus the payload's size in bytes, so the caller
/// never has to encode or measure it again on the thread that draws.
({List<ComparisonRecord> records, int bytes}) decodeHistoryPayload(
  String raw,
) {
  if (raw.isEmpty) {
    return (records: const <ComparisonRecord>[], bytes: 0);
  }

  final Object? decoded = jsonDecode(raw);
  final List<ComparisonRecord> loaded = <ComparisonRecord>[];
  if (decoded is List) {
    for (final Object? item in decoded) {
      if (item is! Map) continue;
      try {
        loaded.add(ComparisonRecord.fromJson(Map<String, dynamic>.from(item)));
      } on FormatException {
        // Skip a single unreadable entry instead of losing the rest.
      }
    }
  }
  return (records: loaded, bytes: utf8.encode(raw).length);
}

/// Encodes every record (base64 previews included) away from the UI
/// thread; see [decodeHistoryPayload].
({String payload, int bytes}) encodeHistoryPayload(
  List<ComparisonRecord> records,
) {
  final String payload = jsonEncode(
    records
        .map((ComparisonRecord record) => record.toJson())
        .toList(growable: false),
  );
  return (payload: payload, bytes: utf8.encode(payload).length);
}
