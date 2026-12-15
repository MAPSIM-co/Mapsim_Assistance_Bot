# Changelog

This file starts with the next product change set after `v24.0.48`; earlier history
remains in Git tags. A version heading records a change set, not proof of publication.
Agent and dashboard releases use their own version channels.

## [v24.0.69] - 2026-12-15

### Released
- **Dashboard 2.4.6 is published** - `dashboard-v2.4.6` annotated on `87a3a54`, run `49617653115`,
  published `2026-12-15T18:43:00Z`, not a draft, built from the dashboard source at `8730e77`, which was
  the tip of that repository's `main` and was pushed before the tag was cut. Every job a `dashboard-v*`
  tag is supposed to answer did: the version guard (the tag compared against `DASHBOARD_VERSION = "2.4.6"`
  inside the `live_dashboard.py` it had just fetched), then `licensed windows-x64`, `licensed linux-x64`,
  `licensed macos-x64` and `licensed macos-arm64`, each with its own `smoke_test.py --artifact` pass, then
  `publish release`. The three Agent jobs were *skipped*, which is the correct answer for a dashboard tag.
- **The first attempt did not publish, and that is part of the record.** Run `49595017505` built the same
  commit and the same source: windows-x64, linux-x64 and macos-x64 passed, but `licensed macos-arm64` sat
  queued for fifteen minutes, never received a runner and ended `cancelled`, so `publish release` was
  skipped and no release existed at all - `releases/latest` still answered `dashboard-v2.4.5` throughout.
  The tag carrying no published build was deleted from GitHub and locally and re-created on the same
  commit with the same annotation, which is how run `49617653115` was produced. No tag that a release had
  been published from was moved or rewritten.
- **What the release is for.** 2.4.5 put one card on every position and named the rule behind it, then
  stopped at the conclusion of the decision. The base a decision moved away from had only ever been
  printed into an Experts log the terminal deletes after a few days, so an archived card had nothing to
  compare against; the three partial cells were read through a numeric pass, which collapses `TRIAL` and
  `OFF` into the same empty value and erased the plan; and no line on the card said which record it had
  been read out of. The EA journals the inputs it started with as a `SETTINGS` row, so the base now
  outlives the log: a card puts the EA's own input beside the value this position was given with the
  distance between them, above it the conditions the engine tested against what the account held at that
  second, the partial ladder in the engine's words - an empty cell prints `KEPT`, because a rule that says
  nothing leaves the EA's own configuration standing (`RuleEngine.mqh:399-401`) - and below everything the
  raw proof: the line the log printed, the `ms_ea_journal` row by `seq`, `kind` and the columns the engine
  filled, and the `SETTINGS` row the base came out of. Every line carries a `?` that says what it means in
  Persian, while the database identifiers stay English because the operator has to type them. A card is
  now keyed on the object it actually renders, which ends the refresh churn 2.4.4 and 2.4.5 were told to
  stop: a poll that changes nothing rebuilds nothing, and a selected sentence survives the feed. The full
  text is in the dashboard source's own `CHANGELOG.md`.
- **The digests, read back from GitHub rather than from the build log.** Two independent copies agree for
  all four artifacts - GitHub's own `digest` field on each asset, and the `.sha256` sidecar shipped beside
  it:
  `MapsimDashboard-windows-x64.zip` 17,011,652 B `995e4c16b4922ba2d585e8c4e9e6b93fd5166d1ab283c95bb25b0992a4a31fca`,
  `MapsimDashboard-linux-x64.tar.gz` 32,630,648 B `740edb6a7332db0f4e18de71dab9884b13013f105e0f8e20c890b4fe79cabb2a`,
  `MapsimDashboard-macos-x64.zip` 17,418,879 B `8bed467bde9f440958143fc66cc569a78e4b1c9fe34c1f5b5143668c7497f537`,
  `MapsimDashboard-macos-arm64.zip` 16,382,153 B `c59f0bfed9779ace19f6cac948bbc345c6fda3df5299b004b108cd9af99a6c94`.
- **`releases/latest` resolves to it** - read from the API, `latest` is `dashboard-v2.4.6` with all eight
  assets, which is what `mapsim-menu.ps1` / `mapsim-menu.sh` follow when a customer updates the dashboard.
  The archives stay versionless on purpose, so an installed machine needs no change to find this build.
- **How it was verified.** The dashboard suite ran locally: **258 tests, 0 failures, 0 errors**,
  2 pre-existing skips - 33 of them new, covering the durable SETTINGS base, the partial mode tokens, the
  two prints that follow a verdict, the bounded raw evidence, the group order, the ladder fallback and the
  card keying. The page was then read in a browser against the operator's own retained snapshot and
  journal (`--file`, on a throwaway copy at a private port, never the running 8765), because the demo data
  set hides exactly this class of bug: the archive card of #47096634 showing TP `20.0 -> 10.0` with the
  `½` marker and SL unchanged with `=`, three ladder chips reading `KEPT` with no percentage anywhere, the
  journal row at `seq 6997 / RULE_SELECTED` and the `SETTINGS` row published `2026.12.14 09:27:09`,
  27 `?` markers all Persian, no English bullet in the release-notes card, footer `v2.4.6`, and a text
  selection that survived eight seconds of live polling. A deep (L3) security review of the committed
  change returned no findings.
- **Boundaries this release does not claim.** Nothing outside the dashboard moved: the Expert code is
  still `24.0.48`, no `.mqh` or `.mq5` file changed - `RuleEngine.mqh` was read only, to quote the mode
  grammar it implements - `agent-v2.4.0` remains the published Agent, and no menu version was cut for
  this. No `dashboard-free-v*` tag was built; the license-free branch stays where 2.1.0 left it, as with
  2.4.2 to 2.4.5. The Windows binary is unsigned and the two macOS binaries are ad-hoc signed and not
  notarised, so SmartScreen and Gatekeeper still intervene once. CI proves the bundles start and serve on
  all four platforms; it does not prove a trading session, and reading the cards on the owner's own live
  chart stays the owner's step. The trace is only as deep as the retained evidence: an archived position
  gets its base from a `SETTINGS` row and no log line, today's entries whose evaluation has rolled away
  still read `not recorded`, and the rival rules only appear while the Experts log still covers them.
- **Three faults found and deliberately left unfixed here**, all predating this release and none in its
  diff, recorded in the dashboard's `CHANGELOG.md` so they are not lost: an SVG hover handler calls
  `getBoundingClientRect()` on a node that is not an element, and two older strings - the
  `PROTECTION ZONE` badge and the `#history-scope-note` sentences - are still English on a Persian page.
- **Documentation moved with the release**: the version table in `README.md` now says `2.4.6`.

## [v24.0.68] - 2026-12-15

### Released
- **Dashboard 2.4.5 is published** - `dashboard-v2.4.5` annotated on `dd21f7b`, run `49524898216`,
  published `2026-12-15T11:05:08Z`, not a draft, built from the dashboard source at `fe80c2a`. Every job
  a `dashboard-v*` tag is supposed to answer did: the version guard (the tag compared against
  `DASHBOARD_VERSION = "2.4.5"` inside the `live_dashboard.py` it had just fetched), then
  `licensed windows-x64`, `licensed linux-x64`, `licensed macos-x64` and `licensed macos-arm64`, each with
  its own `smoke_test.py --artifact` pass, then `publish release`. The three Agent jobs were *skipped*,
  which is the correct answer for a dashboard tag.
- **What the release is for.** 2.4.4 put the rule evaluation on an always-open card per position and then
  counted the wrong thing: the exported `closed_trades` table carries no position column, so a deal only
  gained a `position_ticket` while an Experts-log line still existed to name it, and every partial close
  of an older position became a card of its own. The 30-day archive that holds 124 positions was listed as
  200, a fixed cap of 24 hid the rest behind no control at all, and the whole archive was served under a
  heading that said TODAY. Deals are now grouped where the data is: on the ticket while the log names one,
  on the entry stamp the terminal writes for every closing leg of a position when it does not, and on the
  deal itself as a last resort - so nothing merges on a guess, and the payload says how much of the
  grouping rests on a stamp. A card holds the position: the volume it opened with, every partial close
  inside it as its own line, the exit that finished it and the rule that opened it. No number is fixed any
  more - TODAY lists every position that traded today and the `LIVE · TODAY / ARCHIVE · 30D` switch the
  page already had opens the archive twelve further positions at a time. A recovery leg the rule table
  never took is lit apart (amber when the engine recorded that nothing matched, purple when the retained
  evidence cannot reach the entry) and counted apart in the footnote. Colour and backlight carry the
  reading, and the exit chips now understand the EA's own words as well as the terminal's enum, which had
  been leaving them grey and English on a Persian page. The full text is in the dashboard source's own
  `CHANGELOG.md`.
