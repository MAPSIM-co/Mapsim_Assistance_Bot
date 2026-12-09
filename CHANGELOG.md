# Changelog

This file starts with the next product change set after `v24.0.48`; earlier history
remains in Git tags. A version heading records a change set, not proof of publication.
Agent and dashboard releases use their own version channels.

## [v24.0.50] - 2026-12-09

### Changed
- Integrate the owner's four-build layout under `Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/<target>/`; remove the flat duplicate and regenerate the catalogue for actual EA code version **24.0.47**.
- Update both menus to **1.7.3**, the build verifier and CI for the new catalogue location. Product tags identify delivery changes, not a recompiled EA.
- Keep one canonical installed EA, verify selected bytes, preflight/stage changed files and restore replaced files/state on handled installation failures; identical locked files need no replacement.
- Make a forced Windows dashboard version lookup report unknown when offline; failed confirmation cannot retain a cached “current” claim.
- Update installation/build documentation and extend isolated menu regressions. The companion license-platform 1.16.1 change set adds admin product versions and verified standalone Windows website delivery.

### Verified locally
- Four EA targets, catalogue hashes/sizes and shell metadata; isolated Windows EA and Agent/task harnesses; POSIX harness through Git Bash.
- Companion platform full suite: **792 passed, 1 skipped**. Final admin/release subset: **112 passed, 1 skipped** (a subset, not additional unique tests).
- No live MT5, license, trading settings or owner scheduled tasks were changed by these tests.

### Acceptance boundaries
- Dashboard installation still lacks staged replacement/runtime rollback; its version sidecar is not independent runtime proof. EA handled-error rollback is not durable crash recovery.
- Owner Windows shortcut/Agent/task/runtime acceptance, browser runtime verification, native macOS/Linux lifecycle, unified installation state and server deployment remain separate checks.
- Agent source/channel stays **2.3.5** and dashboard stays on its own channel; this tag does not build or publish new Agent/dashboard binaries.
- Hashes establish byte identity, not independently decoded compiler settings or source revision. GitHub publication, website deployment and a customer's installed/running version are different states.

## [v24.0.49] - 2026-12-09

### Changed
- Include all four owner-supplied EA targets in separate folders; keep the browser/legacy package on X64 Regular.
- Release menu 1.7.2 with verified CPU-based selection, independent FMA checks, conservative unknown-capability fallback and safe explicit pins.
- Verify selected/fallback EA paths, size and SHA-256; stage and read back one canonical EA per selected terminal, backing up stale variants outside active Experts.
- Restrict unattended EA updates to saved terminal selections; ignore unrelated Expert refusals and stale POSIX log entries.
- Include the installed Agent in all Windows update paths; retry failed lookups, distrust stale version sidecars, prefer the EXE over cached Python launchers and preserve working files on download/lock failures.
- Restore the prior Windows Agent EXE after failed installed-file verification; reject an unusable initial installation.
- Reconcile existing renewal-task executable and arguments with read-back, preserving removed schedules and existing task settings.
- Separate dashboard autostart from Agent renewal status and show when the loaded menu needs restarting.
- Extend offline Windows/POSIX regressions and add a four-runner menu CI matrix.
- Correct CPU-selection and installation documentation, including English/Persian first-run guidance and remaining platform limitations.

### Verified locally
- Four-build catalogue verification, including the packaged portable digest.
- Windows EA selection/installation harness, including real CPU probing, canonical backups, saved-terminal scoping and malformed-catalogue preservation.
- Windows Agent upgrade harness, including lock failures, failed-read-back rollback and mocked task reconciliation.
- POSIX menu harness through Git Bash, with no skipped checks.

### Not yet accepted
- Native macOS/Linux CI for this change set and the owner's live installation/task upgrade.
- Server-dependent activation/renewal has not been retested. The owner reports the site restored; SSH recovery and site deployment remain pending.
- POSIX standalone Agent delivery/lifecycle completion, site standalone-asset delivery and unified installation state.
- The imported binaries' source revision/compiler settings are owner metadata, not independently decoded from `.ex5` bytes.
- Agent source remains 2.3.5; no new Agent binary release is implied by this product/menu change.
