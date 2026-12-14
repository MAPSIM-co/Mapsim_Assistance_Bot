<div align="center">

# Mapsim Assistance Bot

**The MetaTrader 5 assistant that decides with you — and proves it afterwards.**

Hardware control · rule engine · position & recovery management · read-only live dashboard
<br />Windows 10/11 · macOS 12+ · 64-bit Linux

![Mapsim dashboard — general overview](https://raw.githubusercontent.com/MAPSIM-co/Mapsim_Assistance_Bot/main/Product/Mapsim_Dashboard_Overview.png)

</div>

> **First time here?** Start with [`START_HERE.md`](START_HERE.md) — the complete
> first-run tutorial (English and Persian): install, buy the serial, activate it,
> run the Expert and open the dashboard. Everything below is the product view;
> that file is the hands-on view.

---

## What this is

Mapsim Assistance Bot is a trading assistant for MetaTrader 5 built as one system
in three parts:

| Part | What it does | Where it lives |
|---|---|---|
| **Mapsim Device** (hardware, optional) | A USB controller you can trade through — entries, partials and closes by hand, with a physical confirmation step in front of every one of them. | separate download, see below |
| **Mapsim Assistance Bot Expert** | The Expert Advisor on your chart: it evaluates the rules, manages the position, watches the trading window, raises the alarms and writes the audit trail. | `MQL5\Experts\Mapsim_Assistance_Bot\` |
| **Mapsim Live Dashboard + control centre** | A read-only browser report of what the Expert is doing, plus the menu that installs, licenses and updates everything. | your machine, `http://127.0.0.1:8765` |

One serial covers the Expert and the dashboard. The dashboard **never sends an
order and never writes** to MetaTrader 5 or to the Expert — it reads what the
Expert already recorded.

### Two products, one tree

The Expert described here is the **Assistance** product. The **Full Automatic**
product is the same engine, the same include tree and the same release number,
with one difference and one only:

| | **Mapsim Assistance Bot** (this repository) | **Mapsim Full Automatic** |
|---|---|---|
| On a level break | Draws the arrow, sounds the alarm, writes one log line and one `Signal_Consumed_Events` row (`ACTION: NO ORDER SENT`) — and waits for you. | Sends the order itself. |
| Who presses the trigger | You do: **Ctrl+1** buys, **Ctrl+2** sells. | The Expert does. |
| Magic number | `MAPSIM_MAGIC_ASSISTANCE` | `MAPSIM_MAGIC_AUTOMATIC` |
| Licence entitlement | `ENTRY_MANUAL` — the Assistance licence deliberately never asks for the automatic-entry right | the automatic-entry right |
| Everything else | SL/TP, partial ladder, break-even, recovery, resets, session, records, alarms | identical |

The input `Active_or_DActive_trade` exists in this source and has no power here:
no setting can make the Assistance Expert trade by itself, and the input's own
label says so rather than letting you hunt for a switch.

Positions you open yourself in the MetaTrader desktop or mobile app carry magic
`0`. They never enter the rule geometry, are never adopted by a rule decision and
are never closed by one: the Expert sees them, counts them and says which
positions are yours.

The shop sells these as two products, and since licence platform v1.15.2 both the
customer's panel and the operator's licence list carry a product badge on every
row, so a serial can never be mistaken for the other one.

---

## What the Expert does

### The structure it reads

* M1 candles are rebuilt from the terminal's own history (depth configurable,
  1500 bars by default) into pivots, `ValidLevel`s, KAF and SAGHF zones, and order
  blocks with their mid-line and their delivery-price lines — the OB+ HIGH/OPEN and
  OB- LOW/OPEN pair, each with its own colour, style and width, plus a separate
  engolfing variant.
* A level is *broken* in one of two directions, and the breaking candle, the
  direction consistency and the break-to-entry distance are all checked before a
  signal exists at all. A stale `ValidLevel` is retired rather than traded, and one
  break alerts **once**: the level is consumed, so the same broken line cannot
  shout at you on every tick (`Enable_Signal_Dedup`).
* After a structure reset the entry path waits for the rebuild to settle
  (`Enable_Structure_Ready_Gate`, `Structure_Ready_Wait_Seconds`), because a
  half-rebuilt structure is a different structure.

### The rule file

* Rules live in `Mapsim_TradingRules.csv` in the terminal's `Files` folder — the
  customer's own file, with its in-session and out-session columns, priority
  order, target count, TP override and per-rule partial and trial settings. It is
  read at startup and re-read the moment the file's date or size changes:
  **editing a rule needs no restart**.