- **The digests, read back from GitHub rather than from the build log.** Two independent copies agree for
  all four artifacts - GitHub's own `digest` field on each asset, and the `.sha256` sidecar shipped beside
  it:
  `MapsimDashboard-windows-x64.zip` 16,996,535 B `79dd41b653d16bd398b5d023859e71d6…0353738736539fe6a9e779720b5d`,
  `MapsimDashboard-linux-x64.tar.gz` 32,616,015 B `2d4b80716e13544dbd9c496718d4aa47…cf3e9e8e12d11de638bf21e4d0f12`,
  `MapsimDashboard-macos-x64.zip` 17,398,884 B `e05c64f4ac97fa0351fda27b2b361696…22f09237549f5e7836cab4c1fe7e`,
  `MapsimDashboard-macos-arm64.zip` 16,365,024 B `90eaf187eeafb66cf7634f5bb52a0785…67a5887d80f037ee7dc80c730cc7`.
- **`releases/latest` resolves to it** - read from the API, `latest` is `dashboard-v2.4.5` with all eight
  assets, which is what `mapsim-menu.ps1` / `mapsim-menu.sh` follow when a customer updates the dashboard.
  The archives stay versionless on purpose, so an installed machine needs no change to find this build.
- **How it was verified.** The dashboard suite ran locally: **225 tests, 0 failures, 0 errors**,
  2 pre-existing skips. The page was then read in a browser against the operator's own retained snapshot
  (`--file`, not the demo feed), because the demo data set has a different shape and hides exactly this
  class of bug: an empty TODAY with the sentence that says no position traded today, the archive badge
  reading 124 positions and stepping 12 / 24 / 36, the footnote naming 98 of 124 positions whose rule was
  read and 8 recovery positions without one, one card per position with its partial closes inside it, 80
  exit chips every one of them coloured and translated, a single column, newest first, and an empty
  console throughout. A deep (L3) security review of the committed change returned no findings.
- **Boundaries this release does not claim.** Nothing outside the dashboard moved: the Expert code is
  still `24.0.48`, no `.mqh` or `.mq5` file changed, `agent-v2.4.0` remains the published Agent, and no
  menu version was cut for this. No `dashboard-free-v*` tag was built; the license-free branch stays where
  2.1.0 left it, as with 2.4.2 to 2.4.4. The Windows binary is unsigned and the two macOS binaries are
  ad-hoc signed and not notarised, so SmartScreen and Gatekeeper still intervene once. CI proves the
  bundles start and serve on all four platforms; it does not prove a trading session, and reading the
  cards on the owner's own live chart stays the owner's step. Grouping a deal on its entry stamp is the
  terminal's own rule, not a position id the EA printed - the card says `BY ENTRY` where it is relying on
  a stamp, and the payload reports how many groups came from tickets, stamps and bare deals.
- **Documentation moved with the release**: the version table in `README.md` now says `2.4.5`.

## [v24.0.67] - 2026-12-15

### Released
- **Dashboard 2.4.4 is published** - `dashboard-v2.4.4` annotated on `205699e`, run `49410616716`,
  published `2026-12-14T22:40:59Z`, not a draft, built from the dashboard source at `ed4e958`. Every
  job a `dashboard-v*` tag is supposed to answer did: the version guard (the tag compared against
  `DASHBOARD_VERSION = "2.4.4"` inside the `live_dashboard.py` it had just fetched), then
  `licensed windows-x64`, `licensed linux-x64`, `licensed macos-x64` and `licensed macos-arm64`, each
  with its own `smoke_test.py --artifact` pass, then `publish release`. The three Agent jobs were
  *skipped*, which is the correct answer for a dashboard tag.
- **What the release is for.** 2.4.3 answered "which rule opened this trade" and then made the answer
  impossible to read: the live feed republishes several times a second and every pass rebuilt the
  history tables from nothing, so the row that had just been opened with `+` was replaced by a fresh
  hidden copy of itself, taking the text selection and the scroll position with it. A container is now
  rewritten only when its rendered content actually differs - the comparison is read off the nodes on
  screen, not off the data - what was opened is remembered per table, and the Rules page carries the
  whole evaluation without a click: one always-open card per position this account has opened, capped
  at 24 with a note that counts the closed positions left off. Where a frame does have to rewrite
  something the operator is reading, it waits: a held text selection pauses only the container that
  holds it, for at most 30 seconds, and the pause ends the moment the selection is released. The
  Persian layer now works at node granularity, because a translator can only match a text node it sees
  whole. The full text is in the dashboard source's own `CHANGELOG.md`.
- **The digests, read back from GitHub rather than from the build log.** Two independent copies agree
  for all four artifacts - GitHub's own `digest` field on each asset, and the `.sha256` sidecar shipped
  beside it:
  `MapsimDashboard-windows-x64.zip` 16,988,238 B `1f8aeda6dde435d14d9b498e…7c9ceeaff878`,
  `MapsimDashboard-linux-x64.tar.gz` 32,603,529 B `920f52832ba648eabcbdfd63…ab3e0b21519a`,
  `MapsimDashboard-macos-x64.zip` 17,390,741 B `7ec159317f9c5393e1e22a83…e625ad3bb54a`,
  `MapsimDashboard-macos-arm64.zip` 16,356,107 B `49f7aa24dee7a2cbf1a0ed9a…6b5b32888fff`.
- **`releases/latest` resolves to it** - read from the API, `latest` is `dashboard-v2.4.4` with all
  eight assets, which is what `mapsim-menu.ps1` / `mapsim-menu.sh` follow when a customer updates the
  dashboard. The archives stay versionless on purpose, so an installed machine needs no change to find
  this build.
- **How it was verified.** The dashboard suite ran locally: 7 files, **210 tests, 0 failures, 0 errors**,
  2 pre-existing skips. The readability fix was then measured in a browser against a running page: with
  a text selection held inside a container, a real content change was refused for the whole window
  (2 spans stayed 2 spans, 423 selected characters intact), applied the moment the 30-second window
  closed, refused again against a fresh selection, and applied immediately once the selection was
  dropped. The rules page rendered fully in Persian with the untranslated-shape counter down from 370 to
  50, and the console stayed empty through every pass. A deep security review of the committed change
  returned no findings.
- **Boundaries this release does not claim.** Nothing outside the dashboard moved: the Expert code is
  still `24.0.48`, no `.mqh` or `.mq5` file changed, `agent-v2.4.0` remains the published Agent, and no
  menu version was cut for this. The Windows binary is unsigned and the two macOS binaries are ad-hoc
  signed and not notarised, so SmartScreen and Gatekeeper still intervene once. CI proves the bundles
  start and serve on all four platforms; it does not prove a trading session, and reading the cards on
  the owner's own live chart stays the owner's step, not a claim made here.
- **Documentation moved with the release**: the version table in `README.md` now says `2.4.4`.

## [v24.0.66] - 2026-12-14

### Released
- **Dashboard 2.4.3 is published** - `dashboard-v2.4.3` annotated on `1374869`, run `49362483523`,
  published `2026-12-14T18:45:39Z`, not a draft. Every job that a `dashboard-v*` tag is supposed to
  answer did: the version guard (the tag compared against `DASHBOARD_VERSION` inside the
  `live_dashboard.py` it had just fetched), then `licensed windows-x64`, `licensed linux-x64`,
  `licensed macos-x64` and `licensed macos-arm64`, each with its own `smoke_test.py --artifact` pass,
  then `publish release`. The three Agent jobs were *skipped*, which is the correct answer for a
  dashboard tag.
