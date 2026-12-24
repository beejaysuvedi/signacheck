import 'dart:convert';
import 'dart:typed_data';

import '../services/signature_comparison.dart';
import 'captured_signature.dart';

/// One entry of the comparison history.
///
/// Records are persisted as JSON (see `HistoryStore`) and may carry small
/// JPEG previews of the two signatures plus the red/blue difference
/// overlay, so the history can show what was compared without keeping the
/// full-resolution captures around.
class ComparisonRecord {
  const ComparisonRecord({
    required this.id,
    required this.dateTime,
    required this.verdict,
    required this.similarity,
    required this.method,
    this.shapeDifference = 0,
    this.sizeDifference = 0,
    this.positionDifference = 0,
    this.engine = ComparisonRecord.onDeviceEngine,
    this.signatureA,
    this.signatureB,
    this.differencePng,
  });

  /// Human friendly identifier, e.g. "SC-1042". Assigned by the history
  /// store when the record is saved.
  final String id;
  final DateTime dateTime;

  /// How alike the two signatures looked (the same label the results
  /// screen shows).
  final ComparisonVerdict verdict;

  /// Visual similarity from 0 to 100.
  final double similarity;

  /// How the signatures were captured, e.g. "Drawn" or "Drawn + Uploaded".
  final String method;

  /// Difference metrics from 0 to 100 — low is good.
  final int shapeDifference;
  final int sizeDifference;
  final int positionDifference;

  /// Which engine produced the score ("On device" or "Cloud backend").
  final String engine;

  /// Label used when the comparison ran with the on-device engine.
  static const String onDeviceEngine = 'On device';

  /// Label used when the configured .NET backend produced the score.
  static const String cloudEngine = 'Cloud backend';

  /// Small JPEG previews (or null when previews are disabled / unavailable).
  final Uint8List? signatureA;
  final Uint8List? signatureB;

  /// The 256x128 red/blue difference overlay PNG, when kept.
  final Uint8List? differencePng;

  int get similarityPercent => similarity.round();

  bool get hasPreviews => signatureA != null && signatureB != null;

  /// Description of how the two inputs were captured, e.g. "Uploaded" when
  /// both slots used the same method, "Drawn + Scanned" when they differ.
  static String methodLabel(SignatureSource a, SignatureSource b) =>
      a == b ? a.label : '${a.label} + ${b.label}';

  /// Same record under a new [id] (the store assigns ids on save).
  ComparisonRecord withId(String newId) => ComparisonRecord(
    id: newId,
    dateTime: dateTime,
    verdict: verdict,
    similarity: similarity,
    method: method,
    shapeDifference: shapeDifference,
    sizeDifference: sizeDifference,
    positionDifference: positionDifference,
    engine: engine,
    signatureA: signatureA,
    signatureB: signatureB,
    differencePng: differencePng,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'dateTime': dateTime.toIso8601String(),
    'verdict': verdict.name,
    'similarity': similarity,
    'method': method,
    'shape': shapeDifference,
    'size': sizeDifference,
    'position': positionDifference,
    'engine': engine,
    if (signatureA != null) 'imageA': base64Encode(signatureA!),
    if (signatureB != null) 'imageB': base64Encode(signatureB!),
    if (differencePng != null) 'overlay': base64Encode(differencePng!),
  };

  /// Rebuilds a record from [toJson] output. Throws [FormatException] on
  /// anything unexpected — the history store skips records it cannot read
  /// instead of failing the whole list.
  factory ComparisonRecord.fromJson(Map<String, dynamic> json) {
    final Object? id = json['id'];
    final Object? dateTime = json['dateTime'];
    final Object? similarity = json['similarity'];
    if (id is! String ||
        id.isEmpty ||
        dateTime is! String ||
        similarity is! num) {
      throw const FormatException('Comparison record is incomplete.');
    }

    final String verdictName = (json['verdict'] as String?) ?? '';
    final ComparisonVerdict verdict = ComparisonVerdict.values
        .where((ComparisonVerdict value) => value.name == verdictName)
        .firstOrNull ?? ComparisonVerdict.similar;

    int percent(Object? value) => value is num ? value.round() : 0;

    return ComparisonRecord(
      id: id,
      dateTime: DateTime.tryParse(dateTime) ?? DateTime.now(),
      verdict: verdict,
      similarity: similarity.toDouble().clamp(0.0, 100.0),
      method: (json['method'] as String?) ?? '—',
      shapeDifference: percent(json['shape']),
      sizeDifference: percent(json['size']),
      positionDifference: percent(json['position']),
      engine: (json['engine'] as String?) ?? ComparisonRecord.onDeviceEngine,
      signatureA: _decode(json['imageA']),
      signatureB: _decode(json['imageB']),
      differencePng: _decode(json['overlay']),
    );
  }

  static Uint8List? _decode(Object? value) =>
      value is String && value.isNotEmpty ? base64Decode(value) : null;
}
