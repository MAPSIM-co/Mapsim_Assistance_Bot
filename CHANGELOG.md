# Changelog

This file starts with the next product change set after `v24.0.48`; earlier history
remains in Git tags. A version heading records a change set, not proof of publication.
Agent and dashboard releases use their own version channels.

## [v24.0.56] - 2026-12-09

### Fixed
- **A locked product now says why it is locked** (dashboard **2.4.1**, licence gate **2.2.0**, menu **1.7.9**). The owner's laptop reported `This licence is locked` and nothing more, so eight different faults - `REVOKED`, `SUSPENDED`, `BANNED_SECURITY`, `BANNED_ADMIN`, `LEASE_TAMPERED`, `DEVICE_MISMATCH`, `CLOCK_SKEW`, `LEASE_SPAN_VIOLATION` - were indistinguishable and the real cause could not be found. Root cause: `wording_for()` in `lease_gate.py` returned one shared `Wording` for every `kind="support"` code, and `web/app.js` then overwrote the code with the literal word `LOCKED` in four places. The gate now has one bilingual message per code, plus a technical line (error code, the Agent's own note, which side decided it, checked-at, Agent and gate versions); the refusal is read out of `device.json` (`last_refusal`) and narrowed to `{code, at}`, so the server's free-text message is never rendered on a customer page. **The block itself is unchanged**: every support code still yields `kind="support"` and stays locked - only the explanation moved.
- **Menu → 1.7.9** (`mapsim-menu.ps1` + `mapsim-menu.sh`): item 9 (`Show-LicenseStatus`) and `license_show_result` now print the `why` and `code` lines the gate added instead of dropping them, so one screenshot identifies the fault. `Get-LicenceNextStep` / the shell next-step gained the two families that were both reading as a generic failure: `CLOCK_SKEW` is explained as a Windows/system clock setting with a refresh (no server lock), and `REVOKED` / `SUSPENDED` / `BANNED_SECURITY` / `BANNED_ADMIN` as a serial the server closed, which only support can lift. Persian entries added for both.

### Verified locally
- Dashboard suite (each file run from the repo root, `PYTHONPATH=.`): `test_analyzer_dashboard` 5, `test_analyzer_engine` 19, **`test_lease_gate_errors` 19 (new)**, `test_system_blockers` 11, `test_versions_updates` 21, `test_web_data_integrity` 43 - **all OK**. The new file pins the properties that matter: distinct titles for all eight codes, no known code on the generic wording, the lock still holding for every code, the local/server split reported through `block_source`, and a hostile refusal message absent from `lines()` and `public_json()`.
- `mapsim-menu.ps1` parses clean (AST, 0 errors); `mapsim-menu.sh` passes `sh -n`. `Tools/test_menu_170.ps1`, `Tools/test_menu_170.sh` and `Tools/test_menu_agent.ps1` all pass after being moved to 1.7.9 with the new licence-error-reporting assertions.
- Read-only check of the owner's live licence (`MAPSIM-80XM-JA7S-DDCW-5EM2`): ACTIVE, seat `dev-30e2e38988a759c3`, lease valid to 2026-12-12, no ban / suspend / revoke - and the laptop's own device id matches that seat, which rules `DEVICE_MISMATCH` out. With this build the laptop will name the code it actually hit (`LEASE_TAMPERED`, `CLOCK_SKEW` or a stale recorded refusal), which is the point of the release.
- No MT5, trading setting, license-activation credential or owner scheduled task was modified.

## [v24.0.55] - 2026-12-09

### Verified (end-to-end, as user + admin + observer)
- Built and ran a throwaway end-to-end harness (`_scratch/_e2e/run_e2e.py`): an isolated licence server on `127.0.0.1` (temp SQLite + temp Ed25519 keys, never the real database/keys/serial) driven through the **real Agent CLI** and the **real dashboard `lease_gate`**. All **20 checks passed**, and the License Platform suite (`pytest`, 795 tests) and the Agent suite (`unittest`, 229 tests) stay green:
  - **Same machine**: activate → **remove** → activate the same serial again = `ACTIVE` and the dashboard gate opens (`kind=ok`). The v24.0.54 cycle fix holds against the live server.
  - **Old-build symptom reproduced**: wiping `device.json` (what Agent 2.3.5 used to do) makes reactivation return `DEVICE_MISMATCH` (exit 16) and locks the dashboard as `support` - proof of the exact reported fault and that the shipped fix prevents it.
  - **Second machine**: the same serial is refused (`DEVICE_MISMATCH`, seat held) and its dashboard does **not** open. Single-machine enforcement is real.
  - **Local tamper**: forging the lease locks the dashboard (`support`), and a refresh against the server heals it back to `ok`. Guard fires in the right place, self-repair works.
  - **Admin enforcement**: `suspend` strips every `ENTRY_*` right (management-only, invariant I-3), `revoke` locks the dashboard (`REVOKED/support`) and blocks reactivation; both appear in the licence audit trail the panel reads. `resume` restores `ACTIVE`.