- **What the release is for.** Until now a closed trade reported its price, its profit and its
  duration, and never said which rule opened it. The dashboard now reads the Expert's own decision
  trace - the durable `RULE_SELECTED` row in `Mapsim_Analytics.db` and, for today, the
  `RULE ENGINE SELECTED` and `RULE DEBUG` lines in the Experts log - reconciles the four clocks that
  stamp them, and puts the verdict on every row of the trade history, the open positions and the
  performance view. The plus sign beside the rule name opens the whole evaluation: what the rule
  asked for against what the account held in that second, the take profit, stop loss, volume factor
  and partial steps the rule handed the position, and every rival rule the engine tested in the same
  pass with the gate that removed it. An entry the retained evidence does not reach stays unnamed
  instead of borrowing the nearest rule. The full text is in the dashboard source's own
  `CHANGELOG.md`.
- **The digests, read back from GitHub rather than from the build log.** Two independent copies agree
  for all four artifacts - GitHub's own `digest` field on each asset, and the `.sha256` sidecar
  shipped beside it:
  `MapsimDashboard-windows-x64.zip` 16,976,278 B `126091c7689205496d50e002…decb0921be4`,
  `MapsimDashboard-linux-x64.tar.gz` 32,596,058 B `7b241bb61fd6706854d177d…6ea98e29476`,
  `MapsimDashboard-macos-x64.zip` 17,380,495 B `9be94cacba9d93173ba8bca…32a47ae0e`,
  `MapsimDashboard-macos-arm64.zip` 16,347,469 B `f7737ffbffec38426386726…c71b4c036c`.
- **`releases/latest` resolves to it** - read from the API, `latest` is `dashboard-v2.4.3` with all
  eight assets, which is what `mapsim-menu.ps1` / `mapsim-menu.sh` follow when a customer updates the
  dashboard. The archives stay versionless on purpose, so an installed machine needs no change to
  find this build.
- **Boundaries this release does not claim.** Nothing outside the dashboard moved: the Expert code is
  still `24.0.48`, the licence gate ships unchanged with the build, `agent-v2.4.0` remains the
  published Agent, and no menu version was cut for this. The Windows binary is unsigned and the two
  macOS binaries ad-hoc signed and not notarised, so SmartScreen and Gatekeeper still intervene once.
  The feature was verified against the owner's real UTF-16 Experts log and analytics journal (153 of
  the last 200 listed deals tie to an engine evaluation, 0 recorded that no rule matched, 47 are older
  than the retained journal) and by the dashboard's own suite - 193 tests, 0 failures, run locally,
  because CI executes only `smoke_test.py`. Opening it on a live chart and reading a real trade's rule
  stays the owner's step, not a claim made here.
- **Documentation moved with the release**: the version table in `README.md` now says `2.4.3`.

## [v24.0.65] - 2026-12-12

### Released
- **Licence Agent 2.4.0 is published** - `agent-v2.4.0` annotated on `241cfc7`,
  workflow run `48939733792`, published `2026-12-12T06:08:00Z`, not a draft. Every job
  in the release chain answered success: `agent tests` on all four runners
  (windows-x64, macos-arm64, macos-x64, linux-x64 - `python -m unittest discover
  -s tests -t tests`, still with no wheel installed, because the Agent is stdlib-only),
  then `agent build` on all four, then `publish agent release`. The two dashboard jobs
  were *skipped*, which is the correct answer for an `agent-v*` tag.
- **What the published manifest proves, read from GitHub rather than from the build
  log.** `mapsim-agent-2.4.0-manifest.json` records `product = mapsim-license-agent`,
  `version = 2.4.0`, `tag = agent-v2.4.0`, `commit = 241cfc7` and
  `smoke.result = passed` with nine check groups and ten invocations for **each** of
  the four artifacts. Archive digests, sizes and toolchains:
  `linux-x64.tar.gz` 21,130,774 B `59e73d38b3ee5bb1…e1a667da`,
  `macos-arm64.tar.gz` 8,024,817 B `5111aecc2ca9dfab…7bd1e2ba`,
  `macos-x64.tar.gz` 8,676,678 B `96cf830031d926ff…8943ca4e`,
  `windows-x64.zip` 8,900,483 B `25d2c83cff86c6de…212d3fbf` (PyInstaller 6.22.3 on
  Python 3.12.10/3.12.16 depending on the runner).
- **The three independent copies of those digests agree.** GitHub's own asset
  `digest` field for each artifact, the `checksums` map inside the manifest, and the
  combined `SHA256SUMS` asset all name the same four values - which is the only kind of
  verification available for a binary this machine did not build (see the boundary
  below).
- **Boundaries this release does not claim.** The Windows binary is **unsigned** (no
  Authenticode certificate configured for the run) and the two macOS builds are
  **ad-hoc signed and not notarised**, so SmartScreen and Gatekeeper will still
  intervene once on a first download. No macOS or Linux machine was executed here; the
  smoke evidence for those platforms comes from the build runners, not from a customer's
  hardware. And a rebuilt PyInstaller binary is not byte-identical to this one by
  design - the manifest records the source hash and the toolchain for that reason.
- **Documentation moved with the release**: the version table in `README.md` now says
  published `2.4.0`, and `Dashboard_Release/README.md` carries the artifact table above
  instead of pointing at 2.3.7 as the newest download. The 2026-12-10 real-install
  witness rows are left exactly as measured - they describe machines running 2.3.7, and
  rewriting them would destroy the only evidence of an actual self-update.

### Verified remotely (2026-12-12, read back from GitHub, not assumed)
- `actions/runs?per_page=5` -> run `48939733792` `dashboard-build` on `agent-v2.4.0`
  `completed / success`.
- `actions/runs/48939733792/jobs` -> 11 jobs: four `agent tests` success, four
  `agent build` success, `publish agent release` success (5/5 steps), the dashboard
  build and publish jobs skipped.
- `releases/tags/agent-v2.4.0` -> 19 assets: four artifacts, four `.sha256`, four
  `.SHA256SUMS`, four `.json` build records, `mapsim-agent-2.4.0-manifest.json`,
  combined `SHA256SUMS`, `RELEASE_NOTES.md`. `draft = false`, `prerelease = false`.
- Nothing was installed, activated or traded on any machine in this change set.

## [v24.0.64] - 2026-12-12

### Changed
- **The Agent release gate now demands the command the account gate is about**
  (`Agent/smoke_test.py`, +5/-1). Check 2 proves a frozen bundle registers every
  subcommand the two control centres call, and its `COMMANDS` tuple stopped at
  `dashboard-login` - written before Agent 2.4.0 added `account-evidence`, which is
  the offline evidence block menu 1.9.0 prints *before* the serial is spent. A bundle
  that lost the subcommand would therefore have been published with an agreement screen
  that names no account and says nothing about why. It is in the list now.

### Verified locally (2026-12-12, executed, not assumed)
- `python mapsim_license_agent.py --help` at `COLUMNS=80` carries all ten names intact:
  argparse puts the over-long `{...}` group on a line of its own rather than
  hyphen-splitting it, which is the failure mode a `textwrap`-based fear would have
  predicted and the reason the check was measured instead of argued.
- The strengthened check was run against the stale `Agent/dist` binary as a **negative
  control** and refuses it: `smoke check failed: every command is registered - missing
  from --help: ['account-evidence']`. That is the case the gate exists for, and it is
  also direct proof the 2.3.x binary never had the subcommand.
- Agent suite from `Agent/`: `Ran 283 tests in 9.407s` -> **OK (skipped=6)**.
- No network was reached: the harness sets `MAPSIM_STATE_DIR` to a throwaway folder and
  `MAPSIM_API_URL` to a closed loopback port, and the state folder is removed at the end.

## [v24.0.63] - 2026-12-12

