import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Result status of a single comparison.
///
/// NOTE: values are placeholders — no real signature verification runs yet.
enum ComparisonStatus {
  highMatch('High match', AppColors.success),
  possibleMatch('Possible match', AppColors.warning),
  needsReview('Needs review', AppColors.error);

  const ComparisonStatus(this.label, this.color);

  final String label;
  final Color color;
}

/// One entry of the comparison history.
class ComparisonRecord {
  const ComparisonRecord({
    required this.id,
    required this.dateTime,
    required this.status,
    required this.similarity,
    required this.method,
  });

  /// Human friendly identifier, e.g. "SC-1042".
  final String id;
  final DateTime dateTime;
  final ComparisonStatus status;

  /// Similarity score from 0 to 100 (demonstration data).
  final double similarity;

  /// How the signatures were captured, e.g. "Drawn" or "Uploaded".
  final String method;
}