- Diagnosed the owner's real machine (`C:\Users\...\.mapsim`) **read-only** with the shipped gate: it now reports `status=ACTIVE kind=ok` (device_id and lease `dev` agree, `DASHBOARD` present, no recorded refusal) - the reported "dashboard locked / activation does not open it" was the pre-fix divergence, now healed.

### Changed
- **Menu → 1.7.8** (`mapsim-menu.ps1` + `mapsim-menu.sh`): a `DEVICE_MISMATCH` that survives a refresh/reactivate no longer dead-ends at "contact support". The next step now names the real recovery for a machine whose identity diverged under an earlier build - **rebind this computer on the account page** and where to read the device id (Windows item 6 / device information) - so a paying customer whose seat was left on an old identity by our own bug is never stranded. Persian translation updated to match.

## [v24.0.54] - 2026-12-09

### Fixed
- Close the broken licence cycle: **remove the licence, then activate the same serial again on the same computer no longer fails with "this licence belongs to another machine"**. Root cause: the server binds a licence to the local `device_id` stored in `~/.mapsim/device.json` (`issuance._bind_device` matches `device_id`, never the hardware fingerprint). License **Agent 2.3.5 `cmd_uninstall` deleted `device.json`**, so the next `device_record()` minted a fresh random `dev-…`; the server read a different machine and answered `409 DEVICE_MISMATCH` (menu exit 16), burning a seat the customer never meant to move.
  - **Agent → 2.3.6**: `cmd_uninstall` now forgets the licence material (sealed serial via `SecretStore`, lease, keyring, log, lock, `K_local`) but **keeps `device_id`** (and `created_at`/`seat`/`fingerprint`) by rewriting `device.json`. A machine that was never activated still writes nothing, so the old clean-machine behaviour stands. `device_id` is a stable installation identifier, not a credential, so preserving it weakens no security - the serial still gates activation and the server still owns the seat.
  - **Menu → 1.7.7** (`mapsim-menu.ps1` + `mapsim-menu.sh`): a licence removal now runs through `Protect-DeviceIdentity` / `protect_device_identity`, which snapshots the `device_id` before the Agent `uninstall` call and restores it (BOM-free, so the Agent's strict-utf-8 `read_json` still parses it) only if the Agent removed it. This protects machines still running an **older published Agent binary** immediately, because the menu self-updates while the binary needs a rebuild. Wired into License-menu item 8 (`Remove-AgentLease`) and the Agent-uninstall revoke path; the explicit **clean uninstall** still wipes everything as documented.
- The local-only integrity verdicts are no longer reported as a server lock. `Get-LicenceNextStep` / the shell next-step now branch on `DEVICE_MISMATCH` and the `LEASE_TAMPERED` / `LEASE_MALFORMED` / `UNSUPPORTED_LEASE` / `LEASE_SPAN_VIOLATION` family and explain them as a **local file to rebuild (refresh, item 4 / 7)** - the admin panel really does keep the licence active, because only this machine's file was out of step.
- `mapsim-menu.ps1` / `mapsim-menu.sh` bumped to **1.7.7** together; `AGENT_VERSION` to **2.3.6**.

### Verified locally
- Full Agent suite `python -m unittest discover` in `Agent/tests`: **229 passed, 6 skipped**, including the updated `UninstallTests` (device.json now survives, the serial field is dropped) and a new `test_uninstall_keeps_the_device_id_so_reactivation_works_here`.
- `mapsim-menu.ps1` parses clean (AST, 0 errors); `mapsim-menu.sh` passes `sh -n`.
- Behavioural test of the Windows `Protect-DeviceIdentity`: after an Agent that deletes `device.json`, the file is restored with the same `device_id`, **no** `serial`, first byte `0x7b` (no BOM), parsed by Python. Behavioural test of the shell `protect_device_identity`: same result via Git Bash.
- `test_menu_170.ps1` / `test_menu_170.sh` updated to 1.7.7 with new licence-cycle assertions.
- No MT5, trading setting, license-activation credential or owner scheduled task was modified. **Release note:** the Agent fix reaches customers on the binary path only after the `agent-build` / `agent-release` pipeline publishes 2.3.6; the `.py` fallback and the menu carry it immediately.

## [v24.0.53] - 2026-12-09

### Fixed
- Make the Windows **clean uninstall** (uninstall submenu item 7) actually finish (menu **1.7.6**). The owner reported that choosing it left a Mapsim process running in Task Manager, kept the `%LOCALAPPDATA%\MapsimDashboard` / `MapsimBOT` / `%APPDATA%\MapsimDashboard` folders, and left the desktop icon. Three independent Windows-only causes:
  - Only the dashboard process was stopped. A License Agent renewal in flight (`mapsim-license-agent.exe`, or a `python` run of the Agent script) stayed alive and **locked its own folder**, so the following `Remove-Item -ErrorAction SilentlyContinue` deleted nothing.
  - The uninstall ran **inside** `mapsim-menu.ps1`, which lives in `%LOCALAPPDATA%\MapsimBOT`. Windows will not delete a file a live process is executing, so that folder could never be removed from the same process - on Linux/macOS the same code works because POSIX allows deleting a running file.
  - `[Environment]::GetFolderPath('Desktop')` does not always follow a OneDrive known-folder move, so an icon on the redirected desktop survived.
- Add `Stop-MapsimProcesses` (kills the dashboard, the Agent binary and any Agent/python process whose command line or image lives inside our folders, then waits for handles to release), and `Schedule-DeferredCleanup` (a detached hidden helper that deletes the locked folders the moment the menu process exits). Wire both into the clean path, the keep-data `everything` path and the menu-only removal.
- Rewrite `Remove-DesktopShortcuts` to sweep the real, OneDrive-redirected and public desktops, and to remove any `.lnk` (including a renamed one) whose target points at the shim, the menu or the dashboard executable.
- Bump `mapsim-menu.ps1` to **1.7.6** and `mapsim-menu.sh` to **1.7.6** together (the shell needs no code change - POSIX already deletes the running file - but the two files are one product on one counter).

### Verified locally
- `mapsim-menu.ps1` parses clean (AST, 0 errors); `mapsim-menu.sh` passes `sh -n`.
- `test_menu_170.ps1`, `test_menu_agent.ps1` and `test_menu_170.sh` (Git Bash) all pass, with new regression assertions that the clean and keep-data paths stop every process and schedule the deferred folder removal, and that the desktop sweep covers OneDrive, the public desktop and a target-matched renamed icon.
- What option 7 deletes is unchanged in scope (backup archive first, then Agent + renewal task + update task + auto-start task + dashboard + Expert artefacts + desktop icon + `%LOCALAPPDATA%\MapsimDashboard`, `%LOCALAPPDATA%\MapsimBOT`, `%APPDATA%\MapsimDashboard` and `~\.mapsim`); MetaTrader itself, the user's charts and shared `sqlite3.dll` / `Include` headers are still never touched.
- No MT5, license, trading setting or owner scheduled task was modified.

## [v24.0.52] - 2026-12-09

### Changed
- Turn the control-centre item 8 `Uninstall everything` into an **uninstall submenu** on both menus (menu **1.7.5**). The old item could only wipe the whole install and never touched the Expert. It now removes each component on its own - dashboard, License Agent, Expert Advisor, control-centre menu, and logs/caches - or all at once, following one product standard: the analysis database and the licence (`.mapsim`) are **kept** by default so a reinstall reuses the same device and spends no new rebind. Only the explicit **clean uninstall** deletes them, and it writes a timestamped backup archive first. MetaTrader itself and the user's charts are never removed, and the Expert is only taken out with MT5 closed.
- Bring the **snapshot file / data source** option to the Windows menu, closing the parity gap with the Linux/macOS menu (which has had it as option 12). It was never broken on Windows - a single terminal is auto-detected from a predictable `%APPDATA%` path - but with several terminals or a custom MT5 data folder the override is just as useful here. Windows now stores `MAPSIM_SNAPSHOT`, auto-detects the newest `MQL5\Files\MapsimLive\snapshot.json`, and hands the chosen file to the dashboard with `--file` on both the manual start and the auto-start task. It is reached with the letter **S** so the memorised Windows numbers (12 = License) never shift.
- Bump `mapsim-menu.ps1` and `mapsim-menu.sh` to **1.7.5** together so the silent menu self-update delivers both changes.

### Verified locally
- `mapsim-menu.ps1` parses clean; `mapsim-menu.sh` passes `sh -n`.
- `test_menu_170.ps1`, `test_menu_agent.ps1` and `test_menu_170.sh` (Git Bash) all pass, now with uninstall-submenu and snapshot-parity regression assertions; the Windows harness asserts the keep-data path never deletes the config/licence folder, the clean path backs up first, and the Expert is only removed with MT5 closed.
- No MT5, license, trading setting or owner scheduled task was touched.

## [v24.0.51] - 2026-12-09

### Changed
- Correct the Windows/macOS/Linux control-centre box graphics (menu **1.7.4**). The `Versions & updates` group heading was one column short of its own frame (`pad = 79 - 3`); it now pads to the full 79-column border.
- The Windows `Agent renewal task` row printed raw `DateTime` objects whose text follows the machine locale (with year and seconds), so the same task rendered at different widths and overflowed the fixed box on some computers. It now uses a compact, locale-independent `MM-dd HH:mm` format.
- Harden both row renderers with a width clamp so any over-wide value is truncated with an ellipsis instead of breaking the frame on any machine.
- Bump `mapsim-menu.ps1` and `mapsim-menu.sh` to **1.7.4** together so the silent menu self-update delivers the fix; extend the offline harnesses with graphics regression assertions.

### Verified locally
- `mapsim-menu.ps1` parses clean; `mapsim-menu.sh` passes `sh -n`. All rows measured at exactly 81 columns (2 borders + 79 inner); header inner width now 79.
- `test_menu_170.ps1` (exit 0), `test_menu_agent.ps1` and `test_menu_170.sh` (Git Bash) all pass, including the new clamp/heading/timestamp assertions.
- No MT5, license, trading setting or owner scheduled task was touched.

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