### Changed
- **B-130 is closed: code 14 now says which half of itself happened**
  (`Dashboard_Release/mapsim-menu.ps1` +34/-6 -> 373,243 B, 6,525 lines;
  `Dashboard_Release/mapsim-menu.sh` +34/-8 -> 205,955 B, 5,561 lines; both menus ->
  **1.9.1**, and the pins in `Tools/test_menu_170.ps1` / `.sh` moved with them).
  `EXIT_REJECT = 14` (`Agent/mapsim_license_agent.py:179`) is also the `AgentError`
  default (`:309`), so four local stops (`TERMINAL_NOT_FOUND` :1633/:1664,
  `ACCOUNT_INVALID` :2211, `ACCOUNT_DECLINED` :2294, `BAD_CONFIG` :2315/:2318), the
  401/422/other-4xx rows of the HTTP table (:1203-1211) and the post-server lease faults
  (`LEASE_TOO_LARGE` :1265, `NO_LEASE` :2648) all leave the Agent through one door - and
  both menus answered every one of them with *"activation stopped on this machine -
  nothing was sent to the licence server."* A customer whose serial really was
  transmitted and really was refused is sent to his own firewall instead of to his
  account page, which is the complaint in the brief and the reason this got its own
  commit instead of riding along under a green suite.
- **The discriminator is the token the Agent already prints.** `main()` writes
  `error=<CODE>` directly above `message=<text>` for every `AgentError`
  (`mapsim_license_agent.py:3269-3270`), so two readers now take it out of the captured
  stream: `Get-AgentError` (ps1, placed after `Get-AgentMessage`) and `agent_error_code`
  (sh: `sed -n 's/^error=\(.*\)$/\1/p'` piped to `tr`, because `#!/bin/sh` has neither
  `${x^^}` nor `local` nor `PIPESTATUS`). The `14` branch splits on that token, and an
  unknown or absent token takes the **server** wording - the fail-toward-honest choice,
  because that is the half that never asserts a network call did not happen. Only
  `cmd_terminals` (`:3018`) returns 14 without a token, and it is not an activation or
  refresh path.
- **It was really two defects, and the second is why the harness had missed the first.**
  `Invoke-Agent` clears `$script:AgentOutput` on every call and fills it only when the
  caller passes `-Capture` (`mapsim-menu.ps1:1902`, `:1924`) - and none of the three
  gate-bound calls did, so the token was never within reach at the moment the note was
  written. `-Capture` is now passed by `Activate-Agent`, by `4) refresh --force` and by
  the bootstrap `refresh`. On the shell side `agent_activate` and `agent_refresh` capture
  into `AGENT_LAST_OUT`, read `code=$?` from the assignment (no `PIPESTATUS` needed), and
  echo the stream themselves.
- **Two new Persian keys, not the one the ledger estimated.** The sentence and its hint
  each needed a `$FaText` entry, because the harness coverage loop audits every
  single-quoted literal of 26 characters or more inside `Write-AccountGateNote`; the
  measured requirement is what the entry now records.
- **Harness: 80 -> 115 assertions, and the mock stopped hiding the bug.**
  `Tools/test_menu_account_gate.ps1` (459 lines, 31,016 B) honours `-Capture` exactly as
  `Invoke-Agent` does, so this same harness would have failed the menu it wrote; the
  four-sentence probe became five (`14`-local, `14`-server, `17`, `18`, `19`);
  `Get-AgentError` is lifted and tested on its own; a raw-text audit asserts that all
  three menu calls able to reach the gate note pass `-Capture`; three end-to-end
  scenarios walk activate -> note; the POSIX parity block became branch-aware and asserts
  the shell menu answers 14 twice. `Tools/test_menu_170.sh` grew a ninth section of 19
  assertions that does not read the shell menu at all - it lifts `agent_error_code` and
  `account_gate_note` through the existing `extract()` and **executes** them: four local
  tokens, five server tokens, a no-token stream, an empty stream, the four reader cases,
  the untouched 17/18/19 sentences, and `account_gate_note 16` still returning 1.

### Verified locally (2026-12-12, executed, not assumed)
- `Tools/test_menu_account_gate.ps1` -> **115 ok / 0 fail**, exit 0.
- `Tools/test_menu_170.ps1` -> **251 ok**, exit 0. `Tools/test_menu_agent.ps1` -> **52 ok**,
  exit 0. `Tools/test_menu_170.sh` (Git Bash) -> **149 ok / 0 fail / 0 skipped**, exit 0.
- `Parser::ParseFile` on `mapsim-menu.ps1`: clean. `sh -n mapsim-menu.sh`: clean.
- Agent suite from `Agent/`, the command CI runs verbatim, on Python 3.15.2:
  `Ran 283 tests in 9.401s` -> **OK (skipped=6)**, exit 0. All six are POSIX-shaped: the
  five "mode bits are a POSIX idea" cases in `tests/test_secret_providers.py` and the one
  "pid liveness probe is a POSIX path" case in `tests/test_agent.py`; the DPAPI test is
  skipped on the non-Windows runners instead, so the four-OS matrix covers all of them.
- No licence server was called, no lease, scheduled task, MT5 install or trading setting
  was touched, and no compiled artefact was rebuilt in this change set.

### Also in this change set
- `AGENT_VERSION` is **2.4.0** at `mapsim_license_agent.py:79` and `agent-v2.4.0` was free
  (`git tag --list 'agent-v*'` ended at `agent-v2.3.7`), so this commit is the one tagged to
  build the four frozen binaries. The release record - run id, artifacts, manifests,
  SHA-256 - belongs to the entry that can quote it, not here.

## [v24.0.62] - 2026-12-11

### Changed
- **The build catalogue now says what the repository actually holds: EA code `24.0.48`.**
  The owner committed four recompilations in `c33591f` (`x64-regular` 773,130 → 776,468 B,
  `avx` 777,084 → 780,802 B, `avx2` 774,560 → 778,100 B, `avx512` 774,820 → 777,182 B)
  and left `index.json` and `targets.env` behind, so the shop still published
  **24.0.47** and every one of the four builds failed its own recorded size. That is not
  only a stale number: `product_bundle.read_entry()` refuses the portable build unless the
  manifest digest and byte count match the file, so a correct catalogue is what stands
  between the repository and a customer downloading nothing.
  `Tools/ea-builds.ps1 -Mode Verify` was run before anything else and said so:
  `catalogue check failed: 5 problem(s), 0 warning(s).` - four size mismatches plus
  "the packaged Expert is not the x64-regular build".
- Regenerated with `Tools\ea-builds.ps1 -Mode Sync -ExpertVersion 24.0.48`. New digests:
  `x64-regular` e2d2128f2c0f…, `avx` cc5204383725…, `avx2` a0266f304424…,
  `avx512` 98c263f62212… (full values in `index.json`, same rows in `targets.env`).
- **The binaries were checked against the version claim instead of taken on trust.** Each
  of the four files carries `24.48` exactly once, as UTF-16LE, in its compiled property
  table, and no other version string; the previous `x64-regular` blob at `99031a8` carries
  `24.47` and not `24.48`. And `avx512/Mapsim_Assistance_Bot.ex5` is byte-identical to the
  file in the owner's own terminal at `…\MQL5\Experts\Mapsim_Assistance_Bot\` written
  2026-12-11 19:21:33 - the same compilation run, not a re-copy of an older build.
  A checksum still cannot prove compiler settings; that boundary is unchanged.
- **`v24.0.48` is not this release's tag, and it was not moved.** That published tag names
  `ac91da9`, the 2026-12-09 change set that introduced the four-target layout, while EA code
  version 24.0.48 only exists from `c33591f` onwards: the product delivery channel and the
  MQL code channel crossed. Rewriting the tag would move an address that install records and
  release notes already point at, so this change set is tagged `v24.0.62` and `v24.0.48`
  stays where it is. Nothing in the update path depends on an Expert tag: both menus resolve
  `main` to a commit, read `targets.env` there, and download that archive.
- **Harness pins.** `Tools/test_menu_170.ps1` and `Tools/test_menu_170.sh` read the real
  catalogue, so their expected EA version moves to `24.0.48`. The Windows 6c fixture had been
  seeded with `EA_VERSION=v24.0.48` as the deliberately wrong record; that value is current
  now, so it is seeded with `v24.0.47` instead and still proves a stale record is corrected.
  The POSIX fixture seeds a product delivery tag (`v24.0.61`) and must answer with the
  catalogue's code version, which is the stronger form of the same promise.
