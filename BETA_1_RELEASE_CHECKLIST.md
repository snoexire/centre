# Centre Beta 1 release checklist

## CURRENT — local-only restoration

- [x] Recoverable pre-edit snapshot outside tree: `/tmp/Centre-before-local-only-20261124-235052`; includes project/Git/index, staged/unstaged patches, untracked/ignored project files. No personal app stores included.
- [x] Removed Firebase package/products/pins, initialization/configuration, contribution UI, remote catalog hooks and Firebase tests/tooling. No unrelated dependencies existed. Cloud documentation below is **historical**, not active release guidance.
- [x] Preserved editing, bundled places, categories/grocery rules, approval/notification/import behavior, original Shortcut, noauthors@gmail.com and draft local-only legal screens. Schema, stores, signing/team/bundle/version unchanged; user caches untouched and unused.
- [x] Canonical/default package resolution (no packages), build-for-testing and normal Debug passed. **GUI full suite passed:71 definitions/122 executions,0 failures/skips/not-run**, no runtime warnings. No isolated package-directory workaround and no owner test rerun needed.
- [x] Generic iOS Release passed with default directories/existing signing. Debug/Release bundles have no cloud resources/modules/routes; Release admin labels absent.
- [x] Known disposable-simulator launch, bundled CUHK picker and existing synthetic expense edit/save/reopen passed; amount/payment method/date preserved. Normal legal/contact/setup entries retained and cloud routes absent. Evidence in [current local-only handoff](CODEX_HANDOFF_LOCAL_ONLY_BETA_1.txt).
- [ ] Remaining owner/legal, physical-device/Shortcut/notification/permission, migration/on-disk failure and TestFlight membership/distribution-signing gates remain. No archive/upload/distribution authorized.

Use [CODEX_HANDOFF_LOCAL_ONLY_BETA_1.txt](CODEX_HANDOFF_LOCAL_ONLY_BETA_1.txt) for current evidence and limitations. Previous cloud counts/activation procedures below are retained only as history.

---

## HISTORICAL FIREBASE WORK — ABANDONED FOR BETA 1

## Current verified local candidate — successful owner run, 24 November 2026

- [x] Existing owner log/result independently inspected, **no rerun**: `/tmp/CentreFirebase-native-host-fix-75185y7u.log` and `/tmp/CentreFirebase-native-emulators-20261124-232624-204548.xcresult`. **91 definitions across11 suites /142 executions passed;0 failed,0 skipped,0 expected failures; no runtime warnings.** Reconciliation91−11+62=142.
- [x] `nativeSDKRoundTrip()` explicitly passed in3.848s, including its later strict catalog/cache and SDK-offline/in-memory expense checks. Full unconditional path reviewed; no hidden successful early return. Policy-before-auth, SDK submission, pending-access/update/duplicate denials verified on **local demo emulators only**.
- [x] Existing build-for-testing, Debug/Release and **49-pass rules suite** evidence remains valid; no unchanged successful check repeated. Rules not deployed; Debug/Release all four flags false, metadata/pin/signing/Shortcut preserved.
- [x] Analysis-only next provenance slice and exact activation/TestFlight owner actions documented at top of [handoff](CODEX_HANDOFF_FIREBASE_BETA_1.txt). No migration or Shortcut change implemented.
- [ ] GUI package reload/build unverified. Physical-device/Release layouts, real Shortcut/permissions/notifications/cold launch, existing-store migration and real on-disk save-failure fixture remain unverified; annotation ambiguity persists. Prior disposable-simulator checks retain their limited scope.
- [ ] **Live Firebase:** separately approve/verify trustworthy payment-location provenance, actual production Anonymous configuration, campus coverage, privacy/retention/deletion and abuse controls; then separately authorize tested-rules deployment, manual approved publication, build activation and minimal live verification. Keep current gates off.
- [ ] **External TestFlight:** resolve paid enrollment, confirm app/team/access and distribution signing, choose unused build>2, complete remaining device/data/privacy/beta-review requirements; separately authorize archive/export/upload/distribution. Existing development archive is not upload-ready.

Prior failures and partial summaries below are historical. No further unchanged native/full-suite rerun is needed. **Local verification complete within scope; cloud activation and distribution remain blocked.**

## Historical host/SSL fixture correction — after 23:04 owner rerun

- [x] Full owner log/result inspected: **90/91 definitions,141/142 executions passed;1 failed,0 skipped**, overall exit65. Two runtime warnings. Repeated native test name is not two failures; “71 tests in9 suites” is a resumed subset, not full-suite success.
- [x] Exact cause: fixture assigned SSL=false with default host; SDK threw `FIRIllegalStateException` during initialization, crashed and runner relaunched. **No native scenario requests or later checks ran. TLS connectivity remains unverified.**
- [x] Test-only fix assigns loopback host and SSL=false together before applying settings. Assertions/rules/production behavior preserved; no PTY retries or broader finishing.
- [x] Affected tests built once: **PASS exit0**, no warnings/errors found; `/tmp/centre-native-host-order-build-for-testing.log`. Runtime verification remains pending.
- [ ] Owner full-suite rerun required. Use the **single automatic-diagnostics Terminal command at the top of the handoff**; it prints fresh log/result paths and exit status, and failure details automatically. All flags false; other gates unchanged.