* The engine matches in priority order, evaluates once per tick
  (`Rule_Engine_Once_Per_Tick`), and its verdict — `CAN TRADE` with the reason — is
  what gates the two hotkeys. Every evaluation, accepted or refused, is recorded
  with the gate that stopped it.
* The rule system is governed by three masters and all three have to agree: the
  licence must carry `RULES_APPLY`, the inputs `Rules_Control_Enabled` and
  `Rule_System_Status` must both be on, and the chart's **PAUSE RULES** button must
  not be paused. When any one of them says no, the base EA rules govern, and
  `SL_Pips` / `TP_Pips` protect a position that has no stop yet. Pausing never
  removes a stop or a target that is already on a position.
* The live table is printed to the log on an interval you choose
  (`RuleTablePrintInterval`), so the rules in force right now can be read from the
  log without opening anything.

### Position management

* **Stop loss and take profit in pips** (`SL_Pips`, `TP_Pips`, each with its own
  on/off switch), a safety stop distance from the entry (`pips_safty_sl`), and the
  initial protection distances the Expert reads back for each position it owns
  (`TEM_ReadInitialProtection`) so a later rule cannot quietly rewrite the
  protection a trade was opened with.
* **A three-step partial ladder** — `P1` 30 %, `P2` 50 %, `P3` 50 % of the volume
  by default, each step independently switchable, each step optionally paired with
  a trial stop (`p1_trial_with_partall` … `p3_trial_with_partall`), guarded by a
  broker minimum volume and a maximum deviation. **Ctrl+3** is your own partial:
  one explicit target, one send, the same pending lock and the same reconciliation
  as the ladder.
* **A guard no partial can retreat through**: once a partial or trial step has
  moved a stop, nothing moves it backwards (`Guard_Partial_SL_No_Retreat`).
* **Break-even as an action, not a trailing stop**: `Auto_Break_Even_Mode` closes
  the open positions of a direction when price reaches break-even, with a spread
  buffer you set (`User_Bufer_Spread`) so the exit is real and not theoretical.
  **Ctrl+5 / Ctrl+6** turn that mode on and off from the chart, and they are a
  command: the state reports itself identically whichever key you pressed.
* **Volume computed from the account**, not typed in: `risk` as a percentage of
  balance, `pip_value_contract` per instrument class, `min_volume_in_broker`, and a
  default lot for the cases the calculation cannot serve.
* **Manual positions** you opened yourself are detected and reported, and where the
  product says so they join a running cycle as full members instead of being
  treated as strangers.

### The day's limits

* A maximum number of trades per day (`MaxDailyTrades`), counted on the chart in
  the `CDT = n OF 20` form.
* A daily profit ceiling (`Active_profit_loss_daily`, `MaxDailyProfitUSD`, with a
  manual variant `Active_profit_loss_daily_Manuall`): once the day has made what
  you asked it to make, `TEM_CheckDailyProfitLimit` refuses a new entry and says
  why.
* Momentum count (`AMPM`) and the equity threshold above which it applies
  (`Active_AMPM`) are evaluated in the same pass and appear in the same report.
* The daily **loss** side has no live switch in this build - the input is commented
  out in the source - so this page does not claim one, and an equity kill-switch
  does not exist at all (see *What this Expert does not do*).

### The trading day, on a New York clock

* The accounting day is **yours**: opening and closing hour and minute in New York,
  chosen from the terminal's own lists, with server time → UTC → New York converted
  and DST handled rather than assumed. That close is the start of the market-day
  break, not a strategy session — the panel keeps the two clocks apart.
* Resets run on a schedule — hourly, pre-session and post-session, plus the initial
  reset when you start inside a session — and never in the middle of a live
  session. A reset that was blocked while the terminal was closed is not quietly
  caught up afterwards, and a restart reconstructs the day instead of starting a
  new one. The RESET tab shows reached / blocked / skipped / waiting in four
  different colours, because those are four different facts.

### Recovery

* A recovery cycle is configurable from 1 to 9 rounds after the initial position
  (2 to 10 positions in total), with its stages, its own target selection, a group
  stop loss across the cycle, and a documented bypass matrix for the cases where a
  rule must not intervene.