- **Documentation that had drifted**: `START_HERE.md`, `Dashboard_Release/README.md` and
  `Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/README.md` still named menu `1.7.3` as
  the current control centre, and the README tables still named EA `24.0.47`.

### Verified (2026-12-11, executed here - not assumed)
- `Tools\ea-builds.ps1 -Mode Verify -ExpertVersion 24.0.48` → `catalogue ok (0 warning(s))`,
  exit 0: four targets present with matching size and digest, packaged Expert = x64-regular,
  no `.ex5` outside a target folder, `targets.env matches the manifest (8 rows)`.
- `Tools\ea-builds.ps1 -Mode Update -NoStamp` run twice → identical bytes (`CI_REGEN_IDEMPOTENT: yes`),
  so CI's "the manifest is the one this folder produces" step cannot fail on formatting, and
  both files are LF with no CR.
- `Tools\test_menu_170.ps1` → `harness ok: the catalogue, the selector, the terminal read-back
  and the Persian screen all answer correctly.` (exit 0)
- `Tools\test_menu_agent.ps1` → `Agent upgrade regression harness passed.`
- `Tools\test_menu_account_gate.ps1` → `account gate harness ok: the account is agreed before
  the serial, and the four refusals stay four.`
- `sh Tools/test_menu_170.sh` (Git Bash) → `harness ok: the shell menu reads the catalogue,
  picks per CPU and reads the terminal back (0 skipped).`
- **Not verified here**: none of the four builds was executed on a machine that needs it.
  The catalogue records which file is published and what it hashes to; it does not claim
  that MetaTrader loaded it, and it does not claim a performance difference.

## [v24.0.61] - 2026-12-11

### Changed
- **Agent 2.4.0 gives the account family its own answer**
  (`Agent/mapsim_license_agent.py`, 3,287 lines - the code landed in `52061d2`, and
  this entry records it because that checkpoint carried no changelog text). Three
  exit codes that did not exist before: **17** `EXIT_ACCOUNT_REQUIRED`,
  **18** `EXIT_ACCOUNT_MISMATCH`, **19** `EXIT_ACCOUNT_AMBIGUOUS`, mapped in
  `_refusal()` *after* the HTTP table and *before* anything can read a 409 as a
  device problem, which is B-125's whole complaint. A new `account-evidence`
  subcommand answers **offline** - state, login, broker, type, terminal, age,
  freshness limit, source, one sentence of note, and one
  `account_candidate=N|folder|login|age|fresh|stale` row per folder - and returns 19
  when the folders disagree rather than choosing the newest snapshot (B-123).
  `status` now prints `refusal`, `refusal_at` and `refusal_message` out of
  `last_refusal` inside `device.json`, so the server's answer outlives the process
  that received it, and `Verdict.lines()` carries `lease_account`, `lease_broker`,
  `lease_account_type` and `gate_signed`. A refusal no longer throws the serial
  away (B-124): the licence stays on the machine and the next hourly pass can finish
  the binding.
- **Menu 1.9.0 asks about the account before the serial is spent**
  (`Dashboard_Release/mapsim-menu.ps1` +428/−11 → 370,838 B, 6,496 lines, one BOM;
  `mapsim-menu.sh` +329/−6 → 204,103 B, 5,534 lines). New block
  `Get-AgentEvidence`, `Invoke-AgentSilent`, `Get-AccountStateNote`,
  `Add-AccountRows`, `Show-AccountEvidence`, `Read-AgentBroker`,
  `Read-AgentAccount`, `Write-AccountGateNote`. `Activate-Agent` prints the evidence
  box, asks for agreement (or for a folder / a typed account + broker) and only then
  runs `activate --yes [--login ..] [--broker ..] [--terminal ..]` with the serial
  on the pipe, never on argv. Licence detail (`2`) and the new evidence screen
  (`10`) share `Add-AccountRows`; `Get-LicenceNextStep` reads the stored refusal
  before it guesses; `Remove-AgentLease` says how many licences are held here before
  it asks to wipe them; `Sync-AgentTask` moved out of the success branch to the end
  of the function so the schedule is installed whatever the activation returned
  (brief S7.4). `install.ps1` / `install.sh` need nothing: they only bootstrap.
- **Two defects the new harness caught in code that had just been written, both
  fixed here.** (a) In the ambiguous branch *every* digit string had been read as a
  folder index, so a customer typing his account number was told «that number is not
  in the list» and **nothing at all was sent** - manual entry, the owner's chosen
  behaviour, could not work in either menu. A folder index is now in-range and at
  most three digits, an account is `^\d{4,}$`, and anything else is refused by name.
  (b) `Ui-Status` builds its cell from the tag *and* the sentence, so the boxed
  layout was closing eleven account rows with `...`; the affected sentences were
  shortened to the real budget (`68 − len(label)`) in the `$FaText` keys, the switch
  and the POSIX `account_state_note` together, so no key was left orphaned.
- **Documentation**: a new section *The account is agreed before the serial
  (menu 1.9.0)* in `Dashboard_Release/README.md`, and the version table in
  `README.md` now separates *published* from *in this tree* for the control centre
  and the Agent, because 1.9.0 and 2.4.0 are not tagged.

### Verified locally (2026-12-11, executed, not assumed)
- `Tools/test_menu_account_gate.ps1` - **new**, 363 lines, 23,865 B, pure ASCII with
  CRLF (so Windows PowerShell 5.1 reads it without a BOM), sha256
  `836ceca00942ef5064bd8099e594023ddb2a06206d7c7e1cb0d9e50520417c7e`:
  **80 assertions, 0 failures** - `account gate harness ok: the account is agreed
  before the serial, and the four refusals stay four.` It lifts 25 real functions out
  of the menu by AST and runs `Invoke-AgentSilent` against a **real child process**,
  so the `-Broken` fixture proves that function's own error protection instead of
  asserting a mock.
- `Tools/test_menu_170.ps1` → `harness ok: the catalogue, the selector, the terminal
  read-back and the Persian screen all answer correctly.` (version pin moved to
  `1.9.0`, the argv assertion rewritten for the account arguments).
  `Tools/test_menu_agent.ps1` → `Agent upgrade regression harness passed.`
  `Tools/test_menu_170.sh` (Git Bash) → `harness ok: the shell menu reads the
  catalogue, picks per CPU and reads the terminal back (0 skipped).`
- `mapsim-menu.ps1` parses with **0 errors** (38,360 tokens); `sh -n mapsim-menu.sh`
  exits **0**.
- Agent suite from `Agent/`: `Ran 283 tests in 11.612s` → **OK (skipped=6)**,
  including the 52 tests of `Agent/tests/test_agent_account_gate.py` (712 lines).
- Nothing was run against a live licence server, no lease, scheduled task, MT5
  install or trading setting was modified, and no compiled artefact was rebuilt.

### Still open after this change set
- **B-130 (registered, not fixed):** exit code `14` carries two families - the
  Agent's own local stop (`ACCOUNT_DECLINED`, `ACCOUNT_INVALID`,
  `TERMINAL_NOT_FOUND`, `BAD_CONFIG`) and any unmapped 4xx from the server
  (`_refusal`: `401`/`422` → `EXIT_REJECT`) - yet both halves of the menu print
  "nothing was sent to the licence server" for it. The fix needs the Agent's
  `error=` token, one new Persian key and its POSIX counterpart, so it is left for
  its own commit rather than being squeezed in under a green suite.
- **Unpublished on purpose.** No tag, no release, no CI run was produced for
  `1.9.0`/`2.4.0` here: the menu reaches customers through `main` self-update, the
  frozen Agent binaries need a separate `agent-v2.4.0` build, and phases F (EA),
  H (website/admin), I (matrix), J (release) and G/K (legacy migration) of the
  account-gate brief are not done. No customer notice was sent and no legacy
  enforcement date was invented.
- **The POSIX menu carries no Persian gate text.** `mapsim-menu.sh` is English
  end to end (0 Persian characters), as it has been; the 38-sentence Persian coverage
  claim is about the Windows menu, which is the customer-facing one.

