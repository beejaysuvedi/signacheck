# SignaCheck backend (.NET 10 + OpenCvSharp4)

ASP.NET Core service that runs the Phase 6 signature-comparison pipeline:
identical normalisation for both images → per-image quality gate →
calibrated scoring (shape-dominant, ink-only) → two-section feedback.

The Flutter app talks to it through `lib/services/signature_api.dart`.
Without a configured URL the app keeps using its on-device engine, so the
backend is optional.

## Run

```powershell
dotnet build SignaCheck.slnx
dotnet run --project SignaCheck.Api --urls http://localhost:5000
```

Point the app at it (Android emulator → host machine):

```powershell
flutter run --dart-define=SIGNACHECK_API_URL=http://10.0.2.2:5000
```

If the backend is unreachable the app silently falls back to the
on-device engine.

## Endpoints

### `GET /api/health`

```json
{ "status": "ok", "opencv": "4.14.0" }
```

### `POST /api/compare`

```json
{ "imageA": "<base64>", "imageB": "<base64>" }
```

Success (`200`):

```json
{
  "status": "ok",
  "similarity": 0.943,
  "similarityPercent": 94,
  "verdict": "Very similar",
  "confidence": "high",
  "subScores": { "shape": 96.8, "spacing": 99.3, "aspect": 98.9,
                 "size": 99.3, "stroke": 83.0, "components": 36.8,
                 "slant": 97.5 },
  "alignment": { "degrees": 0, "dx": 0, "dy": 0,
                 "chamfer": 0.46, "hausdorff90": 0.95 },
  "frame": { "aspectA": 3.1, "aspectB": 3.1,
             "centroidOffsetX": 0.0, "centroidOffsetY": 0.0,
             "sizeDelta": 0.007, "positionDelta": 0.01 },
  "feedback": {
    "scan": [],
    "handwriting": [ { "side": "AB", "text": "..." } ]
  },
  "overlayPng": "<base64 PNG 256x128>"
}
```

Quality gate refused the capture (`422`):

```json
{
  "status": "rescan_required",
  "rescanReason": "Image is too blurry to compare (sharpness 1.0, at least 2.0 is needed).",
  "quality": { "a": [ { "side": "A", "code": "blur", "message": "...",
                         "value": 1.0, "threshold": 2.0 } ], "b": [] },
  "feedback": { "scan": [ { "side": "A", "text": "..." } ],
                "handwriting": [] }
}
```

Bad input (`400`, or `422` for `blank`) — same codes as the Flutter
engine: `empty`, `unreadable`, `unsupported_format`, `oversized`,
`blank`.

## Calibration (why the numbers are what they are)

Measured on the labelled set exported by
`flutter test test/phase6_export_fixtures_test.dart` into
`SignaCheck.Tests/Fixtures` (14 genuine + 12 clearly different pairs):

* genuine pairs score **82.0 – 100**, different pairs **15.8 – 74.0**
* match threshold **78** (midpoint of the gap), "very similar" **90**,
  "somewhat similar" **55**; confidence is "medium" within 6 points of
  the threshold
* shape (skeleton chamfer after a bounded ±10°/±4 px search) carries
  weight 0.48 and the overall score can never exceed `shape + 15`, so a
  strong shape mismatch cannot be rescued by the secondary terms
* every term is computed from ink only — blank space can never raise a
  score (covered by `SeparationTests`)

Thresholds are enforced by `SeparationTests`, `QualityGateTests` and
`ApiIntegrationTests`; run them with:

```powershell
dotnet test SignaCheck.Tests
```