* At the final stage you decide whether the group stops are removed or kept
  (`Recovery_Allow_Final_SL_Removal`), and whether every same-direction position on
  the symbol joins the running cycle as a full member
  (`Recovery_Adopt_All_Positions`).
* After a terminal restart or a disconnect the Expert rebuilds its state from its
  own database — **nothing is re-sent until the broker and the ledger are
  reconciled** (`NO RESEND UNTIL RECONCILED`), and a stop-loss removal the broker
  refused is retried and reported rather than assumed. The RECOVERY tab says what
  was recovered and from which source.

### The chart

* An information panel, a volume box and a daily P/L box, all of them yours to
  place and style: pixel offsets, widths, heights, fonts, sizes, colours, and a
  *show in front of candles* switch. The labels are the real ones —
  `Daily High =`, `Daily Low =`, `AMPM-15 =`, `Partial =`, `P1-30% =`,
  `SL Pips =`, `TP Pips =`, `Spread =`, `max.V =`, `Risk =` — and the arithmetic
  behind a partial can be displayed too (`_show_calculate_partal`) when you would
  rather check it than trust it.
* Three independent alarm channels — error, warning, daily profit and loss — each
  with its own box geometry, background, border, font, colour, sound file and
  duration, and 15 shipped sounds.
* Direction arrows with their own colours, sizes, glyph codes and offset from the
  candle, and daily high/low lines with configurable colour, style and width.
* **No modal popup on a signal, on purpose.** An `Alert()` box takes the focus at
  the exact moment you have to press Ctrl+1 or Ctrl+2, so the arrow, the sound and
  the log line carry the signal instead.
* A licence notice and a health notice on the chart, so the reason for silence is
  visible without opening a log.

### The records

* Every decision, entry, partial, reset, recovery step and refusal is written to a
  local SQLite database (its own schema, WAL, integrity guards, and a runtime
  reconciliation between the broker's deals and the Expert's logical entries) and
  to the Experts log, with a decision/correlation id that ties a signal, an
  evaluation and an order together across sources.
* The Expert publishes a JSON snapshot at a steady rate — that snapshot is all the
  dashboard reads. A day can be reconstructed afterwards from the database, the log
  and the snapshot, which is the point of the product.
* `sqlite3.dll` ships with the Expert and the chart must be allowed to use it;
  without it the Expert reports `DB_OFF` on the chart instead of trading without a
  memory.

### The licence gate

* A signed lease (Ed25519) written by the local Agent into
  `MQL5\Files\MapsimLive\license_lease.json`, verified at startup with a SHA-256
  self-test, **fail-closed**: an unverifiable lease means no trading rights, and the
  chart says which verdict it is in — `ACTIVE`, `GRACE` or `EXPIRED`.
* Entitlements are per capability (`ENTRY_MANUAL`, `ENTRY_RECOVERY`, `RULES_APPLY`,
  …), bound to this device and this terminal, and the server can revoke a serial —
  the Expert notices instead of waiting for the lease to lapse.
* Removing the Expert from a chart does not remove the licence state it protects,
  and the three v1 text boxes (licence, user name, password) are gone from this
  build: one serial, activated once, drives both halves of the product.

---

## The live dashboard

Thirteen tabs, one page, refreshed live: GENERAL, TRADES, STRUCTURE, RESETS,
RECOVERY, RULES, LOG, PERFORMANCE, MARKET, ACTIVITY, LINK, ANALYZER, SYSTEM. It
reads the snapshot the Expert writes; it does not touch the terminal.

* **RULES** — the decision trace and not just the rule list: the last evaluations
  with the gate that stopped each one, and the CSV the Expert actually loaded.
* **SYSTEM & licence** — licence state, what the licence allows, the data path, the
  version of every part with a one-press update, a health checklist and the
  diagnosis list *"why this bot is not trading"*.
* **LOG** — the Experts log inside the page: live capture, clear, save, scroll and
  auto-scroll, in the time domain you asked for.
* **ANALYZER** — the cross-source investigation tab: the Expert's log, its
  databases and the statement read together into an evidence-backed report in
  English and in Persian. Sold as an add-on, and its engine is the same one the
  standalone Mapsim Detective Analyzer runs.
* **LINK** — point the same page at a VPS over SFTP. The password stays in memory
  and nothing is stored on disk.
* **Read-only by design** — no order buttons anywhere. The dashboard can be opened
  on a phone from another network without it becoming a trading surface.

---

## The control centre (`Mapsim_BOT`)