## [v24.0.60] - 2026-12-10

### Witnessed on installed machines
- **Windows: the menu-driven upgrade over an existing install really happened, and it is
  closed by digest rather than by a test fixture.** Read out of `%LOCALAPPDATA%\MapsimBOT`
  on the machine the owner installed from the published bootstrap: the installed
  `mapsim-menu.ps1` is **byte-identical** to the file served from `main` (333,635 B,
  `2497e7cb1598f2c26ecee82f549511382d60b7919547e06dd4adef3470967516`,
  `$MapsimMenuVersion = '1.8.0'`, one leading BOM), `agent\dist\agent.version` says
  `2.3.7`, and the two executable halves of the story match the two published manifests
  exactly - the live EXE is 9,092,117 B at `9b02d081b748b2378a6cbb7322059b50fffc15be7f53f7c9058dfe655ef166ac`
  = `windows-x64.binary_sha256` of **agent-v2.3.7**, and the retained
  `mapsim-license-agent.exe.previous` is 9,091,218 B at
  `22a8e631052ce19babf5ca297d67e67b4fd2d338c40360991e17a99b4eff15dc`
  = `windows-x64.binary_sha256` of **agent-v2.3.5**. `.previous` holding the *previous
  release's own bytes* is the case v24.0.59 said this machine could not observe; it is
  observed. The same folder keeps the artefact that motivated the BOM check -
  `mapsim-menu.ps1.bak-152corrupt`, 194,795 B opening with **two** BOMs
  (`ef bb bf ef bb bf 23 20`) - against the healthy file's single `ef bb bf 23 20 4d`,
  with `mapsim-menu.ps1.bak-1335` (202,547 B, one BOM) predating the corruption.
- **Linux x86_64: the unattended path updated a real host five times in one afternoon.**
  Read over SSH, read only, from the hosting account that runs the dashboard: installed
  `mapsim-menu.sh` is 183,381 B at
  `1669b3deee169ed286d0e3c53d638191a98d0610dfb25c41e1865295de756405` and installed
  `agent/mapsim_license_agent.py` is 97,873 B at
  `806f8b99682717200b53edfd7eb8a86bad8b5416b5efc55e3cfb25dcfc4ab66b`, both **byte-identical**
  to the published files and equal to this repository's working tree once its CRLF pairs
  (5,211 and 2,406) are normalised. `mapsim-dashboard-update.timer`
  (`OnBootSec=2min`, `OnUnitActiveSec=1h`, `Persistent=true`) logged its own writes:
  `control center updated to 1.7.3` (Dec 09 05:12:08) then 1.7.5, 1.7.7, 1.7.8, 1.7.9 and
  `1.8.0` at Dec 09 14:21:08 - the same second as the installed file's mtime, with nobody
  logged in. The licence-refresh service reported the Agent series on its own hourly run
  (`agent=2.3.2` to Dec 09 05:12, `agent=2.3.5` from 06:13, `agent=2.3.7` from Dec 10
  03:34, `status=ACTIVE` at 08:39), and the host still keeps `bak-2.3.0` (63,700 B,
  `AGENT_VERSION = "2.3.0"`) and `mapsim-menu.sh.bak-1.3.5` (118,330 B, `MENU_VERSION=1.3.5`)
  from 2026-11-29, so one install has carried 1.3.5 → 1.8.0 and 2.3.0 → 2.3.7 without a
  rebuild. Platform facts recorded for the claim's own sake: `Linux 5.15.0-190-generic
  x86_64`, `Python 3.10.12`, `GLIBC 2.35-0ubuntu3.14`.

### Changed
- **Documentation only.** `Dashboard_Release/README.md` (+90/−6): the closing paragraph
  that still spoke of Agent **2.3.5** on its old channel and website **1.16.1** is replaced,
  and a new section **"Real updates observed on installed machines (2026-12-10)"** carries
  both tables above, the journal excerpt, and the limits below. The repository's other
  `menu 1.7.3` headings are left alone deliberately - they name the release that introduced
  a behaviour, which is what a reader diffing an old install needs.
- **The companion website figure moved in prose from 1.16.1 to the live 1.16.5**, read from
  `https://shop.mapsim.shop/v1/version` on 2026-12-10 (`1.16.5`, commit `73ba5e7`,
  `built_at 2026-12-10T05:24:01Z`), not from a deployment log.

### Still open after this change set
- **macOS carries no execution claim.** No Mac was available to install on, so the
  `macos-arm64` / `macos-x64` smoke results in the manifest are CI evidence about the build
  runners, not about customer hardware.
- **The Linux witness is the source path only.** `AGENT_BIN` (`$AGENT_DIR/dist/mapsim-license-agent`)
  exists nowhere on that host and a root-visible search found no copy of the frozen
  `mapsim-license-agent-linux-x64` binary, so the published Linux archive remains
  manifest-verified and unexecuted.
- **One Linux step was manual.** The Agent write at 2026-12-10 03:01:29 falls inside an
  interactive session (`mapsim pts/0 Thu Dec 10 02:56:44 → 03:03:12`, history ending in
  `Mapsim_BOT`); the menu chain was unattended, that single Agent step was not.
- **The second Windows machine is testimony.** The owner reports the laptop updated too; it
  has not been read back, so nothing here claims its hashes.
- **A stale copy is recorded, not cleaned:** `agent\mapsim_license_agent.py` on the Windows
  box is still 2.3.2 (72,333 B, `3972b25edaa5ac8d…`) because Windows runs the frozen EXE.
  Removing it is the owner's call, and no installer on this side deletes it.
- **No binary was rebuilt or republished by this change set**; the dashboard staged-rollback
  test the previous entries carried is untouched.

## [v24.0.59] - 2026-12-10

