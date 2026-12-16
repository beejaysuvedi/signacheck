import '../models/comparison_record.dart';

/// Placeholder data used until the backend/comparison engine is wired in.
///
/// Everything returned here is clearly demonstration data.
abstract class PlaceholderData {
  static final List<ComparisonRecord> recentComparisons = [
    ComparisonRecord(
      id: 'SC-1042',
      dateTime: DateTime(2026, 12, 14, 10, 24),
      status: ComparisonStatus.highMatch,
      similarity: 92,
      method: 'Drawn',
    ),
    ComparisonRecord(
      id: 'SC-1041',
      dateTime: DateTime(2026, 12, 12, 16, 5),
      status: ComparisonStatus.possibleMatch,
      similarity: 74,
      method: 'Uploaded',
    ),
    ComparisonRecord(
      id: 'SC-1040',
      dateTime: DateTime(2026, 12, 9, 9, 48),
      status: ComparisonStatus.needsReview,
      similarity: 51,
      method: 'Drawn',
    ),
  ];

  /// Signed-in demo user shown on the dashboard and profile screen.
  static const String userName = 'Bijaya Subedi';
  static const String userEmail = 'bijaya.subedi@signacheck.app';
}