## Previous bounded integration fix — 24 November 2026

- [x] Independently inspected owner result `/tmp/CentreFirebase-native-emulators-20261124-225410-537631.xcresult`: **90/91 definitions passed; 141/142 executions passed; 1 failed, 0 skipped**. Real assertion failure, not PTY.
- [x] Identified exact cause from exported SDK diagnostics: policy server read attempted TLS against plaintext loopback Firestore (`Unavailable / SSL WRONG_VERSION_NUMBER`), before Auth/create. Pinned SDK `useEmulator` sets host only.
- [x] Test-only correction: explicitly disable SSL in validated named-app loopback fixture, require expected host/plaintext settings, retain success assertion with status/events diagnostics. Build-for-testing passed (exit0); no production/rules/validation changes.
- [ ] Owner rerun required. The native scenario aborted at missing Auth user; pending-document, catalog and offline/expense checks **did not run**. Do not claim their pass or the fix verified from compilation.
- [ ] Use the **single complete-output/exit-preserving Terminal command** at the top of [the Firebase handoff](CODEX_HANDOFF_FIREBASE_BETA_1.txt); preserve its fresh log and result bundle. No repeated PTY-blocked assistant execution.
- [ ] Broader finishing remains on hold until integration passes. All production flags false; GUI, provenance, security/legal, device/regression and distribution gates unchanged. No deployment, live cloud calls, archive, signing/pin/store/Shortcut changes or publication.

## Previous native-SDK emulator checkpoint — 24 November 2026, ~22:49 HKT

- [x] Added isolated named-app native-SDK fixture for **demo-centre-beta** Auth9098 + Firestore8088. Explicit loopback config required before SDK requests; missing configuration fails closed. Production consent/provenance and all four false flags unchanged.
- [x] Final build-for-testing, normal Debug and generic iOS Release builds passed (exit 0); configuration-runner syntax/fail-closed checks passed. No signing, bundle ID, dependency pins, stores or admin UI changed.
- [x] Existing security-rule regression tests reran: **49 passed, 0 failed, 0 skipped**; rules unchanged and not deployed.
- [ ] **Native integration and current full suite execution:** attempted once with both local emulators; runner failed before tests with known PTY/EPERM. **0 tests executed**; one synthetic launch error. Native assertions are compiled, not passed. Previous owner-Terminal 89 definitions /140 executions applies to the prior candidate only.
- [ ] Owner run, working directory `/Users/anvaykemkar/Documents/Centre/FirebaseRulesTests`: `node /tmp/centre-firebase-npm/package/bin/npm-cli.js run test:native`. This starts both emulators, builds and runs the full suite with native scenario explicitly enabled; retain printed result bundle/output. No equivalent assistant launch retries.
- [ ] GUI package issue remains unresolved. Cloud provenance, security/legal, real-device/regression and distribution gates unchanged. No archive, live auth/submission, deployment, publication, upload or distribution.

The [Firebase handoff](CODEX_HANDOFF_FIREBASE_BETA_1.txt) records changed files, intended native assertions, exact commands/logs and remaining limitations. Emulator startup and JS rules passing do **not** establish a native SDK pass.

## Previous Firebase recovery checkpoint — 24 November 2026

This section supersedes the historical local-only results below for the changed candidate. Recovery changed documentation only; existing source and mixed Git state were preserved.

| Gate | Current evidence |
| --- | --- |
| CLI package resolution | Passed, isolated and default directories; one Firebase 13.2.0 reference, Core/Auth/Firestore products only. |
| Open Xcode workspace | Still fails with missing Firebase products. Correct project is open; IDE retains earlier artifact-download errors despite passing CLI resolution. GUI reload/build not yet verified. |
| Build for testing | Passed, exit 0; current app and test targets compile. |
| Actual Swift test execution | **PASS in owner macOS Terminal, ~22:36 HKT; exit 0 / TEST SUCCEEDED.** 89 test definitions across 10 suites; 11 parameterized tests produced 62 runs, giving **140 executions** (89 − 11 + 62). Zero failed, skipped or expected failures; no runtime warnings. Result bundle independently verified. Earlier assistant-runner PTY failures remain historical. |
| Normal Debug build | Passed, exit 0. |
| Generic iOS Release build | Passed, exit 0, existing development signing. No archive created. |
| Disabled-cloud simulator checks | Passed scoped checks on the known disposable simulator: honest unavailable state, bundled catalog, contact/legal text and synthetic local expense save. No real cloud/device automation pass. |
| Firestore rule tests | **49 passed, 0 failed, 0 skipped**, local demo emulator; exact rules **not deployed**. |
| Production cloud | All four gates false in Debug and Release bundles. No live auth/upload/catalog publishing. Anonymous provider console status unverified. |
| Distribution | Blocked: paid Apple Developer enrollment has an owner-reported Apple error; distribution signing/export and external TestFlight review remain required. |