### Published
- **Agent 2.3.7 is a release now, not an attempt** (owner's decision; recorded here). The
  `agent-v2.3.7` tag annotated `f3ad0c1` -> `64c817a`, the commit whose smoke gate still
  demanded a wiped `device.json`, so the tag described a build that died on all four
  runners and published nothing. It was re-pointed to `e9f8a9a`, the v24.0.58 commit that
  corrected that gate, and that is safe rather than a convenience: `Agent/mapsim_license_agent.py`
  is byte-identical between the two commits (blob `d4bfe65e3109dee28f392e7fa02545a20b276645`,
  and `e9f8a9a` does not touch that file at all). What shipped is therefore the source the
  tag always claimed to describe, gated by the harness that finally matches it. New
  annotated tag object `344658ee213af90b15a4f266a2e552e0e4d9c20a`. GitHub was asked by
  deleting the ref and pushing it again, because only tag *creation* reliably starts a tag
  workflow - moving a tag in place would have published nothing.
- **What the pipeline then produced** (run `48494987852`, conclusion `success`): `agent tests`
  passed on all four runners, `agent build` passed on all four, and `publish agent release`
  ran instead of being skipped. Release `agent-v2.3.7` (id `476302858`, published
  `2026-12-10T07:23:28Z`) holds 19 assets: four archives, each with a `.sha256`, a `.json`
  build record and a `.SHA256SUMS`, plus `mapsim-agent-2.3.7-manifest.json`, one combined
  `SHA256SUMS` and `RELEASE_NOTES.md`. The manifest declares `product=mapsim-license-agent`,
  `version=2.3.7`, `tag=agent-v2.3.7` across four artifacts, every one recorded
  `smoke=passed` on commit `e9f8a9a`, with PyInstaller 6.22.3.

| Target | Archive | Bytes | SHA256 | Signing as recorded |
|---|---|---|---|---|
| `windows-x64` | `mapsim-license-agent-windows-x64.zip` | 8,882,195 | `65e9280e34e8ae895d4976e6e04d1c2da553524fed267b744333797e5163f8e1` | `unsigned` |
| `macos-arm64` | `mapsim-license-agent-macos-arm64.tar.gz` | 8,005,725 | `59ee84c503d6c2075ca2914f54755c8b858330198da5401b9200bb6e2c21fde1` | `ad-hoc`, `notarized=false` |
| `macos-x64` | `mapsim-license-agent-macos-x64.tar.gz` | 8,657,979 | `b5f45975621c3c8bf4849da854bfb165f8a232c3e6ea608bfbe2953b3cf89573` | `ad-hoc`, `notarized=false` |
| `linux-x64` | `mapsim-license-agent-linux-x64.tar.gz` | 21,111,886 | `8161b3875dda629ea11238d7498e7e0e8c0cfc4dbd3801f9301269ea03c06303` | n/a |

### Verified
- Every download link answers **HTTP 200** under
  `github.com/MAPSIM-co/Mapsim_Assistance_Bot/releases/download/agent-v2.3.7/` - four
  archives, the manifest, `SHA256SUMS` and `RELEASE_NOTES.md` - and the bytes pulled down
  here re-hash to the digests above; the per-target `.sha256`, the `.SHA256SUMS` files and
  the manifest agree with each other and with the release API's own `sha256:` digests. Each
  tarball contains exactly one member, `mapsim-license-agent`, stored at mode `0755`; the
  zip contains `mapsim-license-agent.exe`.
- The **published Windows binary** was executed on a real machine: extracted from the
  release asset, run with a throwaway `MAPSIM_STATE_DIR` and `MAPSIM_API_URL` pointed at a
  closed loopback port, it answers `mapsim-license-agent 2.3.7`, and `Agent/smoke_test.py`
  driven against that same executable reports `smoke test ok: 9 groups, 10 invocations`. The
  gate that blocked this release therefore passes against the artifact CI actually produced,
  not only against the source wrapper used in v24.0.58.
- **The Windows customer path was walked with the real bytes, not a fixture.** Re-running
  the menu's own selection predicate over the live release list - skip drafts and
  prereleases, keep `^agent-v(\d+\.\d+\.\d+)$`, order by `[version]` - answers
  `agent-v2.3.7` ahead of `agent-v2.3.5` and `agent-v2.3.2`, so an installed 2.3.5 machine is
  offered this release rather than the old one. The `windows-x64` manifest row names
  `mapsim-license-agent-windows-x64.zip`, that asset answers HTTP 200 and hashes to
  `65e9280e...`, and the executable taken out of it hashes to
  `9b02d081b748b2378a6cbb7322059b50fffc15be7f53f7c9058dfe655ef166ac` - the very
  `binary_sha256` the manifest recorded - under the case-exact inner name
  `mapsim-license-agent.exe`, the only name `Install-AgentBinary` accepts. That executable
  answers `mapsim-license-agent 2.3.7` with exit 0 and the pattern at
  `mapsim-menu.ps1:1476` (`(?m)\b(\d+\.\d+\.\d+)\s*$`) reads `2.3.7` out of the answer, so
  the status header will not fall back to *unknown*. `Tools/test_menu_agent.ps1`, the
  isolated upgrade harness (no tasks, no network, no real install), passes on this machine
  including the corrupt-digest, locked-file and failed-read-back rollbacks.
- **macOS and Linux reach a customer as source, and that source is the same module CI
  froze.** `mapsim-menu.sh` has no binary download path; it installs
  `https://raw.githubusercontent.com/.../main/Agent/mapsim_license_agent.py`, which today
  serves 97,873 bytes whose git blob id is `d4bfe65e3109dee28f392e7fa02545a20b276645` -
  identical to the file the tagged commit carries and therefore to the input of all four
  frozen artifacts. A POSIX customer and a Windows binary customer are running the same
  Agent code, 2.3.7 on both sides.
- **Dashboard compatibility**, which is the reason 2.3.5 was still the newest downloadable
  Agent: `dashboard-v2.4.2` bundles this very `d4bfe65e...` blob, and
  `Dashboard_Release/build.py::validate_bundled_agent` refuses a build only when the bundled
  Agent sits below `AGENT_FORMAT_FLOOR = "2.3.3"` or behind the newest published `agent-v*`.
  Bundled 2.3.7 against published 2.3.7 satisfies the guard in both directions, so no
  dashboard rebuild was needed and no verifier path rejects a 2.3.7 lease on a 2.4.2
  dashboard. The check is a build-time gate; there is no runtime Agent-version refusal to hit.
- **The licence panel now says it shipped.** Reading the live GitHub API through
  `app/services/product_releases.py` (website 1.16.5) returns `agent-v2.3.7` as the latest
  Agent release with all four platforms available, their `sha256:` digests matching the
  manifest, and the manifest asset present - and `_unpublished_tag()` answers `''`, so the
  `pending_tag` that function was written for, the 2.3.7-tagged-but-never-published case, is
  gone from the system page.

### Changed
- Documentation only, plus one docstring: `README.md` (version table: Licence Agent
  `2.3.5` -> `2.3.7`, live dashboard -> `2.4.2`, control centre -> `1.8.0`, delivery change
  set -> this entry with the newest tag named beside it), `Dashboard_Release/README.md` (which
  Agent a customer gets from the binary channel now, and why a first-run OS prompt is not a
  licence fault), `Agent/build_agent.py` (usage example `--expect-version 2.3.5` -> `2.3.7`,
  which the version-constant step would have refused on this source).

### Not verified here
- A live **menu install/update** on the owner's Windows machine (`Get-AgentRelease` ->
  `Install-AgentBinary`) is still the owner's test, and neither the macOS nor the Linux
  artifact has been executed on native hardware by this change set - this machine has no WSL
  distribution and no container runtime, so the Linux ELF binary cannot even be started
  here as an experiment - and those two rows rest on
  their own CI runner's smoke result plus the archive shape and the CPU type read out of the
  published bytes, not on a local run. What stays the owner's test is the menu-driven
  install itself: writing into `%LOCALAPPDATA%\MapsimDashboard\agent`, keeping the old EXE as
  `.previous`, reconciling the renewal task, and the SmartScreen prompt the unsigned binary
  will raise once. This machine has no standalone Agent EXE at the path the menu uses
  (`...\agent\dist\mapsim-license-agent.exe`), so the upgrade-over-an-existing-install case
  can only be observed on a machine that has one.
- **(annotated 2026-12-10 by v24.0.60)** Two of the sentences above are now closed and two are not:
  the owner's Windows machine really did run the menu-driven upgrade over an existing install and
  kept the previous release's own bytes as `.previous`, and the Linux artifacts have been read back
  off a host that updated itself unattended. What stays exactly as written here is the
  **macOS** row and the **frozen Linux binary** - neither has been executed on real hardware.
  See `## [v24.0.60]` and `Dashboard_Release/README.md`, "Real updates observed on installed machines (2026-12-10)".

## [v24.0.58] - 2026-12-10

### Fixed
- **The Agent release gate no longer argues with the Agent it gates** (`Agent/smoke_test.py`, licence **Agent 2.3.7**). `agent-v2.3.7` is tagged on `64c817ac849bde39218067b40d663bff5061539b` and published **nothing**: `agent tests` passed on all four runners, `agent build` failed on all four at the build step, and `publish agent release` was skipped. All four annotations read `smoke check failed: uninstall removed device.json - ['device.json']`. The source was not at fault - check 9 was still enforcing the pre-2.3.6 rule that v24.0.54 deliberately broke, and because **2.3.6 was never tagged**, 2.3.7 was the first time the mismatch met a release gate. What it costs a customer: the newest downloadable standalone Agent is still **2.3.5**, so a binary install carries neither the `device_id` retention that closes the "this licence belongs to another machine" cycle nor the `KEYSTORE_UNREADABLE` split, while `dashboard-v2.4.2` - built from the same commit - already bundles the 2.3.7 verifier. Check 9 now asserts the shipped contract: the lease, the lock, the keyring, the stamp, the device key in all three shapes and the log must be gone; `device.json` must survive with the **same** `device_id` and no `serial`/`lease` field; the serial probe must appear in no surviving file; and a following `verify --json` must answer `NO_LEASE` with `management=true`.
- **The build script stopped promising archives that do not exist** (`Agent/build_agent.py`): the artifact table claimed `mapsim-license-agent-macos-{arm64,x64}.zip`. `package()` zips only a Windows `.exe` or an `.app` bundle, and the Agent is frozen `--onefile`, so both macOS targets ship `.tar.gz` exactly like Linux - which is what `agent-v2.3.5` really published. The admin panel carried the same invented filename and reported a complete release as an incomplete one.