One menu installs, licenses, starts, stops, updates and removes everything, and
asks only when a decision is genuinely yours to make. The Windows menu is bilingual:
press **L** for Persian; the current POSIX menu uses English. The option list is
below, and the numbers have
been stable across releases on purpose.

---

## Your rules stay yours

Two ways to edit the rule file, and neither needs a support ticket:

* **The shop's rule panel**, on your customer account, so a change can be made from
  another machine.
* **Mapsim Rules Studio**, the offline twin on your own computer: add and edit every
  column in both the in-session and the out-session halves, see all rules in one
  table, reorder them (equal priorities take the first row), copy, disable or delete
  a row without disturbing the others, import an existing file by path or by
  pasting it, write the CSV straight into `MQL5\Files`, or download the same bytes
  wherever you want them. It runs on plain Python with nothing installed, needs no
  licence and no internet, and sends nothing anywhere.

---

## Three parts, one release

The dashboard, the control centre and the Expert are one product released on
three lines. Both places that show versions show all three, side by side, against
what this repository publishes:

| Part | Current line | Where the number is printed |
|---|---|---|
| Product delivery change set | `v24.0.66` (this changelog; the last tagged delivery is `v24.0.62`, because menu 1.9.1, Agent 2.4.0 and dashboard 2.4.3 ship on their own channels - the menu through `main` self-update, the Agent through `agent-v2.4.0`, the dashboard through `dashboard-v2.4.3`) | Git tag/changelog; not the EA code version |
| Expert code | `24.0.48` | owner-confirmed source identity recorded in the build catalogue; hash proves bytes, not compiler metadata |
| Live dashboard | published `2.4.3` (`dashboard-v2.4.3`, run `49362483523`, smoke passed on all four platforms) | masthead, footer, SYSTEM tab |
| Control centre (Windows · macOS · Linux) | published `1.8.0` · in this tree `1.9.1` (the account gate; 1.9.1 splits the code-14 sentence) | menu header, `1) Status`, SYSTEM tab |
| Licence Agent | published `2.4.0` (`agent-v2.4.0`, run `48939733792`, smoke passed on all four artifacts) | `mapsim-license-agent --version`, `status` |

The control centre is one program kept in two files, `mapsim-menu.ps1` and
`mapsim-menu.sh`, and both files carry the same number: what the SYSTEM tab calls
*Control centre* is the version of the menu you are looking at, on whichever
system you run it.

As of 2026-12-10 these are not only published numbers. Both rows above that a
customer installs have been read back off machines that updated themselves - the
Windows control centre re-hashes to the file served from `main`, its Agent EXE and
its retained `.previous` match the `agent-v2.3.7` and `agent-v2.3.5` manifests
respectively, and a Linux x86_64 host logged its own unattended pass from menu 1.7.3
to 1.8.0. `Dashboard_Release/README.md` carries the digests, the journal and the two
things this still does not prove: macOS execution and the frozen Linux binary.