- [x] Verified bundled Firebase project `centre-beta` and bundle ID `com.anvaykemkarpersonalteam.Centre`; signing unchanged, no Analytics product.
- [x] Inspected actual preserved two-action Shortcut artifact; **no simplification**. Runtime behavior remains unverified. Current Location is not trustworthy payment-time provenance; existing records deliberately cannot submit.
- [x] Real feedback/privacy/deletion contact **noauthors@gmail.com** appears in draft legal/help screens.
- [x] Owner-Terminal full-scheme test execution passed for this candidate; preserved `/tmp/CentreFirebase-owner-terminal-tests.xcresult`. These are **89 definitions / 140 executions**, not 140 distinct definitions.
- [ ] Reload the GUI package state and verify a GUI build. The owner-Terminal pass does not fix or verify the open Xcode GUI. Exact instructions and the successful command are in the [Firebase handoff](CODEX_HANDOFF_FIREBASE_BETA_1.txt).
- [ ] Review separately before cloud activation: trustworthy payment-location contract, approved campus coverage, Anonymous provider configuration, rules, abuse/billing controls, retention/deletion procedure and final owner/legal approval. **No approved 30-day retention or automatic deletion exists.** Keep collection disabled.
- [ ] Preserve outstanding Shortcut/device/notification/permission, existing-store migration, annotation ambiguity and actual on-disk save-failure checks.
- [ ] Monitor one unreproduced suggestion-sheet dismissal observed during the disposable-simulator check.
- [ ] Before a future upload, choose an unused build number greater than current **1.0 (2)**: **3 if unused**, otherwise next available. Confirm membership and distribution signing; the local development archive is not upload-ready.
- [ ] No archive authorized in this documentation-only update; no commit/tag/push/deployment/live auth/submission/catalog publication/upload/distribution authorized. All other gates remain unchanged.

Current exact commands, logs, result bundles, schemas, tested rules/hash, manual owner publication procedure and blockers: [CODEX_HANDOFF_FIREBASE_BETA_1.txt](CODEX_HANDOFF_FIREBASE_BETA_1.txt).

**Swift test execution passes in owner Terminal. GUI package verification remains unresolved; cloud activation, remaining device/regression checks and external TestFlight remain blocked.**

## Historical local-only Beta 1 candidate

The following records the earlier candidate. Its missing-contact/Shortcut statements and test/archive results are historical; use the current section above for Firebase work.

- [x] Confirmed the latest handoffs against source; preserved existing editing, import and approval behavior.
- [x] Added offline draft Beta Terms and Privacy in Control panel, plus Centre Beta 1 and bundle-derived version **1.0 (2)**.
- [x] Clarified Payment Setup formats, approval, manual Octopus and missing-payment recovery. Cards to record keeps its separate review/toggle purpose.
- [x] Guarded admin screens with DEBUG; verified Release has no DEBUG compiler flag or admin labels. No setup/navigation route was deleted; a historical duplicate had already been removed before this task.
- [x] Build for testing, **122/122 tests**, normal build, generic iOS Release build and local archive passed.
- [x] Kept name, bundle identifier, team, provisioning and store configuration. No upload or distribution.
- [ ] Owner/legal review of draft text, retained raw/location data and deletion limitations; supply a real issue-reporting channel.
- [ ] Supply/export the actual Shortcut and verified device automation guide. **No Shortcut was simplified; original/revised action counts are unknown.** Proposed contract-preserving sequence is in the handoff.
- [x] Scoped Debug checks on a NEW disposable iPhone 17 Pro/iOS 27.2 simulator: setup/legal scrolling, version, Amount autofocus/Done, compact grid and one accessibility size. Fixed and rechecked a live text-size tile reflow defect.
- [ ] Remaining runtime checks: Release/physical-device layouts, actual offline mode, once-only focus across picker reopening, other sizes, permission prompts, real Shortcut, notifications/taps/cold launch and live approval.
- [ ] Test existing-store migration in an isolated backup clone. Assess real on-disk save-failure isolation; current tests do not prove it.
- [ ] Confirm TestFlight signing/export and accepted build-number availability. The local archive is development-signed with `get-task-allow` enabled.
- [ ] Review mixed staged/unstaged working tree before creating a release snapshot; do not blindly commit the index.
- Known limitation: literal Place annotation delimiters remain ambiguous in user text; no schema rewrite was attempted. Unsupported imports have no general review screen; deleting expenses does not erase import history.

Local archive: `/tmp/CentreBeta1-1.0-2-final.xcarchive` (temporary location; not exported/uploaded).

Exact files, legal coverage, original/revised Shortcut limitations, build logs, intermediate failures and known annotation/data-safety gaps: [release handoff](CODEX_HANDOFF_BETA_1.txt).

Beta 1 preparation blocked by: missing verified Shortcut/setup artifact and guide, pending owner/legal and reporting-channel decisions, and outstanding real-automation/notification and migration checks.
