import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'signature_comparison.dart';

/// Client for the SignaCheck .NET backend (`POST /api/compare`).
///
/// The response is mapped onto the same [ComparisonResult] the on-device
/// engine produces, so the results screen does not care which engine ran.
/// Server-side failures are rethrown as [ComparisonException] with the
/// same codes the local engine uses (`empty`, `unreadable`,
/// `unsupported_format`, `oversized`, `blank`) plus `rescan_required`
/// when the backend's quality gate refuses to score a capture.
///
/// Only transport failures (server down, timeout) are surfaced as
/// [SignatureApiException]; callers that want to keep working offline
/// catch it and fall back to the on-device engine.
class SignatureApi {
  SignatureApi({
    required this.baseUrl,
    this.username,
    this.password,
    HttpClient? client,
  }) : _client = client ?? HttpClient();

  /// Base URL of the backend, e.g. `http://10.0.2.2:5000` (Android
  /// emulator) or `http://192.168.1.20:5000` (LAN machine).
  final String baseUrl;

  /// Optional HTTP Basic credentials, passed as
  /// `--dart-define=SIGNACHECK_API_USER=...` /
  /// `--dart-define=SIGNACHECK_API_PASS=...` at build/run time. Null
  /// (the default) sends no `Authorization` header, which is what an
  /// open backend or the on-device fallback expects.
  final String? username;
  final String? password;

  final HttpClient _client;

  /// Generous: a comparison involves two OpenCV pipelines on the server.
  static const Duration requestTimeout = Duration(seconds: 60);

  static const Duration healthTimeout = Duration(seconds: 2);

  Uri get _compareUri => Uri.parse(
    '${baseUrl.replaceAll(RegExp(r'/+$'), '')}/api/compare',
  );

