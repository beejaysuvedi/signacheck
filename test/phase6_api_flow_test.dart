@TestOn('vm')
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart' hide ComparisonResult;
import 'package:image/image.dart' as img;
import 'package:signacheck/services/signature_api.dart';
import 'package:signacheck/services/signature_comparison.dart';

import 'helpers/labelled_test_set.dart';

/// Step 7 — Flutter → .NET flow.
///
/// Boots the real backend (`dotnet`), then drives it through the exact
/// client the comparison screen uses, with the same labelled fixture
/// images the before/after tables were produced from.
void main() {
  const int port = 5311;
  const String baseUrl = 'http://127.0.0.1:$port';

  late List<LabelledPair> pairs;
  late SignatureApi api;
  bool apiCreated = false;
  Process? process;
  final StringBuffer serverLog = StringBuffer();

  setUpAll(() async {
    pairs = buildLabelledTestSet(loadMineSign());
    api = SignatureApi(baseUrl: baseUrl);
    apiCreated = true;

    // Build once up front: running the DLL (instead of `dotnet run`)
    // keeps the test host from locking the build output and makes the
    // server a single process we can kill.
    final ProcessResult build = await Process.run(
      'dotnet',
      ['build', 'backend/SignaCheck.Api', '-v', 'q', '--nologo'],
      workingDirectory: _projectRoot(),
    );
    if (build.exitCode != 0) {
      fail('backend build failed:\n${build.stdout}\n${build.stderr}');
    }

    final Process server = await Process.start(
      'dotnet',
      [
        'backend/SignaCheck.Api/bin/Debug/net10.0/SignaCheck.Api.dll',
        '--urls',
        baseUrl,
      ],
      workingDirectory: _projectRoot(),
    );
    process = server;
    server.stdout.transform(utf8.decoder).listen(serverLog.write);
    server.stderr.transform(utf8.decoder).listen(serverLog.write);

    final DateTime deadline = DateTime.now().add(const Duration(minutes: 2));
    while (DateTime.now().isBefore(deadline)) {
      if (await api.isAvailable()) return;
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }

    fail('backend never became healthy:\n$serverLog');
  });

  tearDownAll(() async {
    if (apiCreated) api.close();
    final Process? server = process;
    if (server != null) {
      server.kill();
      await server.exitCode;
    }
  });

  group(
    'Flutter → .NET API flow',
    () {
      test('health endpoint reports a running OpenCvSharp', () async {
        expect(await api.isAvailable(), isTrue);
      });

      test('genuine pair → confident match with a usable overlay',
          () async {
        final LabelledPair pair = pairs.firstWhere((p) => p.genuine);
        final ComparisonResult result = await api.compare(
          pair.bytesA,
          pair.bytesB,
        );

        expect(result.similarity, greaterThanOrEqualTo(0.78));
        expect(
          result.verdict,
          anyOf(ComparisonVerdict.similar, ComparisonVerdict.verySimilar),
        );
        expect(result.differencePng, isNotEmpty);
        // PNG magic.
        expect(result.differencePng[0], 0x89);
        expect(result.differencePng[1], 0x50);
        // Frame metrics arrived and are sane.
        expect(result.aspectA, greaterThan(0));
        expect(result.aspectB, greaterThan(0));
      });

      test('different pair → verdict below the match zone', () async {
        final LabelledPair pair = pairs.firstWhere((p) => !p.genuine);
        final ComparisonResult result = await api.compare(
          pair.bytesA,
          pair.bytesB,
        );

        expect(result.similarity, lessThan(0.78));
        expect(result.verdict, ComparisonVerdict.different);
      });

      test('same request twice → identical similarity', () async {
        final LabelledPair pair = pairs.firstWhere((p) => !p.genuine);
        final ComparisonResult first = await api.compare(
          pair.bytesA,
          pair.bytesB,
        );
        final ComparisonResult second = await api.compare(
          pair.bytesA,
          pair.bytesB,
        );

        expect(second.similarity, first.similarity);
        expect(second.verdict, first.verdict);
        expect(
          base64Encode(second.differencePng),
          base64Encode(first.differencePng),
        );
      });

      test('blank image → ComparisonException(blank)', () async {
        final Uint8List white = _whitePng();
        final LabelledPair genuine = pairs.firstWhere((p) => p.genuine);

        await expectLater(
          api.compare(white, genuine.bytesB),
          throwsA(
            isA<ComparisonException>().having(
              (e) => e.code,
              'code',
              'blank',
            ),
          ),
        );
      });

      test('wrong format → ComparisonException(unsupported_format)',
          () async {
        final Uint8List text = Uint8List.fromList(
          utf8.encode('this is definitely not an image'),
        );
        final LabelledPair genuine = pairs.firstWhere((p) => p.genuine);

        await expectLater(
          api.compare(text, genuine.bytesB),
          throwsA(
            isA<ComparisonException>().having(
              (e) => e.code,
              'code',
              'unsupported_format',
            ),
          ),
        );
      });

      test('oversized header → ComparisonException(oversized)', () async {
        final Uint8List oversized = _oversizedHeaderPng();
        final LabelledPair genuine = pairs.firstWhere((p) => p.genuine);

        await expectLater(
          api.compare(oversized, genuine.bytesB),
          throwsA(
            isA<ComparisonException>().having(
              (e) => e.code,
              'code',
              'oversized',
            ),
          ),
        );
      });

      test('severely degraded capture → rescan_required with a reason',
          () async {
        final LabelledPair genuine = pairs.firstWhere((p) => p.genuine);
        final Uint8List blurred = blurImage(genuine.bytesA, 12);

        await expectLater(
          api.compare(blurred, genuine.bytesB),
          throwsA(
            isA<ComparisonException>()
                .having((e) => e.code, 'code', 'rescan_required')
                .having(
                  (e) => e.message,
                  'message',
                  allOf(contains('blurry'), isNotEmpty),
                ),
          ),
        );
      });

      test('backend unreachable → SignatureApiException for fallback',
          () async {
        final SignatureApi offline = SignatureApi(
          baseUrl: 'http://127.0.0.1:59999',
        );
        try {
          final LabelledPair genuine = pairs.firstWhere((p) => p.genuine);
          await expectLater(
            offline.compare(genuine.bytesA, genuine.bytesB),
            throwsA(isA<SignatureApiException>()),
          );
        } finally {
          offline.close();
        }
      });
    },
  );
}

/// Project root, wherever the test runner started from.
String _projectRoot() {
  Directory dir = Directory.current;
  while (true) {
    if (File('${dir.path}${Platform.pathSeparator}pubspec.yaml').existsSync() &&
        Directory('${dir.path}${Platform.pathSeparator}backend').existsSync()) {
      return dir.path;
    }
    final Directory parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('project root not found from ${Directory.current.path}');
    }
    dir = parent;
  }
}

Uint8List _whitePng() {
  final img.Image image = img.Image(width: 300, height: 150);
  img.fill(image, color: img.ColorRgb8(255, 255, 255));
  return Uint8List.fromList(img.encodePng(image));
}

/// A PNG whose IHDR claims 20000x20000 (over the 16384 px limit). The
/// header guard must reject it before any decoding happens — which is
/// exactly why no pixel data follows it.
Uint8List _oversizedHeaderPng() {
  final Uint8List png = _whitePng();
  png[16] = 0x00;
  png[17] = 0x00;
  png[18] = 0x4E;
  png[19] = 0x20; // width 20000
  png[20] = 0x00;
  png[21] = 0x00;
  png[22] = 0x4E;
  png[23] = 0x20; // height 20000
  return png;
}
