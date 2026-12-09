# Changelog

This file starts with the next product change set after `v24.0.48`; earlier history
remains in Git tags. A version heading records a change set, not proof of publication.
Agent and dashboard releases use their own version channels.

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
