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

---

## What you get

### The Expert on the chart

![The Expert panel on a MetaTrader 5 chart](https://raw.githubusercontent.com/MAPSIM-co/Mapsim_Assistance_Bot/main/Product/Mapsim_Assistance_bot_expert.png)

* **Rule engine, not a hunch.** Every entry passes a written set of gates —
  momentum, spread, session, daily trade count, daily profit limit, exposure —
  and the reason a trade was refused is recorded, not guessed. The RULES tab of
  the dashboard shows the last evaluations with the gate that stopped each one.
* **Position management you can read.** Stop loss and take profit in pips,
  automatic break-even with a spread buffer, three partial-close steps with their
  own volume percentages, trial stop loss, risk-based volume computed from the
  account rather than typed in.
* **Trading-time discipline.** Sessions and New-York-calendar reset windows are
  enforced by the Expert; the RESET tab shows which window was reached, which was
  blocked and which was skipped — four different colours, because those are four
  different facts.
* **Alarms where you are.** Chart comments, popups and sounds for entries,
  exits, warnings and daily P/L, with size, position, colour, font and duration
  all configurable.
* **Recovery.** After a terminal restart or a disconnect the Expert rebuilds its
  state from its own database instead of trading blind, and the RECOVERY tab shows
  exactly what it recovered.
* **An audit trail, not a memory.** Every decision is written to the local
  database and to the Experts log, so a day can be reconstructed afterwards.

### The live dashboard

Thirteen tabs, one page, refreshed live: GENERAL, TRADES, STRUCTURE, RESETS,
RECOVERY, RULES, LOG, PERFORMANCE, MARKET, ACTIVITY, LINK, ANALYZER, SYSTEM. It
reads the snapshot the Expert writes; it does not touch the terminal.

* **SYSTEM & licence** — licence state, what the licence allows, the data path,
  a health checklist and the diagnosis list *"why this bot is not trading"*.
* **LINK** — point the same page at a VPS over SFTP. The password stays in
  memory and nothing is stored on disk.
* **Read-only by design** — no order buttons anywhere. The dashboard can be
  opened on a phone from another network without it becoming a trading surface.

### The control centre (`Mapsim_BOT`)

One menu installs, licenses, starts, stops, updates and removes everything, and
asks only when a decision is genuinely yours to make. It is bilingual: press
**L** for Persian at any time.

---

## Three parts, one release

The dashboard, the control centre and the Expert are one product released on
three lines. Both places that show versions show all three, side by side, against
what this repository publishes:

| Part | Current line | Where the number is printed |
|---|---|---|
| Control centre (Windows · macOS · Linux) | `1.6.0` | menu header, `1) Status`, SYSTEM tab |
| Live dashboard | `2.3.2` (`dashboard-v2.3.2`) | masthead, footer, SYSTEM tab |
| Expert Advisor | the latest `v*` tag on [Releases](../../releases) | `9) Expert Advisor`, SYSTEM tab |

The control centre is one program kept in two files, `mapsim-menu.ps1` and
`mapsim-menu.sh`, and both files carry the same number: what the SYSTEM tab calls
*Control centre* is the version of the menu you are looking at, on whichever
system you run it.

![Mapsim dashboard — SYSTEM tab versions and one-press update](https://raw.githubusercontent.com/MAPSIM-co/Mapsim_Assistance_Bot/main/Product/Mapsim_Dashboard_System_Versions.png)

*The screenshots on this page come from the dashboard's built-in demo feed
(`mock_feed`), so no customer account data appears in them.*

### Keeping itself up to date

Nothing here needs the customer to remember a version number:

1. **The Expert installs into its own folder.** `9) Expert Advisor: install /
   update` puts the compiled Expert in `MQL5\Experts\Mapsim_Assistance_Bot\`,
   together with the SQLite library, the include files and the sounds, and removes
   the old flat copy once the new one is in place. Identical on Windows and on
   macOS / Linux.
2. **A new release installs itself.** With the update policy on **auto**, the menu
   updates the dashboard, its own file and the Expert at start, and an hourly
   background task does the same on a machine where nobody opens the menu
   (a scheduled task on Windows, a timer on macOS / Linux). A published Expert is
   therefore replaced on the trader's machine without him hunting for it — the
   only thing left to do is re-attach it to the chart.
3. **One press updates everything.** Press **U** in the menu, or the green
   **Update everything now** button on the dashboard's SYSTEM tab. Both run the
   same code path, so the two entry points cannot drift apart. The button only
   works on the computer that runs the dashboard: a link opened on another device
   can read the versions and cannot install anything.
4. **The policy is yours.** `13) Update policy` (Windows) / `14)` (macOS, Linux)
   chooses **notify** (default — you are told, you decide), **auto** (install by
   itself) or **off**. Updates never touch MetaTrader 5 settings, your chart or
   your data.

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
your MetaTrader 5 folder and copies the Expert, the SQLite library, the include
files and the sounds into `MQL5\Experts\Mapsim_Assistance_Bot\`. Restart
MetaTrader 5, attach the Expert to a chart, allow DLL imports and algorithmic
trading.

**3. Buy the licence** — <https://shop.mapsim.shop> → sign up → top up the wallet
(USDT TRC20 / ERC20 / BEP20, plus the transaction id) → choose a plan → the
**serial** appears immediately on `/app/licences` (press *Reveal*).

**4. Activate the serial** — `Mapsim_BOT` → **License** → `4) Activate the Expert
with a serial`. The menu registers your MetaTrader folder, binds the serial to
this machine and **derives the dashboard login from the same licence**. Nothing to
type twice, no second key to buy.

**5. Start both** — the Expert shows ACTIVE on the chart; `Mapsim_BOT` →
`2) Start dashboard` opens <http://127.0.0.1:8765>. If the browser asks for a
user and password, use the dashboard login the menu printed (the same value in
both boxes); `License → 1` shows it again at any time.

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
| 8 | Uninstall everything | Uninstall everything |
| 9 | **Expert Advisor: install / update** | **Expert Advisor: install / update** |
| 10 | Expert Advisor: version check | Expert Advisor: version check |
| 11 | Disk space / server storage | Disk space / server storage |
| 12 | License (one serial: Expert + dashboard) | Snapshot file / data source |
| 13 | Update policy (notify / auto / off) | License (one serial) |
| 14 | Exit | Update policy (notify / auto / off) |
| 15 | — | Exit |
| **U** | **Update everything now** | **Update everything now** |
| **L** | Language: فارسی / English | Language: فارسی / English |

Inside any option, `0` (or `b` / `back` / `q`) returns to the menu without
changing anything. Numbers are stable across releases: **U** was added as a
letter so no existing number ever moved.

Flags work without opening the menu, for unattended setups and for support:
`Mapsim_BOT --auto-update` (the pass the timer runs) and `Mapsim_BOT --update-now`
(update whatever the policy says); on Windows the same two are `-AutoUpdate` and
`-UpdateNow`, next to `-Status`. The installer itself takes the setup choices —
`install.sh --public`, `--service`, `--remove-service`, `--uninstall` and
`install.ps1 -Public`, `-Service`, `-RemoveService`, `-Uninstall`.

---

## Mapsim Device (hardware)

The USB device and its software are a separate download:

* Windows — [Mapsim_Device_Settings_And_Installation_For_Windows7](https://github.com/MAPSIM-co/Mapsim_Device_Settings_And_Installation_For_Windows7)
* macOS — [Mapsim_Device_Settings_And_Installation_For_MACOS](https://github.com/MAPSIM-co/Mapsim_Device_Settings_And_Installation_For_MACOS)

![The Mapsim Device](https://raw.githubusercontent.com/MAPSIM-co/Mapsim_Assistance_Bot/main/Product/Mapsim_Device_V1.png)

![The Mapsim Device software](https://raw.githubusercontent.com/MAPSIM-co/Mapsim_Assistance_Bot/main/Product/Mapsim_Device_Software.png)

Connect the device and launch its software before starting MetaTrader 5; the
Expert talks to it over USB. The licence does not depend on the device — the
product works fully without it.

---

## Downloads

The one-command install above is the supported path: the control centre also
builds the dashboard login from your Expert licence, which a bare archive cannot.
For an offline or hand-unpacked install, take the build for your system from
[**Releases**](https://github.com/MAPSIM-co/Mapsim_Assistance_Bot/releases/latest):

| System | File | Installed to |
|---|---|---|
| Windows 10/11 (64-bit) | `MapsimDashboard-windows-x64.zip` | `%LOCALAPPDATA%\MapsimDashboard` + a `Mapsim_BOT` shortcut |
| macOS — Apple Silicon | `MapsimDashboard-macos-arm64.zip` | `~/Applications/MapsimDashboard.app` |
| macOS — Intel | `MapsimDashboard-macos-x64.zip` | `~/Applications/MapsimDashboard.app` |
| Linux (64-bit) | `MapsimDashboard-linux-x64.tar.gz` | `~/.local/share/MapsimDashboard` + `Mapsim_BOT` command and app-menu entry |

Every release carries a `.sha256` file next to each archive so you can verify the
download, and the installer checks it before running anything. No Python needs to
be installed: the dashboard ships as a single self-contained file.

---

## Requirements

* MetaTrader 5, 64-bit
* Windows 10/11 (64-bit), macOS 12+, or 64-bit Linux
* **Allow DLL imports** on the chart — the Expert uses the bundled SQLite library
  for its records; without it the Expert reports `DB_OFF` and says so
* Algorithmic trading enabled for the Expert to act
* Internet access for activation and for updates (trading itself works offline)
* Licence serial from <https://shop.mapsim.shop> — one serial covers the Expert
  and the dashboard
* Mapsim Device (hardware) — optional, USB

---

## Security and privacy, stated plainly

* **The dashboard is read-only.** It never places, modifies or closes an order,
  and never writes to MetaTrader 5 or to the Expert's files.
* **Local by default.** It binds to `127.0.0.1` and asks for no password on this
  computer. Opening it to the network is a choice you make in menu `7`, and it
  then requires the licence-derived login on every request.
* **No telemetry.** The dashboard and the control centre contact GitHub only, for
  releases and version checks. Nothing about your account, your positions or your
  machine is sent anywhere.
* **Credentials stay put.** An SFTP password for a VPS is held in memory for the
  session only; the licence file and the lease live in your per-user folder.
* **The Expert is licensed per machine and per account.** A copied serial does
  not run on a second computer, and the dashboard refuses data until the lease
  verifies.

---

## Support

* Shop, licence panel and renewals: **<https://shop.mapsim.shop>**
* Issues and questions: **[GitHub issues](https://github.com/MAPSIM-co/Mapsim_Assistance_Bot/issues)**
* Telegram: [**@Tarantula_trade**](https://t.me/Tarantula_trade)
* Email: **support@mapsimco.sbs**

Deeper documentation: [`START_HERE.md`](START_HERE.md) (first run),
[`Dashboard_Release/README.md`](Dashboard_Release/README.md) (the control centre,
the dashboard, build and troubleshooting).

## License

MIT License: [**MIT**](https://raw.githubusercontent.com/MAPSIM-co/Mapsim_Assistance_Bot/main/LICENSE)