![Mapsim dashboard — SYSTEM tab versions and one-press update](https://raw.githubusercontent.com/MAPSIM-co/Mapsim_Assistance_Bot/main/Product/Mapsim_Dashboard_System_Versions.png)

*The screenshots on this page come from the dashboard's built-in demo feed
(`mock_feed`), so no customer account data appears in them.*

### Keeping itself up to date

Nothing here needs the customer to remember a version number:

1. **The Expert installs into its own folder.** `9) Expert Advisor: install /
   update` puts the compiled Expert in `MQL5\Experts\Mapsim_Assistance_Bot\`,
   together with the SQLite library, the sounds and — when a release carries one —
   the include archive. Only `Mapsim_Assistance_Bot.ex5` remains in the product's
   Experts folder. Previous flat and nested variants are moved to `ea-backups`
   beneath the menu configuration folder, outside MetaTrader's active Experts tree.
2. **A new release installs itself.** With the update policy on **auto**, the menu
   updates the dashboard, its own file and the Expert at start, and an hourly
   background task does the same on a machine where nobody opens the menu (a
   scheduled task on Windows, a timer on macOS / Linux). A published Expert is
   therefore replaced on the trader's machine without him hunting for it — the only
   thing left to do is re-attach it to the chart. Unattended EA updates revisit
   previously selected terminals only. Older POSIX installs without a saved terminal
   list need one interactive selection in the Expert menu before automatic updates.
   Windows menu 1.7.3 also updates the installed Agent, migrates existing renewal
   actions to the standalone EXE, and reports a retained old version as an incomplete
   upgrade. Removed schedules stay removed; task settings and identity are preserved.
3. **One press updates everything.** Press **U** in the menu, or the green
   **Update everything now** button on the dashboard's SYSTEM tab. Both run the
   same code path, so the two entry points cannot drift apart. The button only
   works on the computer that runs the dashboard: a link opened on another device
   can read the versions and cannot install anything.
4. **The policy is yours.** `13) Update policy` (Windows) / `14)` (macOS, Linux)
   chooses **notify** (default — you are told, you decide), **auto** (install by
   itself) or **off**. Updates never touch MetaTrader 5 settings, your chart or
   your data.

### Which compiled Expert gets installed

MetaEditor compiles an Expert for **one instruction set at a time**: *X64 Regular*,
*AVX*, *AVX2 + FMA3*, *AVX512 + FMA3*. That choice is not a speed dial. A machine
without the unit does not run the file more slowly — MetaTrader 5 refuses to load it
and writes one line into `MQL5\Logs\YYYYMMDD.log`:

```text
your CPU architecture does not allow to run the file 'Mapsim_Assistance_Bot.ex5': AVX2 required, you have X64 only
```

An accelerated binary cannot serve every customer, and a filename cannot prove CPU
compatibility. The portable build is the browser default. The authoritative catalogue
and all four targets now share this directory:

```text
Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/
    |-- index.json     catalogue with actual EA version, target hashes and sizes
    |-- targets.env    the same rows for the shell menu
    |-- README.md      owner drop-in and verification instructions
    |-- x64-regular/Mapsim_Assistance_Bot.ex5
    |-- avx/Mapsim_Assistance_Bot.ex5
    |-- avx2/Mapsim_Assistance_Bot.ex5
    `-- avx512/Mapsim_Assistance_Bot.ex5
```

There is no flat duplicate in the repository. The installer selects one target and
places it at `MQL5/Experts/Mapsim_Assistance_Bot/Mapsim_Assistance_Bot.ex5`.

`Tools/ea-builds.ps1` writes both listings from the real files, and `-Mode Verify`
fails on any disagreement, so a row cannot claim a build that is not there. The
repository's own CI (`ea-builds.yml`) runs it on every push.

**How the control centre picks**, from `1.7.2` on — on a machine, where the CPU can
actually be asked:

| What you do | What is installed |
|---|---|
| nothing (default), or `Mapsim_BOT -ExpertBuild best` | the highest published target with verified CPU requirements; unknown capabilities use `x64-regular` |
| `Mapsim_BOT -ExpertBuild portable` | explicitly select the portable `x64-regular` build; missing portable is an error |
| `Mapsim_BOT -ExpertBuild avx2` | exactly that target, or a refusal that says why |
| after an install or on the next menu run | a fresh Mapsim-specific architecture refusal triggers a verified portable fallback; unrelated Experts and old refusals do not |

Windows uses documented `IsProcessorFeaturePresent` values 39/40/41 for OS-enabled
AVX/AVX2/AVX512F and checks CPUID FMA separately. Linux intersects logical-CPU flags;
macOS queries AVX, AVX2, AVX512F and FMA independently. ARM emulation is conservative.
An unsupported or unverified accelerated pin is refused before installation.

Selected and fallback files must match both SHA-256 and byte count in `targets.env`.
Each destination is staged, replaced atomically and read back before success is
reported. State includes the installed target, digest and size. The two menus use
`-ExpertBuild` (PowerShell) and `--expert-build` (POSIX) respectively.

All four builds are maintained separately. X64 Regular remains mandatory and is
what the browser download serves. AVX2 does not prove FMA, and CPU model names are
not used as capability evidence. No performance improvement is claimed without
benchmarks. Imported `.ex5` bytes and hashes are verified; the installer cannot
independently establish which source revision or compiler target produced them.

فارسی: منوی ۱٫۷٫۲ بهترین بیلد با پشتیبانی تأییدشدهٔ پردازنده را انتخاب می‌کند؛ اگر
تشخیص ممکن نباشد، نسخهٔ قابل‌حمل انتخاب می‌شود. فایل‌های قدیمی خارج از پوشهٔ فعال
اکسپرت پشتیبان‌گیری می‌شوند و فقط یک فایل با نام ثابت باقی می‌ماند. «اجرای خودکار
داشبورد» با «زمان‌بند تمدید Agent» متفاوت است؛ وضعیت Ready اثبات تمدید موفق نیست.

