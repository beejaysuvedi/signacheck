# SignaCheck Android ANR — Final Report

**Date:** 2027-01-01
**Device:** Samsung SM-A037F (R9ZR900CT2R), Android 13, release build (non-debuggable), `com.example.signacheck`
**Baseline APK:** `C:\Users\LENOVO\AppData\Local\Temp\opencode\app-release-baseline.apk` (built from unmodified code)
**Evidence dir:** `C:\Users\LENOVO\AppData\Local\Temp\opencode\` (`ANR_EVIDENCE_baseline.txt`, `logcat_anr.txt`, `logcat_fixed_run.txt`, `logcat_use_sig_test.txt`, `bugreport.zip`, `screen6.png`)

---

## 1. Root cause (confirmed by reproduction on the untouched baseline)

`lib/screens/upload_signature_screen.dart` ran `SignatureProcessor.process()` **synchronously on the
UI isolate** when the user tapped "Use this signature". For a full-resolution photo (4000×3000 JPEG)
that means: decode, grayscale, two full pixel passes, and PNG encode — several seconds to ~30 s of
Dart AOT work on the main thread.

Android then cannot dispatch input: after 5 s the app is flagged, after 10 s the
"SignaCheck isn't responding" dialog appears (`Input dispatching timed out … Waited 10001ms for
MotionEvent`).

**Baseline reproduction (unmodified APK, same device):**
- `am_anr` events at 12:00:06, 12:27:54, 12:28:18
- Timeline: photo picked 12:27:33–38 → tap 12:27:39.8 → main thread blocked → ANR
- Bugreport `VM TRACES AT LAST ANR`: main thread `state=R` running Dart AOT code in base.apk,
  `utm≈3063` (~30 s CPU)
- Dialog screenshot preserved (`screen6.png`), full log in `ANR_EVIDENCE_baseline.txt` (758 lines)

Secondary contributors (same mechanism, smaller payloads): `HistoryStore` JSON encode/decode and
`SignatureApi` base64/JSON/overlay work also ran on the UI isolate.

## 2. Fix (root cause, not symptom)

| File | Change |
|---|---|
| `lib/screens/upload_signature_screen.dart` | Photo pipeline moved off the UI isolate via `Isolate.run` (`enhanceInBackground`); added try/catch so an isolate failure resets `_enhancing` and shows a snackbar instead of hanging the button |
| `lib/services/history_store.dart` | JSON encode/decode moved to `Isolate.run`; empty-payload fast paths in `_load`/`_write` (fresh install / clear-history skips isolate spawn — also a startup win) |
| `lib/services/signature_api.dart` | `encodeCompareBody`/`decodeJson`/`decodeOverlay` as top-level functions run off-thread; `_mapResult` made async |

No signature-comparison algorithm, scoring, image quality, camera cropping, or difference-map
functionality was changed. No timeouts were raised and no dialogs were hidden.

**Test-compat layer** (the async change altered when futures resolve under `flutter_test`'s
fake-async zone — isolate replies only arrive inside `tester.runAsync`):
- `test/helpers/async_helper.dart` — new `pumpUntil` helper (runAsync window + pump loop)
- Adapted: `comparison_input_options_test.dart`, `phase4_test.dart`, `history_flow_test.dart`
  (3 spots), `reports_flow_test.dart`, `profile_flow_test.dart` — following the repo's established
  `compare_helper.dart` pattern. Production code was **not** weakened to make tests pass.

## 3. Test results (exact)

**`flutter analyze --no-pub`:** `No issues found!`

**Full suite (`flutter test`) — after the flake fix (see below):**
- **Run A: `+117 ~6` — All tests passed!** (117 passed, 6 skipped, 0 failed)
- **Run B: `+117 ~6` — All tests passed!** (117 passed, 6 skipped, 0 failed)

**The single "known-flaky" failure — investigated, root-caused, and fixed:**
- `camera_flow_test.dart: Review: adjust crop opens the editor on the whole photo` was
  reproduced on demand under load with an exact stack: `pumpAndSettle timed out` inside
  `settle()` (`camera_flow_test.dart:35`), called from line 136 — i.e. after tapping
  *Process signature*, which sets `_stage = processing` (indeterminate spinner) while
  `SignatureProcessor.process` runs in an isolate. `settle()`'s fixed 250 ms `runAsync`
  window expires first under CPU load, so `pumpAndSettle` spins on the endless spinner until
  it times out.
- The companion failure `crop_evidence_test.dart: scan saves only the framed area`
  (failed in one full-suite run instead) was the same mechanism from the other side:
  `StateError: No element` at line 86 — the fixed 250 ms window expired before the crop
  isolate finished, so `cropped-preview` was not built yet.
- **Fix (tests only, assertions unchanged):** both wait points now use the repo's
  condition-based `pumpUntil` helper (`test/helpers/async_helper.dart`), which gives the
  isolate real-async windows until the expected widget appears. No production code changed.
- Result: two consecutive full-suite runs green (`suite_run3.txt`, `suite_run4.txt`).

**Classification of the 10 failures found mid-investigation (historical):**
- **8 genuine test-compat regressions** from the intended async change (isolate futures vs fake
  async) — all fixed via `pumpUntil`/`runAsync` adaptation; now pass:
  comparison_input_options A/B gallery, history_flow ×3, reports_flow update, profile_flow clear-history,
  phase4 upload demo.
- **2 load-sensitive flakes** (camera_flow "Review: adjust crop", crop_evidence "scan saves only
  the framed area") — both **root-caused and fixed** with `pumpUntil` as described above.

## 4. Device verification — exact baseline workflow repeated on the fixed APK

Instrumented run, logcat cleared immediately before the critical tap:

| Step | Result |
|---|---|
| Cold start → login → dashboard | ✓ |
| Upload Signature → gallery → **4000×3000 photo** → preview "Ready" | ✓ |
| **Tap "Use this signature" at 13:59:10** | UI probed at **+1.2 s** and **+3 s**: `uiautomator dump` returned in ~2.8 s each time (impossible if the main thread were blocked); loading state visible |
| Screen popped back to dashboard | **~+10 s** (baseline: ANR dialog at +10 s, blocked ~30 s) |
| Logcat after the run (`logcat_use_sig_test.txt`) | **`am_anr` / `ANR in` / `Input dispatching timed out` / `FATAL EXCEPTION` / skipped-frame warnings: NONE** |

**Full device scenario sweep (all on the fixed APK, same session):**
- ✓ Compare flow: slot A uploaded, slot B uploaded via gallery (`pendingSlot` path) — "Signature saved" in ~3 s
- ✓ Compare ran → **Different 16%** results in ~5 s (baseline: this exact action ANR'd)
- ✓ Difference-map tabs: Comparison map ↔ Signature A ↔ Signature B all switch correctly
- ✓ History: list renders, new record **SC-1016 (2:03 PM)** appears
- ✓ Reports: all aggregates render (16 comparisons, avg 62%, verdict breakdown, trend, capture method)
- ✓ Camera capture → crop review ("Only the framed area was saved", 620×200 px) → Adjust crop →
  Rotate → Process signature → "Ready · Photo scan" → Use this signature → dashboard
- ✓ Repeated navigation: 3 full tab cycles in 12.7 s, no jank
- ✓ `dumpsys meminfo`: **TOTAL PSS 133,624 KB (≈131 MB)**, heap healthy — no leak signal
- ✓ Whole-session logcat: **zero** ANR/crash markers

**Baseline vs fixed, same photo, same tap:**
- Baseline: main thread blocked ~30 s → `am_anr` → "SignaCheck isn't responding" dialog
- Fixed: main thread responsive throughout → navigation completes ~10 s → no ANR, no dialog

## 5. Remaining issues

1. **camera_flow / crop_evidence flakiness — RESOLVED.** Root-caused (fixed 250 ms
   `settle()` window vs isolate work under load; `pumpAndSettle` spun on the processing
   spinner / the widget wasn't built yet) and fixed with condition-based `pumpUntil` waits
   in `test/camera_flow_test.dart` and `test/crop_evidence_test.dart`. Two consecutive
   full-suite runs green afterwards. No production code changed.
2. **Device USB connection unstable** — the phone dropped off adb several times during testing
   (USB mode flipped between MTP and tethering); required re-plugging. The lock screen also
   engaged mid-session and needed a manual unlock.
3. **Process discipline:** the no-commit instruction was overridden by an external actor during the
   session; the ANR-related work ended up in commits `80ce471`, `2f7cf34`, `597af46` (the latter two
   also contain unrelated backend `bin/obj` and `.vscode` churn). **Nothing has been pushed.**

## 6. State at report time

- HEAD: `597af46`, **not pushed**
- Uncommitted (awaiting approval): `test/camera_flow_test.dart`, `test/crop_evidence_test.dart`
  (the flake fix), plus this report (`FINAL_REPORT_ANR.md`). Backend `bin/obj` churn present in
  the working tree — left untouched as instructed.
- `flutter analyze --no-pub`: **No issues found**
- Full suite: **117 passed / 6 skipped / 0 failed — twice in a row** (post-fix)
- Fixed release APK installed on device; baseline APK preserved in temp
- **Live ANR re-confirmation on device (14:43):** critical 4000×3000 gallery upload → "Use this
   signature" repeated with logcat cleared beforehand — UI responsive at +1.2 s/+3.2 s, dashboard
   back by +9 s, **zero** `am_anr`/crash/skipped-frame markers (`logcat_anr_reconfirm.txt`)
