/// Asset paths in one place so a file can be moved without hunting
/// through the codebase.
abstract class AppAssets {
  /// The SignaCheck brand icon (1024x1024).
  static const String appIcon = 'assets/appicon.jpeg';

  /// Wordmark-free copy of the icon's artwork (signature + scan frame on a
  /// transparent canvas) used as the hero-card background mark.
  static const String appIconEmblem = 'assets/appicon_emblem.png';

  /// Photo of a handwritten signature, used as demo/upload sample data.
  static const String sampleSignature = 'assets/minesign.png';
}
