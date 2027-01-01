# SignaCheck — Release-Readiness Report

**Date:** 2027-01-01
**Scope:** Final production-readiness pass following the completed ANR investigation and
real-device verification (see `FINAL_REPORT_ANR.md` for the full ANR record).
**Toolchain:** Flutter 3.44.2 (stable), Android Gradle/AGP via Flutter plugin, compileSdk 36.

---

## Verdict

> ### ❌ NOT READY for production release — 2 hard blockers (both build/release
> ### configuration, not application code).
>
> The **application itself is release-grade**: the ANR root cause is fixed and re-verified on
> the physical device, the full test suite is green (117 passed / 6 skipped / 0 failed, twice
> in a row), `flutter analyze` is clean, and the previously tested workflows show **zero ANRs**.
> The blockers are packaging/signing settings that must be changed before any store submission.

---

## 1. Remaining blockers

### BLOCKER 1 — Release build is signed with the Android **debug** certificate
- Evidence: `apksigner verify --print-certs app-release.apk` →
  `V2 Signer: certificate DN: C=US, O=Android, CN=Android Debug`
- `android/app/build.gradle.kts` line 30–32 still contains the Flutter template TODO:
  `signingConfig = signingConfigs.getByName("debug")` ("Signing with the debug keys for now").
- Google Play **rejects** debug-signed artifacts; sideload distribution with a shared debug key
  is unsafe (any machine's debug key can sign updates).
- **Required:** generate a release upload keystore (e.g. `keytool -genkey -v -keystore
  upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`), create
  `android/key.properties`, wire a `release` `signingConfig` in `build.gradle.kts`, keep the
  keystore **out of git**, then rebuild (`flutter build appbundle --release`).

### BLOCKER 2 — Placeholder application ID `com.example.signacheck`
- Evidence: `aapt2 dump badging` → `package: name='com.example.signacheck'`;
  `build.gradle.kts` line 18 still carries the template comment
  "TODO: Specify your own unique Application ID".
- `com.example.*` is the framework's sample namespace; it is unprofessional for a production
  listing, risks store-policy/branding rejection, and is trivially squattable.
- **Required:** pick the final reverse-domain ID (e.g. `np.signacheck.app` or the owner's real
  domain) and change `applicationId` **and** `namespace` together. Must happen **before first
  release** — changing it later would create an unrelated package (users could not update
  in place). Decide whether the dev/debug installs on the Samsung test device should be kept
  (a package rename means a fresh install).

### BLOCKER 3 (process) — Intended changes are not committed
- Working tree contains the two test fixes from this session
  (`test/camera_flow_test.dart`, `test/crop_evidence_test.dart`) and this report
  (`FINAL_REPORT_ANR.md`), plus pre-existing backend `bin/obj` churn left untouched as
  instructed. HEAD = `597af46`, **nothing pushed**.
- **Required:** approval to commit the test fixes + reports (and ideally a decision on the
  backend build-artifact churn — it does not belong in source control long-term).

---

## 2. What was verified in this pass (task-by-task)

| # | Task | Result |
|---|---|---|
| 1 | Investigate single failing `camera_flow` test | **Reproduced on demand under load** with exact stack: `pumpAndSettle timed out` inside `settle()` (`camera_flow_test.dart:35`), called from line 136 — after *Process signature*, which shows the indeterminate spinner while `SignatureProcessor.process` runs in an isolate. `settle()`'s fixed 250 ms `runAsync` window expires first under CPU load. |
| 2 | Regression vs flake | **Load-sensitive flake, not a regression.** The same run-series also exposed `crop_evidence_test.dart` failing once with `StateError: No element` at line 86 — same mechanism (fixed window expired before the crop isolate built `cropped-preview`). Production behaviour (spinner + isolate) is correct ANR-fix behaviour; the tests guessed a fixed delay. |
| 3 | Fix without weakening assertions / production changes | Both wait points now use the repo's condition-based `pumpUntil` helper (`test/helpers/async_helper.dart`, the pattern already used by `compare_helper.dart` and the earlier fixes). All `expect(...)` assertions unchanged; **zero production code touched**. |
| 4 | Full suite repeatedly | Run 3: **`+117 ~6` All tests passed!** · Run 4: **`+117 ~6` All tests passed!** (runs 1–2, before the fix, failed once each on the two flaky tests — the pre-fix baseline) |
| 5 | `flutter analyze` | **`No issues found!`** (post-fix) |
| 6 | Git history | HEAD `597af46` ← `2f7cf34` ← `80ce471` ← `0b18fe8`. All intended changes accounted for: production ANR fix (`enhanceInBackground` + `Isolate.run` in `history_store`/`signature_api`) in `80ce471`; hardening + `async_helper.dart` + 5 test adaptations in `2f7cf34`; final two test adaptations in `597af46`. Nothing pushed. Uncommitted: the 2 test fixes + reports (blocker 3). |
| 7 | Release APK/AAB config | See §3 below — **2 blockers found**. |
| 8 | `FINAL_REPORT_ANR.md` accuracy | Reviewed and updated: §3 now records the root-caused-and-fixed flake + two green suite runs; §5 marks the flakiness resolved; §6 records the uncommitted state and the live ANR re-confirmation. All device/test numbers cross-checked against `suite_run3/4.txt` and `logcat_anr_reconfirm.txt`. |
| 9 | No ANR on previously tested workflows | **Re-confirmed live on the device (14:43)**: logcat cleared → cold start → login → Upload Signature → gallery → 4000×3000 photo → *Use this signature*. UI probed responsive at +1.2 s and +3.2 s (uiautomator dumps ~2.7 s each), dashboard restored by +9 s, logcat shows **zero** `am_anr` / `ANR in` / `Input dispatching timed out` / `FATAL EXCEPTION` / skipped-frame markers (`logcat_anr_reconfirm.txt`). Matches the original fixed-build verification in `FINAL_REPORT_ANR.md` §4. |

## 3. Release configuration inspection (as-built)

| Property | Value | Assessment |
|---|---|---|
| Package / applicationId | `com.example.signacheck` | ❌ **Blocker 2** (placeholder) |
| Signing cert | `CN=Android Debug` (V2, SHA-256 `b0d5bbd1…`) | ❌ **Blocker 1** (debug key) |
| Release keystore / `key.properties` | Not present anywhere in repo (also not git-tracked — good) | ❌ needed for Blocker 1 |
| versionName / versionCode | `1.0.0` / `1` (pubspec `1.0.0+1`) | ✅ valid first release |
| minSdk / targetSdk / compileSdk | 24 / 36 / 36 | ✅ meets current Play target-API policy |
| App label | `SignaCheck` | ✅ |
| AAB artifact | **None built yet** (`build/app/outputs` has APKs only: release 56 MB @ 13:05, debug 142 MB) | ⚠️ build after Blocker 1 — `flutter build appbundle --release` |
| R8/minify/ProGuard rules | Not configured (Flutter defaults, no shrink) | ⚠️ optional: enables Play App Signing size/obfuscation review later; not a blocker |
| Permissions | `WRITE_EXTERNAL_STORAGE maxSdkVersion=28` only | ✅ acceptable legacy scoped permission |
| Release APK on device | Matches current `lib/` byte-for-byte (no `lib/` changes since build) | ✅ device verification applies to HEAD's code |

## 4. Non-blocking notes / hygiene

1. **Backend build artifacts in git** — `backend/SignaCheck.Api/bin|obj/**` churn appears in
   three commits and again in the working tree; `.vscode/launch.json` too. Recommend a
   `.gitignore` for `bin/`/`obj/` in a future cleanup (not part of this pass — unrelated
   changes were left untouched as instructed).
2. **Test-environment flakiness** — the Samsung device's USB mode drifts (MTP ↔ tethering) and
   the lock screen engages mid-session; plan for manual re-plugging/unlocking in future device
   runs. This affected test logistics only, never app behaviour.
3. **No CI** — suite/analyzer currently run locally; consider a pipeline gate (analyze + test)
   before release tagging.
4. **Versioning** — consider `1.0.0+1` is fine; ensure `versionCode` increments on every store
   upload (currently 1).
5. **Evidence set** preserved in `C:\Users\LENOVO\AppData\Local\Temp\opencode\`
   (`ANR_EVIDENCE_baseline.txt`, `logcat_*`, `suite_run*.txt`, baseline APK).

## 5. Path to production (ordered)

1. Resolve **Blocker 2** — choose final applicationId/namespace (one-way door; decide now).
2. Resolve **Blocker 1** — create upload keystore, wire `signingConfig`, keep secrets out of git.
3. Approve commit of the pending test fixes + reports (**Blocker 3**); ignore/commit decision
   for backend `bin/obj` churn.
4. `flutter build appbundle --release` → verify with `apksigner verify --print-certs`
   (must show the new release DN, **not** `Android Debug`) → install smoke-test on the device.
5. Optional hygiene: `.gitignore` for backend build output, CI gate, R8 review.

Once blockers 1–3 are cleared, SignaCheck is ready for its first production release.