### Changed
- **Downloads are documented as tag-pinned, never `latest`** (`Agent/BUILD.md`, `Agent/build_agent.py`, `README.md`): GitHub resolves `releases/latest` to the newest release of *any* product in this repository and looks for the asset only afterwards, so while `dashboard-v2.4.2` is the newest release every `releases/latest/download/<agent asset>` link redirects into it and answers 404. No live path depends on it - `mapsim-menu.ps1` resolves `releases/download/<tag>/<name from manifest>`, `mapsim-menu.sh` pins an explicit version, and the website's bundle picker selects the newest `agent-v*` release on its own - so this is a landmine for the next installer rather than an outage today. The README link now names the release list and says which release holds the dashboard archives.

### Verified locally
- The rewritten harness was **run end to end against the real Agent code path** (`mapsim_license_agent.py` behind a throwaway command wrapper, an isolated `MAPSIM_STATE_DIR`, `MAPSIM_API_URL` pointed at a closed loopback port): all nine groups pass over 10 invocations, exit 0. The post-uninstall file set was read from disk before the assertions were written - after `uninstall` the state folder holds only `device.json`, and the next `status` / `verify` still read the machine as `NO_LEASE`. No PyInstaller artifact was produced, so the frozen-binary proof still belongs to CI.
- Agent unit suite (`Agent/tests`, `unittest discover`): **231 passed, 6 skipped** - unchanged.
- No MT5, trading setting, licence activation, credential or owner scheduled task was touched, and no `.mq5` / `.mqh` file was modified. `AGENT_VERSION` stays **2.3.7** and the `agent-v2.3.7` tag is untouched: re-pointing a tag publishes compiled binaries, which is the owner's decision. This change set is harness and documentation only.

## [v24.0.57] - 2026-12-09

### Fixed
- **An out-of-date dashboard build no longer reports an active licence as tampered with** (licence **Agent 2.3.7**, dashboard gate **2.3.0** / release **2.4.2**, menu **1.8.0**). v24.0.56 gave each block its own sentence, which is how the owner's laptop fault was finally named: `LEASE_TAMPERED`. The cause was never tampering. `lease_gate` imports the copy of `mapsim_license_agent.py` that `Dashboard_Release/build.py` stages from this repo's `Agent/` folder, so a released dashboard adjudicates licences with a **frozen** verifier - dashboard 2.4.0 carries Agent 2.3.2. Agent 2.3.3 sealed the device key with its own DPAPI entropy (`DPAPI_ENTROPY = b"mapsim.license.agent.v1"`), and 2.3.2's `KeyStore.load()` returns `None` for the 262-byte `device.key.dpapi` a 2.3.5 install writes. `evaluate()` then reaches the local-stamp branch with no key, cannot reproduce the stamp, and returns `LEASE_TAMPERED` / `integrity stamp`; that is a `kind="support"` code, so the gate served "This licence is locked" for a serial the server still calls ACTIVE and the installed Agent still accepts. The customer was told he had edited his licence files because our release chain was behind.
  - **Agent → 2.3.7** (`Agent/mapsim_license_agent.py`): the unreadable key is separated from the wrong key. `KEYSTORE_CODE = "KEYSTORE_UNREADABLE"` is returned when `key is None` at the stamp check - before any accusation of local editing - with `entries=False, management=True`, the payload and the note `device key unreadable`; `KeyStore.has_material()` distinguishes "a key file is here that I cannot open" from "there is no key", and the event is written once per process to the Agent log (`KEYSTORE unreadable (sealed by another build or another Windows user)`) so the evidence survives the screen. A key that *is* readable and still disagrees keeps `LEASE_TAMPERED` / `integrity stamp`.
  - **Gate → 2.3.0** (dashboard repo): `KEYSTORE_UNREADABLE` is a **self** code - `ok=True`, a bilingual message naming the installed dashboard as the older half, `support_site` never emitted, and the fix named as install/update dashboard (main menu item 4) then a licence refresh. It also relabels an old bundled verifier's `LEASE_TAMPERED` when the note is exactly `integrity stamp` *and* the gate could not read the key, so the corrected reading does not depend on the Agent copy inside the build. Nothing is bypassed: the Ed25519 signature, key id, `nbf`/`exp`/grace, `MAX_LEASE_SPAN` and product are all verified before the stamp, and the one check that follows it - the device binding - is re-done by the gate, so another machine's lease returns `DEVICE_MISMATCH` and still locks.

### Changed
- **The release chain can no longer repeat this** (`Dashboard_Release/build.py`, `Tools/test_build_guard.py`): `validate_bundled_agent()` runs before any staging and refuses the build when the Agent it is about to bundle carries no readable `AGENT_VERSION`, sits below the key-format floor **2.3.3** (the first Agent that opens both seals), or is behind the newest published `agent-vX.Y.Z`. A maintainer can still ship knowingly with `--allow-agent-skew`, and an unreadable GitHub answer degrades to a warning instead of failing an offline build.
- **Menu → 1.8.0** (`mapsim-menu.ps1` + `mapsim-menu.sh`): the licence screen now asks **both** halves of one licence. `Get-LicenseSkew` compares the installed Agent's verdict with the installed build's `--license-check` answer (`Get-DashboardAnswer`, cached 60 s, dropped after every licence action, asked only when the Agent says ACTIVE or GRACE) and, when only the build refuses, prints `verdict : agent ACTIVE / dashboard LEASE_TAMPERED`, warns that the build refuses a licence the agent accepts, and points at main menu item 4 - the control centre is the one component that still self-updates, so it is the only thing that can rescue a customer stuck on an old dashboard. The `Dashboard` row of the licence menu carries the same warning, `Get-LicenceNextStep` explains `KEYSTORE_UNREADABLE` as another build's seal rather than a damaged file, and four Persian entries were added.

### Verified locally
- Agent suite (`Agent/tests`, `unittest discover`): **231 passed, 6 skipped**.
- Dashboard suite (each file from its repo root, `PYTHONPATH=.`): `test_analyzer_dashboard` 5, `test_analyzer_engine` 19, **`test_lease_gate_errors` 28** (9 new, `AnUnreadableDeviceKey`), `test_system_blockers` 11, `test_versions_updates` 21, `test_web_data_integrity` 43 - **all OK** (one `test_versions_updates` run aborted on a network read and passed unchanged on re-run).
- `Tools/test_build_guard.py`: **harness ok** - floor enforced, a verifier behind the published Agent refused, `--allow-agent-skew` honoured, an unreadable GitHub answer non-fatal, tag shape matched.
- `mapsim-menu.ps1` parses clean (AST, 0 errors); `mapsim-menu.sh` passes `sh -n`. `Tools/test_menu_170.ps1`, `Tools/test_menu_170.sh` (Git Bash) and `Tools/test_menu_agent.ps1` all pass, the first two moved to 1.8.0 with skew-detection and Persian assertions.
- Reproduced read-only (`_scratch/_keystore_probe.py`, no real state directory touched): a `device.key.dpapi` sealed with the current entropy is 262 bytes, is re-read correctly by Agent 2.3.7, and returns `None` for a verifier carrying no `DPAPI_ENTROPY` - the 2.2.5/2.3.2 class the owner's installed build bundles. That is the whole fault in two lines, and `create()` confirms a 2.3.5-class install leaves exactly that one file. Gate behaviour on top of it is pinned by the 9 new `AnUnreadableDeviceKey` tests, which assert `KEYSTORE_UNREADABLE` / `kind=self` / `ok=yes` for precisely that `key is None` answer and a locked page for every neighbouring case.
- No MT5, trading setting, license-activation credential or owner scheduled task was modified. **Release note:** the Agent fix reaches binary customers only after `agent-build`/`agent-release` publishes **2.3.7** (and note that **2.3.6** was never tagged or published); the dashboard fix needs a `dashboard-v2.4.2` build. The menu and the `.py` fallback carry both immediately.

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
