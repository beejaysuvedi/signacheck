import '../services/signature_comparison.dart';
import 'captured_signature.dart';

/// Everything [ComparisonResultsScreen] needs, handed over when the
/// comparison screen pushes the results route.
class ComparisonArguments {
  const ComparisonArguments({
    required this.result,
    required this.signatureA,
    required this.signatureB,
  });

  /// The computed similarity report.
  final ComparisonResult result;

  /// The two signatures that were compared (for the side-by-side previews).
  final CapturedSignature signatureA;
  final CapturedSignature signatureB;
}
