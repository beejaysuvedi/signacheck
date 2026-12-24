import 'package:flutter/material.dart';

import '../services/signature_comparison.dart';
import 'app_colors.dart';

/// Presentation colours for a [ComparisonVerdict].
///
/// The results screen, the dashboard, the history list, the record detail
/// and the reports breakdown all describe the same four outcomes, so the
/// colour of an outcome is defined exactly once — here.
extension VerdictStyle on ComparisonVerdict {
  /// Strong colour used for the pill, the score and the chart bars.
  Color get color => switch (this) {
    ComparisonVerdict.verySimilar => AppColors.success,
    ComparisonVerdict.similar => AppColors.primaryBlue,
    ComparisonVerdict.somewhatSimilar => AppColors.warning,
    ComparisonVerdict.different => AppColors.error,
  };

  /// Soft tint used behind [color] (chips, backgrounds).
  Color get softColor => switch (this) {
    ComparisonVerdict.verySimilar => AppColors.successSoft,
    ComparisonVerdict.similar => AppColors.primaryBlueSoft,
    ComparisonVerdict.somewhatSimilar => AppColors.warningSoft,
    ComparisonVerdict.different => AppColors.errorSoft,
  };

  /// Plain-language one-liner used on list rows and report legends.
  String get shortDescription => switch (this) {
    ComparisonVerdict.verySimilar => 'Shapes align closely',
    ComparisonVerdict.similar => 'Mostly the same shape',
    ComparisonVerdict.somewhatSimilar => 'Partially alike',
    ComparisonVerdict.different => 'Clearly different',
  };

  /// The "what this means" paragraph shown under a result.
  String get explanation => switch (this) {
    ComparisonVerdict.verySimilar =>
      'The two signatures align closely in shape, size and placement. '
          'Visual similarity alone never proves that a signature is genuine.',
    ComparisonVerdict.similar =>
      'The signatures share most of their shape and proportions, with a few '
          'differences worth a closer look.',
    ComparisonVerdict.somewhatSimilar =>
      'The signatures share some traits but differ noticeably. Treat this '
          'as a weak visual resemblance only.',
    ComparisonVerdict.different =>
      'The signatures look substantially different in shape or placement — '
          'very little of the ink overlaps after alignment.',
  };
}