  Uri get _healthUri =>
      Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}/api/health');

  /// True when the backend answers `/api/health`. Never throws.
  Future<bool> isAvailable() async {
    try {
      final HttpClientRequest request = await _client
          .getUrl(_healthUri)
          .timeout(healthTimeout);
      final HttpClientResponse response =
          await request.close().timeout(healthTimeout);
      await response.drain<void>();
      return response.statusCode == HttpStatus.ok;
    } on IOException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  /// Compares two signature images through the backend.
  ///
  /// Throws [ComparisonException] for anything the server rejected
  /// (including `rescan_required`) and [SignatureApiException] when the
  /// server could not be reached at all.
  Future<ComparisonResult> compare(Uint8List imageA, Uint8List imageB) async {
    final Object? decoded;
    final int status;
    try {
      final HttpClientRequest request = await _client.postUrl(_compareUri);
      request.headers.contentType = ContentType.json;
      final String? user = username;
      final String? pass = password;
      if (user != null && pass != null) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Basic ${base64Encode(utf8.encode('$user:$pass'))}',
        );
      }
      // Two full-size images become megabytes of base64; building the body
      // in an isolate keeps the UI thread free while the request is
      // prepared (and the write itself is a stream, never a blocking send).
      final String body = await Isolate.run(
        () => encodeCompareBody(imageA, imageB),
      );
      request.write(body);
      final HttpClientResponse response =
          await request.close().timeout(requestTimeout);
      status = response.statusCode;
      final String text = await utf8.decoder.bind(response).join();
      decoded = text.isEmpty
          ? null
          : await Isolate.run(() => decodeJson(text));
    } on TimeoutException {
      throw const SignatureApiException(
        'The comparison service did not answer in time.',
      );
    } on IOException catch (error) {
      throw SignatureApiException(
        'The comparison service could not be reached '
        '(${error.runtimeType}).',
      );
    } on FormatException {
      throw const SignatureApiException(
        'The comparison service returned a malformed response.',
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw const SignatureApiException(
        'The comparison service returned a malformed response.',
      );
    }

    final String? serverStatus = decoded['status'] as String?;

    if (status == HttpStatus.ok && serverStatus == 'ok') {
      return _mapResult(decoded);
    }

    if (serverStatus == 'rescan_required') {
      throw ComparisonException(
        'rescan_required',
        (decoded['rescanReason'] as String?) ??
            'One of the captures is not usable — please retake it.',
      );
    }

    // Error shape: {code, message}.
    throw ComparisonException(
      (decoded['code'] as String?) ?? 'unreadable',
      (decoded['message'] as String?) ??
          'The comparison failed (HTTP $status).',
    );
  }

  /// Closes the underlying connection pool.
  void close() => _client.close(force: true);

  Future<ComparisonResult> _mapResult(Map<String, dynamic> json) async {
    final Map<String, dynamic> subScores =
        json['subScores'] as Map<String, dynamic>? ?? <String, dynamic>{};
    final Map<String, dynamic> frame =
        json['frame'] as Map<String, dynamic>? ?? <String, dynamic>{};
    final String? overlay = json['overlayPng'] as String?;
    if (overlay == null || overlay.isEmpty) {
      throw const SignatureApiException(
        'The comparison service returned no difference overlay.',
      );
    }

    double read(Map<String, dynamic> map, String key, double fallback) {
      final Object? value = map[key];
      return value is num ? value.toDouble() : fallback;
    }

    final double shape = read(subScores, 'shape', 0) / 100;
    final double size = read(subScores, 'size', 0);

    return ComparisonResult(
      similarity: read(json, 'similarity', 0),
      shapeScore: shape,
      sizeDelta: frame.containsKey('sizeDelta')
          ? read(frame, 'sizeDelta', 0)
          : 1 - size / 100,
      positionDelta: read(frame, 'positionDelta', 0),
      aspectA: read(frame, 'aspectA', 0),
      aspectB: read(frame, 'aspectB', 0),
      centroidOffsetX: read(frame, 'centroidOffsetX', 0),
      centroidOffsetY: read(frame, 'centroidOffsetY', 0),
      // The overlay is another base64 blob of a full-size image: decode it
      // off the UI thread like the request body.
      differencePng: await Isolate.run(() => decodeOverlay(overlay)),
      verdictOverride: _verdict(json['verdict'] as String?),
    );
  }

  /// Backend verdict label → on-device enum. The labels are the four the
  /// results screen renders; anything else falls back to deriving the
  /// verdict from the similarity (the [ComparisonResult] default).
  static ComparisonVerdict? _verdict(String? label) => switch (label) {
    'Very similar' => ComparisonVerdict.verySimilar,
    'Similar' => ComparisonVerdict.similar,
    'Somewhat similar' => ComparisonVerdict.somewhatSimilar,
    'Different' => ComparisonVerdict.different,
    _ => null,
  };
}

/// The backend could not be reached or answered something unparseable.
/// Distinct from [ComparisonException] so callers can fall back to the
/// on-device engine instead of showing an error.
class SignatureApiException implements Exception {
  const SignatureApiException(this.message);

  final String message;

  @override
  String toString() => 'SignatureApiException: $message';
}

// ---------------------------------------------------------------------------
// Isolate entry points
//
// Encoding and decoding megabytes of base64 on the UI thread stalls the
// frame the request is fired from; each of these is a pure function of its
// arguments, so it can run in an isolate on its own.
// ---------------------------------------------------------------------------

/// JSON body for `POST /api/compare`: both images base64-encoded.
String encodeCompareBody(Uint8List imageA, Uint8List imageB) =>
    jsonEncode(<String, String>{
      'imageA': base64Encode(imageA),
      'imageB': base64Encode(imageB),
    });

/// Parses a compare-response body (or `null` for an empty one).
Object? decodeJson(String text) => jsonDecode(text);

/// Turns the base64 difference overlay back into PNG bytes.
Uint8List decodeOverlay(String overlay) => base64Decode(overlay);