**Publication channels are separate.** Menu 1.7.3 resolves `main` to an immutable
commit, reads the actual EA version from that catalogue and downloads the matching
commit archive. A changed catalogue can update bytes even when the EA code version
is unchanged; explicit legacy tag installs remain a separate path. The website pins
its configured repository/ref and binds cached downloads to that content. Menu
self-update reads `main`; Agent and dashboard use their own release channels.
Product tags record delivery snapshots, not compiled EA versions. A tag or commit
is not proof of site deployment.

---

## Where your files are: one product, two doors

After you buy, you should not have to guess where anything is.

* **The shop's own shelf** — sign in at <https://shop.mapsim.shop> and open
  **Downloads** (`/app/downloads`). It shows the Expert, the dashboard builds, the
  Agent and the menu folders **exactly as this repository holds them**: file names,
  sizes, the machine each file runs on, and two buttons per row — take the file, or
  see it on GitHub. The same page lists the published releases with their packaged
  files, and it is the page the checkout and every licence card point at.
* **This repository** — the same files in the same folders, for anyone who prefers
  Git: `Expert/Meta_trader_5/` (the compiled `.ex5`, `sqlite3.dll`, the sounds),
  `Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/` (the four CPU targets and
  catalogue), `Agent/`, `Dashboard_Release/`, and the release archives under
  [Releases](https://github.com/MAPSIM-co/Mapsim_Assistance_Bot/releases).

The shop reads GitHub on a timer and caches the answer, so the version published
here appears there without anybody editing a website — and the number you read on
the front page is the number this repository actually carries, not one somebody
typed into a page.

---

## Getting started (5 steps)

> The full walkthrough with screenshots and a troubleshooting table is
> [`START_HERE.md`](START_HERE.md). This is the same journey in short.

**1. Install the control centre** — one line; it installs the dashboard too:

```powershell
# Windows 10/11 (PowerShell)
irm https://raw.githubusercontent.com/MAPSIM-co/Mapsim_Assistance_Bot/main/Dashboard_Release/install.ps1 | iex
```

```sh
# macOS / Linux
curl -fsSL https://raw.githubusercontent.com/MAPSIM-co/Mapsim_Assistance_Bot/main/Dashboard_Release/install.sh | sh
```

From then on the command `Mapsim_BOT` opens the menu.

**2. Install the Expert** — menu `9) Expert Advisor: install / update`. It finds
your MetaTrader 5 folder and copies the Expert, the SQLite library and the sounds
into `MQL5\Experts\Mapsim_Assistance_Bot\`. Restart MetaTrader 5, attach the Expert
to a chart, allow DLL imports and algorithmic trading.

**3. Buy the licence** — <https://shop.mapsim.shop> → sign up → top up the wallet
(USDT TRC20 / ERC20 / BEP20, plus the transaction id) → choose a plan, reading the
product the card names (**Full Automatic** or **Assistance**) → the **serial**
appears immediately on `/app/licences` (press *Reveal*), and the files are already
waiting on `/app/downloads`.

**4. Activate the serial** — `Mapsim_BOT` → **License** → `4) Activate the Expert
with a serial`. The menu registers your MetaTrader folder, binds the serial to this
machine and **derives the dashboard login from the same licence**. Nothing to type
twice, no second key to buy.

**5. Start both** — the Expert shows ACTIVE on the chart; `Mapsim_BOT` →
`2) Start dashboard` opens <http://127.0.0.1:8765>. If the browser asks for a user
and password, use the dashboard login the menu printed (the same value in both
boxes); `License → 1` shows it again at any time.

---

## The menu, at a glance

| # | Windows | macOS / Linux |
|---|---|---|
| 1 | Status (versions, ports, licence, disk) | Status |
| 2 | Start dashboard | Start dashboard |
| 3 | Stop dashboard | Stop dashboard |
| 4 | Install / update dashboard | Install / update dashboard |
| 5 | Service management (auto-start at boot) | Service management |
| 6 | Remove auto-start service | Remove auto-start service |
| 7 | Access mode (this computer / internet) | Access mode |
| 8 | Uninstall (submenu: menu / dashboard / agent / Expert, or all) | Uninstall (submenu: menu / dashboard / agent / Expert, or all) |
| 9 | **Expert Advisor: install / update** | **Expert Advisor: install / update** |
| 10 | Expert Advisor: version check | Expert Advisor: version check |
| 11 | Disk space / server storage | Disk space / server storage |
| 12 | License (one serial: Expert + dashboard) | Snapshot file / data source |
| 13 | Update policy (notify / auto / off) | License (one serial) |
| 14 | Exit | Update policy (notify / auto / off) |
| 15 | — | Exit |
| **S** | **Snapshot file / data source** | (Linux/macOS use item 12) |
| **U** | **Update everything now** | **Update everything now** |
| **L** | Language: فارسی / English | Language: فارسی / English |

Inside any option, `0` (or `b` / `back` / `q`) returns to the menu without
changing anything. Numbers are stable across releases: **U** and **S** were added
as letters so no existing number ever moved (Windows keeps License at 12, so the
snapshot control - item 12 on macOS/Linux - is reached with **S** on Windows).

Flags work without opening the menu, for unattended setups and for support:
`Mapsim_BOT --auto-update` (the pass the timer runs) and `Mapsim_BOT --update-now`
(update whatever the policy says); on Windows the same two are `-AutoUpdate` and
`-UpdateNow`, next to `-Status`. The installer itself takes the setup choices —
`install.sh --public`, `--service`, `--remove-service`, `--uninstall` and
`install.ps1 -Public`, `-Service`, `-RemoveService`, `-Uninstall`.

---

## The licence Agent

`Agent/mapsim_license_agent.py` is the source for the license Agent. Published
standalone builds package its runtime for Windows x64, macOS arm64/x64 and Linux
x64. The CLI provides:

`activate` · `refresh` · `verify` · `status` · `link-terminal` · `uninstall` ·
`device-info`

It writes the lease and guard files the Expert verifies and binds the license to
this machine and its registered terminals. Serial activation uses stdin, not argv
or a saved environment variable.

Windows menu 1.7.3 verifies standalone downloads and updates the installed Agent.
A failed post-install digest/version check restores the previous EXE; a failed
first install does not leave the rejected binary active. Update outcomes distinguish
a current/updated version from a retained old copy or Python fallback.

The current POSIX menu uses a standalone binary if already installed; otherwise
it downloads the Python script, which requires Python 3. POSIX standalone delivery,
native scheduling acceptance and unified installation state remain unfinished.
The companion website 1.16.1 implements verified standalone Windows delivery; this
requires that version to be deployed. Isolated tests do not prove live renewal or a
successful owner-machine upgrade.

Windows forced dashboard version checks report unknown when the release cannot be
confirmed, rather than calling a stale cached version current. Dashboard installation
still lacks staged/runtime rollback and may read its version sidecar; do not treat
that number as independent runtime proof. EA handled-error rollback is not a durable
crash journal. Owner acceptance and native macOS/Linux tests remain separate checks.

---

## Mapsim Device (hardware)

The USB device and its software are a separate download:

* Windows — [Mapsim_Device_Settings_And_Installation_For_Windows7](https://github.com/MAPSIM-co/Mapsim_Device_Settings_And_Installation_For_Windows7)
* macOS — [Mapsim_Device_Settings_And_Installation_For_MACOS](https://github.com/MAPSIM-co/Mapsim_Device_Settings_And_Installation_For_MACOS)

![The Mapsim Device](https://raw.githubusercontent.com/MAPSIM-co/Mapsim_Assistance_Bot/main/Product/Mapsim_Device_V1.png)

![The Mapsim Device software](https://raw.githubusercontent.com/MAPSIM-co/Mapsim_Assistance_Bot/main/Product/Mapsim_Device_Software.png)

Connect the device and start its software before MetaTrader 5, and it sends the
same keys you would press — Ctrl+1, Ctrl+2, Ctrl+3 and the rest — over USB as a
keyboard, so the Expert sees an ordinary key press. The licence does **not** depend
on the device: the product works fully without it, and the device authenticates
nothing.

---

## Downloads

The one-command install above is the supported path: the control centre also builds
the dashboard login from your Expert licence, which a bare archive cannot. For an
offline or hand-unpacked install, take the build for your system from
[**Releases**](https://github.com/MAPSIM-co/Mapsim_Assistance_Bot/releases) — the
dashboard archives are in the `dashboard-v*` release, and `/releases/latest` is the
newest release of any product here, not necessarily the dashboard's — or from the
shop's shelf:

| System | File | Installed to |
|---|---|---|
| Windows 10/11 (64-bit) | `MapsimDashboard-windows-x64.zip` | `%LOCALAPPDATA%\MapsimDashboard` + a `Mapsim_BOT` shortcut |
| macOS — Apple Silicon | `MapsimDashboard-macos-arm64.zip` | `~/Applications/MapsimDashboard.app` |
| macOS — Intel | `MapsimDashboard-macos-x64.zip` | `~/Applications/MapsimDashboard.app` |
| Linux (64-bit) | `MapsimDashboard-linux-x64.tar.gz` | `~/.local/share/MapsimDashboard` + `Mapsim_BOT` command and app-menu entry |

Every release carries a `.sha256` file next to each archive so you can verify the
download, and the installer checks it before running anything. No Python needs to be
installed: the dashboard ships as a single self-contained file.

The Expert is delivered from a commit-pinned archive and installed by menu `9)`.
Do not copy the entire repository's `Experts` tree into MT5: it contains four
alternatives. For manual installation, copy only the verified `x64-regular` file to
`MQL5/Experts/Mapsim_Assistance_Bot/Mapsim_Assistance_Bot.ex5`, then place the library
and sounds in their documented destinations. The website's prepared MQL5 ZIP already
uses this portable canonical layout. The native menu can select an accelerated target.

---

## Requirements

* MetaTrader 5, 64-bit
* Windows 10/11 (64-bit), macOS 12+, or 64-bit Linux
* **Allow DLL imports** on the chart — the Expert uses the bundled SQLite library
  for its records; without it the Expert reports `DB_OFF` and says so
* Algorithmic trading enabled, so the Expert can manage what it has opened
* Internet access for activation and for updates (the Expert keeps working offline
  and says so on the chart)
* Licence serial from <https://shop.mapsim.shop> — one serial covers the Expert and
  the dashboard
* Mapsim Device (hardware) — optional, USB

---

## Security and privacy, stated plainly

* **The dashboard is read-only.** It never places, modifies or closes an order, and
  never writes to MetaTrader 5 or to the Expert's files.
* **Local by default.** It binds to `127.0.0.1` and asks for no password on this
  computer. Opening it to the network is a choice you make in menu `7`, and it then
  requires the licence-derived login on every request.
* **No telemetry.** The dashboard and the control centre contact GitHub only, for
  releases and version checks, and the licence server only, to verify a lease.
  Nothing about your account, your positions or your machine goes anywhere else.
* **Credentials stay put.** An SFTP password for a VPS is held in memory for the
  session only; the licence file and the lease live in your per-user folder.
* **Licensed per machine and per account.** A copied serial does not run on a second
  computer, and the dashboard refuses data until the lease verifies.
* **Offline analysis uploads nothing.** The Analyzer works on copies of the log and
  the databases beside itself, opens them read-only, and leaves the machine.

---

## What this Expert does not do

A short list, because a product that says what it is not is easier to trust than
one that claims everything:

* **It does not trade by itself.** That is the Full Automatic product; this one
  signals and waits for your hand.
* **No trailing stop.** Break-even closes positions; it does not drag a stop.
* **No economic-calendar filter.** Nothing asks a news feed what is scheduled.
* **No equity kill-switch.** The daily limits above are what exists; a drawdown
  stop does not.
* **No pending orders.** Market entries only.
* **No cloud execution, no remote control, nothing wireless.** The device is a USB
  keyboard; the VPS link is SFTP, used to read files.
* **No promises about results.** No win rate, no expected return, no guarantee —
  none is stated here, in the shop or on the dashboard, because none exists.

---

## Support

* Shop, licence panel, renewals and your file shelf: **<https://shop.mapsim.shop>**
* Issues and questions: **[GitHub issues](https://github.com/MAPSIM-co/Mapsim_Assistance_Bot/issues)**
* Telegram: [**@Tarantula_trade**](https://t.me/Tarantula_trade)
* The shop's support desk: [**@Tarantula_trade_chBot**](https://t.me/Tarantula_trade_chBot)
* Email: **support@mapsimco.sbs**

The licence-status robot your dashboard links to answers one question — *where is
my serial, what is its state*. The desk above is where a person reads a problem.

Deeper documentation: [`START_HERE.md`](START_HERE.md) (first run),
[`Dashboard_Release/README.md`](Dashboard_Release/README.md) (the control centre,
the dashboard, build and troubleshooting).

## License

MIT License: [**MIT**](https://raw.githubusercontent.com/MAPSIM-co/Mapsim_Assistance_Bot/main/LICENSE)
