# Mapsim Live Dashboard — Desktop Release

Packaging and release automation for the **Mapsim Live Dashboard**, a read-only
desktop dashboard for MetaTrader 5 accounts.

The dashboard source code is **not** published in this repository. Ready-to-run
builds are attached to the repository's **Releases** page; everything here is
either the tooling that produces those builds or instructions for using them.

> The dashboard is read-only. It never sends orders and never writes to
> MetaTrader 5 or to the Expert Advisor.

---

## Contents

| Path | Purpose |
|---|---|
| `install.sh` | One-line bootstrap for macOS and Linux (downloads the control center) |
| `install.ps1` | One-line bootstrap for Windows 10/11 |
| `mapsim-menu.sh` | Mapsim BOT control center for macOS/Linux (all real logic) |
| `mapsim-menu.ps1` | Mapsim BOT control center for Windows (all real logic) |
| `build.py` | Copies a whitelist of dashboard files and packages them with PyInstaller |
| `entry.py` | Frozen-app entry point (safe logging in windowed builds) |
| `smoke_test.py` | Launches a built app on a free port and verifies the API and assets |
| `requirements-build.txt` | Build-time Python dependencies |
| `../Agent/mapsim_license_agent.py` | The licence Agent the control center downloads on first use (kept outside this folder so the menu can fetch it from one raw URL) |
| `.github/workflows/dashboard-build.yml` (repository root) | Four-runner CI matrix and tagged GitHub releases |

---

## One-command install (recommended)

**macOS and Linux** — paste in Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/MAPSIM-co/Mapsim_Assistance_Bot/main/Dashboard_Release/install.sh | sh
```

**Windows 10/11 (64-bit)** — paste in PowerShell:

```powershell
irm https://raw.githubusercontent.com/MAPSIM-co/Mapsim_Assistance_Bot/main/Dashboard_Release/install.ps1 | iex
```

The bootstrap detects your system, downloads the latest `dashboard-v*` release,
verifies its SHA-256 checksum, installs it for the current user and starts it
in local mode. From then on everything is managed through one command:

```sh
Mapsim_BOT          # macOS / Linux
```

```powershell
Mapsim_BOT.cmd      # Windows (on the Desktop shortcut or in %LOCALAPPDATA%\MapsimDashboard)
```

On macOS and Linux the `Mapsim_BOT` command is always placed in
`~/.local/bin`, and the installer adds that folder to `PATH` in your shell
startup files (`~/.profile`, `~/.bashrc`, `~/.zprofile`, `~/.zshrc`, whichever
exist). It never needs `sudo` and never overwrites your shell configuration —
the block is added once and removed again on uninstall. If the terminal that
ran the installer still says `Mapsim_BOT: command not found`, either open a new
terminal or run:

```sh
export PATH="$HOME/.local/bin:$PATH"
```

## Mapsim BOT control center

`Mapsim_BOT` opens an interactive menu that asks only when a decision is
needed and does everything else by itself (port checks, license check, service
setup):

```
     ██   ██  █████  ██████   ██████ ███████ ██   ██   █████   █████  ███████
     ███ ███ ██   ██ ██   ██ ██      ██      ███ ███  ██   ██ ██   ██   ███
     ██ █ ██ ███████ ██████   █████  ███████ ██ █ ██  ██████  ██   ██   ███
     ██   ██ ██   ██ ██           ██ ██      ██   ██  ██   ██ ██   ██   ███
     ██   ██ ██   ██ ██      ██████  ███████ ██   ██  ██████   █████    ███

┌───────────────────────────────────────────────────────────────────────────────┐
│  Dashboard : running (pid 4242)                                               │
│  App       : installed                                                        │
│  Expert    : v213.1.6                                                         │
│  License   : saved                                                            │
│  Expert lic: not activated                                                    │
│  Access    : internet (0.0.0.0) - port 8766                                   │
│  URL       : http://203.0.113.10:8766/                                        │
│  Snapshot  : ok (12s ago)                                                     │
│  Disk      : 42.3 GB free of 80 GB (47% used)                                 │
├───────────────────────────────────────────────────────────────────────────────┤
│    1 - Status                                                                 │
│    2 - Start dashboard                                                        │
│  ...                                                                          │
└───────────────────────────────────────────────────────────────────────────────┘
```

The panel always shows whether the dashboard is running, the installed Expert
version, the access mode/port, the address to open in a browser (server IP in
internet mode, `http://127.0.0.1:...` locally — terminals make it clickable and
you can copy it), whether the live snapshot file is being read
(and how old it is) and free disk space (green below 75% used, yellow
75–89%, red 90% or more).

  1) Status                        - installed? running? which port? service? disk?
  2) Start dashboard               - checks the licence backstage first, then
                                     local only (opens with nothing to type) or
                                     internet (a short access key protects the
                                     port), checks ports; if the dashboard
                                     is already running it offers to stop it and
                                     restart with the new settings
  3) Stop dashboard                - stops every dashboard process, frees the
                                     port; if the auto-start service is running it
                                     is stopped too (otherwise it would restart it)
  4) Install / update dashboard    - downloads the newest release, checksum-checked
                                     and then restarts what was running (the
                                     auto-start service or a dashboard you started
                                     by hand) with the new build
  5) Service management            - submenu: status, install + enable, start,
                                     stop, restart, enable at boot/login, disable
                                     at boot/login (systemd / LaunchAgent /
                                     scheduled task)
  6) Remove auto-start service     - uninstalls the service/task, keeps the app
  7) Access mode (local / internet)- switch the bind address and restart; local
                                     opens with nothing to type, internet needs
                                     a short access key (the menu prints the
                                     ready-to-open link with the key in it)
  8) Uninstall / remove            - submenu: remove the dashboard, the License
                                     Agent, the Expert Advisor, the control-centre
                                     menu, or logs/caches on their own, or all at
                                     once. The analysis database and the licence
                                     are kept so a reinstall reuses this device;
                                     the clean option backs them up first, then
                                     removes everything. MT5 and your charts are
                                     never touched, and the Expert is only removed
                                     with MT5 closed.
  9) Expert Advisor: install/update- downloads the newest EA from the newest v*
                                     release tag, copies it (OS-matched .ex5,
                                     Include, Libraries, Sounds) into the detected
                                     MetaTrader 5 MQL5 folder(s)
 10) Expert Advisor: version check - shows installed vs latest, offers the update
 11) Disk space / server storage   - all filesystems, dashboard folder sizes,
                                     free space and the dashboard log sizes
 12) Snapshot file / data source   - shows the snapshot the dashboard reads,
                                     auto-detects it in every Wine prefix, or lets
                                     you type a path. You can enter the file itself,
                                     the MQL5 folder, the MT5 folder in native form
                                     (`/home/user/mt5/drive_c/Program Files/MetaTrader 5`)
                                     or Windows form (`C:\Program Files\MetaTrader 5`);
                                     `C:` and other drive letters are mapped to the
                                     detected Wine prefix and `MQL5/Files/MapsimLive/
                                     snapshot.json` is derived from it

                                     On Windows the same option is reached with the
                                     letter `S` (item 12 stays License there, so the
                                     numbers customer guides already use never
                                     shift). A single terminal is auto-detected from
                                     `%APPDATA%\MetaQuotes\Terminal\...\MQL5\Files\MapsimLive`;
                                     the picker matters when several terminals exist
                                     or MT5 uses a custom data folder. The chosen
                                     path is stored as `MAPSIM_SNAPSHOT` and passed
                                     to the dashboard with `--file` on every start
                                     (manual and auto-start task alike).
 13) License (one serial: Expert  - one licence for both halves. The submenu:
     + dashboard)
                                      1  activate the Expert with a serial
                                      2  show the Expert licence in detail
                                      3  register the MetaTrader folder (MQL5)
                                      4  refresh the Expert licence now
                                      5  verify the licence locally (no internet)
                                      6  device identity (send this to support)
                                      7  automatic refresh on / off
                                      8  remove the licence from this machine
                                      9  show what the dashboard answers for
                                         this machine - the same verdict its
                                         error page would show
                                     There is no dashboard login to build any
                                     more: the same lease opens the Expert and
                                     the dashboard
 14) Update policy (notify/auto/off)- how a newer dashboard release is handled
                                     (see **Dashboard updates** below)
 15) Exit
  L) Language (FA / EN)           - switches the menu and the panel between
                                     English and Persian; the item names the
                                     language you switch TO (`Language: FA` in
                                     the English menu, `زبان: EN` in the Persian
                                     one), and the choice is saved per user and
                                     survives an update

The Windows menu (`mapsim-menu.ps1`) has no separate snapshot item, so the
numbering there shifts up by one: **12) License (one serial: Expert + dashboard)**,
**13) Update policy** and **14) Exit**. Every other option number is the same on
all platforms.

Inside any of these options, type **0** (or `b` / `back` / `q`) at a prompt to
leave it and return to the main menu. Nothing is changed when you do that — the
running dashboard, the saved settings and MetaTrader 5 stay untouched. This
works for the folder, port, license and path prompts and for every yes/no
question.

### Service submenu (menu 5)

The auto-start service/task is managed in one place; **Remove auto-start
service** stays as menu 6 on purpose.

  1) Status / details              - installed? enabled? running? pid, port, URL
                                     and where the logs are
  2) Install and enable            - writes the unit/task and starts the dashboard
                                     now; it also starts at every boot/login
  3) Start now                     - start through systemd / launchd / the task
  4) Stop now                      - stop now, keep it installed and enabled
                                     (it comes back at the next boot/login)
  5) Restart now                   - restart through the service manager
  6) Enable at boot/login          - `systemctl enable`, `launchctl enable`,
                                     `Enable-ScheduledTask`
  7) Disable at boot/login         - `systemctl disable`, `launchctl disable`,
                                     `Disable-ScheduledTask`; a running dashboard
                                     keeps running until you stop it

Starting the dashboard manually (menu 2) while the service is enabled prints a
note, because the service would start a second copy at the next login; stopping
it from menu 3 stops the service too so nothing restarts behind your back.
Installing, starting and restarting through the service check the license too —
without a valid license the service is not started.

### License (one serial: Expert + dashboard)

The dashboard and the Expert run on **one licence**: the serial bought on
<https://shop.mapsim.shop>. Nothing about the dashboard is bought separately,
nothing is typed twice, and since menu 1.5.0 / dashboard 2.1.0 there is **no
second credential at all** - no dashboard username, no dashboard password.

- The licence Agent keeps a signed lease in `~/.mapsim` and copies it into
  `<MQL5>/Files/MapsimLive`. The Expert reads it there; the installed dashboard
  build verifies the very same lease backstage on **every request**, through
  the Agent's own verifier (`lease_gate.py` bundled in the build). Nothing is
  derived, sealed or compared into a second file any more.
- On this computer the dashboard opens **with nothing to type**. The licence
  gate alone decides what the client sees.
- A healthy licence (ACTIVE, or GRACE with a renewal warning) shows the
  dashboard. A blocked licence answers with a branded bilingual page pointing
  at the shop and support; a customer-fixable problem (no lease yet, Agent not
  installed, expired) answers with a fix-it page that says exactly what to do.
  Security and ban states are never bypassable.
- If the licence stops being usable while the dashboard is running, the next
  request gets the notice page instead of data - the gate is per request, not
  only at startup.
- The verifier inside a build is frozen when that build is made, so an installed
  dashboard can be **older than the licence files on the same machine**. Agent
  2.3.3 seals the device key with its own entropy, and a verifier from before
  that cannot open the blob; since gate 2.3.0 (dashboard 2.4.2) the answer is
  `KEYSTORE_UNREADABLE`, a self notice naming the installed dashboard as the
  older half with the page still served - never `LEASE_TAMPERED`, because the
  customer did not edit anything. Everything the licence server signs is still
  verified first and the gate re-checks the device binding itself, so a foreign
  or forged lease keeps locking. Menu 1.8.0 asks both halves (the installed
  Agent and the installed build) and says which one disagrees.
- Upgrading from an older menu removes the leftover `~/.mapsim/dashboard.license`
  and `~/.mapsim/dashboard.auth` files once and prints a note: they have no
  consumer any more.

There are exactly two products and one menu. The serial knows which product it
was sold as (assistant: every phase-one feature except automatic trading, or
full), the server answers with that product in the lease and the menu never
asks you to choose one - so the same key and the same items work for both.

- **1) Activate** is the only step a new customer needs. On the first run the
  menu registers the MetaTrader folder (item 3 does it on its own), asks for the
  serial, activates and copies the lease into every terminal it found. The
  dashboard is ready the moment the lease verifies.
- Without that folder the lease stays in `~/.mapsim` and the Expert reports
  `NO LEASE` - a missing path, not a broken key.
- **7) automatic refresh** installs an hourly job (Task Scheduler, systemd user
  timer or launchd agent) so the lease is renewed in the background; the Agent
  itself only calls the server when the lease is older than six hours, so the
  hourly wake-up costs one process start and no network. Without it the lease is
  refreshed whenever you use the menu.
- **8) remove** deletes the licence and the terminal copies; the Expert then
  keeps managing open trades but opens no new ones, and the dashboard shows its
  fix-it page.
- **9) licence check** prints the dashboard's own answer for this machine
  (status, days left, next step) so support can read it over the phone.
- The Agent (`mapsim_license_agent.py`) is downloaded on first use into
  `~/.local/share/MapsimBOT/agent` (`%LOCALAPPDATA%\MapsimBOT\agent` on
  Windows), so a customer never installs a second program and never opens a
  second menu. The uninstall submenu (item 8) removes the Agent and its renewal
  task; the device licence stays in `.mapsim` unless you choose to revoke it, so a
  quick reinstall reactivates for free.

### The account is agreed before the serial (menu 1.9.0)

An active licence that names no trading account used to be invisible: the server
signed a lease, the Expert accepted it, and nothing on the machine said which
account it was meant to trade. Menu **1.9.0** and Agent **2.4.0** close that gap at
the one moment where asking is still cheap - before the serial is spent.

- **1) Activate** asks the Agent for its evidence first (`account-evidence`,
  offline: no request leaves the machine), prints what this computer can prove
  inside the same box as everything else - `Licence account` (what the lease is
  bound to) and `Detected account` (what the Expert on this machine reported),
  each on its own row because they are two different problems and two different
  pages of the portal - plus `Broker`, `Evidence age`, `Account rule`, the number
  of licences held here, and, when a refusal is stored, `Last refusal` with the
  server's own sentence. It then asks
  *this licence will be bound to account 8000123 - is that correct?* Answering yes
  sends `activate --yes` and nothing else: the number was just shown to the
  customer, so he is not asked to type it again.
- **Typing it is allowed, and it is not a guess.** On a machine where two
  MetaTrader folders disagree, the menu takes either a folder number from its own
  list or an account number of four digits or more - in which case it also asks for
  the broker exactly as MetaTrader shows it, because the server refuses a bare
  number. Anything else is refused by name (*"that is neither a folder number from
  the list nor an account number - nothing was chosen."*) and no request is made.
  Pressing Enter on that prompt stops; it does not pick a folder for the customer.
- **The refusals are separate sentences, written once.** `Write-AccountGateNote`
  is the only place they exist, and activation, refresh and the bootstrap retry all
  call it, so three copies of the same story cannot drift apart. `17` says the
  licence has no account on record and that the serial stays on this machine; `18`
  says the bound account is not the one this MetaTrader runs on and that this is
  not a device problem, so there is nothing for support to move; `19` says two
  folders disagree; `16` - another machine owns this licence - keeps its own words,
  and an unrecognised code still falls through to `activation failed (code n)`. A
  new account reason cannot borrow the device story.
- **A refusal is a wait, not a dead end.** The Agent keeps the serial when the
  server refuses for an account reason, so `4) refresh` and the hourly job can
  finish the binding once the account is registered; the hourly check is installed
  **whatever the activation returned**, because the refused machine is precisely
  the one that has to retry by itself. A customer who declined the agreement before
  the serial was spent gets no schedule and nothing stored either - nothing
  happened, so nothing is claimed.
- **Item 10 reads the same evidence on demand**, offline, including one line per
  MetaTrader folder with the age of its report and a fresh/stale mark, so a
  technician can see what a machine believes about its own account in the middle of
  an outage without changing anything.
- The POSIX menu prints **byte-identical** first lines for the refusal codes, and every
  English sentence this gate writes has a Persian answer: the harness walks every
  single-quoted literal of 26 characters or more in the six gate functions instead of
  trusting a counted list, so the refusal a customer reads is in the language he
  installed.

`Tools/test_menu_account_gate.ps1` (new in 1.9.0, **115 assertions** since 1.9.1) drives
the real menu functions against a fixture Agent: it pins the agreement coming before the
first server call, the serial appearing in no argument and on no printed line, the
account refusals being five different sentences, the schedule surviving a server
refusal and not surviving a decline, the manual-entry answers above, that no account
row is cut off by the frame, and that the Windows and POSIX menus agree word for
word. It is a static harness - **no licence server was called, and no lease, task or
customer machine was touched** - and the end-to-end pass on a real install remains
the owner's own test.

### One exit code, two stories (menu 1.9.1)

Code `14` is not one event. In the Agent it is the default `AgentError` exit, so the
machine stopping before it ever opens a socket (`ACCOUNT_DECLINED`, `ACCOUNT_INVALID`,
`TERMINAL_NOT_FOUND`, `BAD_CONFIG`), a `401`/`422` answer coming back from the licence
server, and a lease the server handed over that the Agent then refused to write
(`LEASE_TOO_LARGE`, `NO_LEASE`) all end on the same number. Until 1.9.1 the control
centre told all of them *"activation stopped on this machine - nothing was sent to the
licence server"*, which is a sentence that sends a refused-serial customer to his
firewall instead of to his account page.

- **The stream already names the reason.** Every refusal the Agent raises prints
  `error=<CODE>` above `message=<text>`, so `Get-AgentError` (PowerShell) and
  `agent_error_code` (POSIX `sed` + `tr`, since `#!/bin/sh` has neither `${x^^}` nor
  `local` nor `PIPESTATUS`) read that token back out of the captured stream and the
  `14` branch splits on it. Four tokens keep the old local sentence; everything else -
  including a stream that names nothing - gets *"the licence server refused this request
  - no lease was written on this machine."*, which is the wording that never claims a
  network call did not happen.
- **The call sites had to be fixed before the wording could be.** `Invoke-Agent` clears
  its cached stream and refills it only for a caller that passes `-Capture`, and the
  three gate-bound calls (`1) activate`, `4) refresh`, the bootstrap retry) did not, so
  the token was never in reach where the note is written. All three pass it now, and the
  harness asserts exactly that by auditing the menu text rather than trusting the author.
- **Both halves of the answer are translated**, sentence and hint, because the Persian
  coverage loop audits literals rather than a hand-kept count.
- **The POSIX menu keeps its side of the bargain by execution, not by grep.** Section 9
  of `Tools/test_menu_170.sh` lifts `account_gate_note` and `agent_error_code` out of the
  real file and runs them: nine inputs covering the four local tokens, the server family,
  a no-token stream, an empty stream and code `16`, and 19 assertions on what comes out.

### Dashboard updates

The installed version is shown in the dashboard under the title and in the
footer (`Dashboard Version vX.Y.Z`), and in the menu panel (`Version : ...`).
The dashboard asks GitHub once every six hours whether a newer
`dashboard-vX.Y.Z` release exists. When one does:

- a red **UPDATE** banner names both versions and links to the release notes,
- the footer shows `UPDATE vX.Y.Z`,
- the menu prints `dashboard update available: old -> new` at start.

Menu **14 (macOS/Linux) / 13 (Windows)** chooses how new releases are handled:

  1) notify - check and tell me (default)
  2) auto   - install automatically in the background (macOS/Linux: an hourly
              launchd/systemd check) and at menu start, then restart whatever was
              running, the service or a dashboard started by hand
  3) off    - never check for a new dashboard (the control center still
              refreshes its own file, see below)
  4) check now

On macOS and Linux, choosing **auto** also installs an hourly background check
(`com.mapsim.dashboard.update` LaunchAgent or the
`mapsim-dashboard-update.timer` systemd user timer), so a release is installed
even when nobody opens the menu on that machine. Each pass writes to
`~/.config/mapsim-dashboard/update.log` (up to date, installing, installed or
failed). Choosing notify/off removes that background check again; Windows keeps
the check at menu start.

Re-running the install command (the `curl ... install.sh | sh` line) also
refreshes `~/.local/share/MapsimBOT/mapsim-menu.sh` from GitHub and
re-applies the saved policy, so an existing machine picks up a newer menu and,
with **auto**, the hourly check without touching any files by hand. Because the
self-refresh described below is code inside the menu, an installation made
before it was added needs that one install command; from then on the menu keeps
itself current.

The check is a single unauthenticated GitHub API call from the menu/dashboard
process, cached for fifteen minutes in
`~/.config/mapsim-dashboard/update-cache`
(`%APPDATA%\MapsimDashboard\update-cache.json` on Windows). It sends no account
data. The version installed by the menu is recorded in `dashboard.version` so
the comparison survives restarts; builds installed before this feature report
their version themselves.

The menu re-reads GitHub when it starts, whatever the policy is, so a release
published a minute ago is offered at the next start instead of hours later. The
cache only saves a round trip while a newer release is already known: when the
cached answer is "up to date" the menu asks again before it says so, because
that answer can only be wrong in that direction. Both caches resolve the newest
tag by version number, so the order the API happens to list releases in cannot
decide which build is installed, and a draft (the held-back license-free
builds) is never offered.

**Menu 4 (Windows: Install / update dashboard)** performs the update the user
asked for: it asks GitHub for the newest release, downloads the archive with its
`.sha256`, verifies the hash and only then replaces the app. Two things are
never done silently - it never installs a version that is not newer than the
installed one (a failed lookup used to fall back to an older pinned tag and
quietly downgrade the build), and it restarts what was running, the auto-start
service or the dashboard the user had started by hand. The current Windows version
lookup can trust a sidecar, so this is not independent binary/runtime proof. The
installer still extracts into the active app directory without staged/runtime
rollback; that remains unfinished. The equivalent macOS/Linux rule refuses a
downgrade instead of asking, because that path can run unattended.

In Windows menu 1.7.3, a forced release check that fails returns unknown and clears
any cached “current” claim. An ordinary cached display is not a fresh confirmation.

The Expert Advisor item selects a verified CPU-compatible target from the catalogue,
not the first `.ex5` in the archive. Both menus use the canonical installed filename;
the repository's four target directories must not be copied wholesale into MT5.

**The control center updates itself on every platform.** Both files carry their
own version (`$MapsimMenuVersion` in `mapsim-menu.ps1`, `MENU_VERSION` in
`mapsim-menu.sh`). At start the menu compares that number with the copy
published on `main` and replaces its installed file when the published one is
newer; the new file is used from the next start, and only after it proves to be
a menu (the Windows copy must contain `function Show-Menu`, the macOS/Linux copy
must contain `install_self()` and pass `sh -n`). The dashboard archive does not
contain the menu, so without this a fix could never reach a machine that only
opens the shortcut or the `Mapsim_BOT` command. The replacement is a rename, not
a copy over the running file, so the menu that is executing finishes its work
normally and a half-written file is never left behind.

### Snapshot / data source

The dashboard only reads files — it never writes to MetaTrader. It looks for
`MQL5/Files/MapsimLive/snapshot.json` in every Wine prefix it can find
(`~/.wine/drive_c`, `~/<prefix>/drive_c`, the Flatpak prefix and the macOS MT5
container) and uses the newest file.
If your MT5 lives somewhere unusual, open menu **12**, pick option 2 and type
either the snapshot file, the MQL5 folder or the MT5 folder — Windows-style
paths such as `C:\Program Files\MetaTrader 5` are understood and translated
into the right `drive_c` folder. The chosen path is stored in
`~/.config/mapsim-dashboard/mapsim-dashboard.env` as `MAPSIM_SNAPSHOT` and
passed to the dashboard at every start; option 3 clears it again so the
dashboard searches by itself.

**Windows has the same control, reached with the letter `S`.** Item 12 stays
License on Windows, so the numbers already printed in customer guides never
shift. A single terminal is auto-detected from
`%APPDATA%\MetaQuotes\Terminal\<id>\MQL5\Files\MapsimLive\snapshot.json`; the
picker matters when several terminals or a custom MT5 data folder exist. Option
1 takes the newest detected file, option 2 lets you type the snapshot file, the
MQL5 folder or the MT5 folder, and option 3 clears the override so the dashboard
searches by itself again. The chosen path is stored in
`%APPDATA%\MapsimDashboard\dashboard-access.env` as `MAPSIM_SNAPSHOT` and handed
to the dashboard with `--file` on both a manual start and the auto-start task.

### Expert Advisor management

Menu 9 detects the MetaTrader 5 data folder(s) automatically
(`~/.../net.metaquotes.wine.metatrader5/drive_c/**/MQL5` on macOS,
`~/.wine/drive_c/**/MQL5` on Linux, `%APPDATA%\MetaQuotes\Terminal\<id>\MQL5` on
Windows), resolves the current catalogue on `main` to an immutable commit, downloads
that archive, and copies:

- the CPU-compatible Expert `.ex5` → `MQL5/Experts/Mapsim_Assistance_Bot/Mapsim_Assistance_Bot.ex5`
- `Mapsim_Assistance_Bot_lnclude.zip` (extracted) → `MQL5/Include/`
- `sqlite3.dll` → `MQL5/Libraries/`
- alert sounds → `MQL5/Files/Mapsim_Assistance_Bot/Sounds/`

**Which Expert build (menu 1.9.0).** Four compiled CPU targets are listed in
`Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/targets.env`:
`x64-regular`, `avx`, `avx2`, and `avx512`. The catalogue records actual EA **24.0.48**;
product delivery tags (**v24.0.50** through **v24.0.62**) do not change that version, and the
published tag `v24.0.48` names an older change set, not this EA build.
The default and `best` choose the highest target with verified requirements.
Windows checks OS-enabled AVX flags and FMA independently; Linux intersects
logical-CPU flags and macOS checks individual `sysctl` capabilities. Unknown
capabilities use portable X64 Regular. An unsupported/unverified accelerated pin
is refused. Browser downloads stay portable because the server cannot verify the
visitor's usable instruction set.

Both selected and fallback files must match canonical metadata, SHA-256 and byte
count. The destination is staged and read back; stale flat/nested Mapsim variants
are backed up under the configuration directory's `ea-backups`, outside active
Experts. Only the canonical filename stays in the product's Experts folder.
A fresh Mapsim-specific CPU refusal triggers a verified portable fallback during
installation or the next menu check; old log entries and other Experts do not.
`1) Status` shows the recorded target; copying a file does not prove MT5 loaded it.

If several MT5 instances are found you can pick one or apply to all. Automatic
updates revisit saved selections only. Legacy POSIX installations need one
interactive selection to create `ea-terminals.txt`. After the copy the menu
reminds you to restart MT5, allow DLL imports and enter your license.
Menu 10 compares the installed version (recorded in
`~/.config/mapsim-dashboard/ea-state.env` / `%APPDATA%\MapsimDashboard\ea-state.env`)
with the catalogue's actual code version and digest and offers to update. A changed
catalogue can deliver corrected bytes without inventing a higher EA code version.
Uninstalling the dashboard never touches the Expert files inside MetaTrader 5.

The installer flags still work when the installer file is run directly
(download it first), and map to the same actions:

| Option | macOS/Linux | Windows | Effect |
|---|---|---|---|
| `--public` / `-Public` | ✓ | ✓ | install with internet access (protected by an access key) |
| `--service` / `-Service` | ✓ | ✓ | also enable auto-start after every reboot |
| `--remove-service` / `-RemoveService` | ✓ | ✓ | remove the auto-start service (keeps the app) |
| `--uninstall` / `-Uninstall` | ✓ | ✓ | remove the dashboard completely |
| `--no-launch` / `-NoLaunch` | ✓ | ✓ | install only, do not start the app |
| `--version=…` / `-Version` | ✓ | ✓ | install a specific release |
| `--expert-build best` / `-ExpertBuild best` | ✓ | ✓ | install the most capable build this CPU can run |

| System | Installed to |
|---|---|
| macOS | `~/Applications/MapsimDashboard.app` |
| Linux | `~/.local/share/MapsimDashboard` (plus `mapsim-dashboard` / `Mapsim_BOT` commands and an app-menu entry) |
| Windows | `%LOCALAPPDATA%\MapsimDashboard` (plus a `Mapsim_BOT` Desktop shortcut) |

The standalone dashboard does not need Python. The Windows menu also downloads
and verifies a standalone Agent. The current POSIX menu still uses an installed
Agent binary when present and otherwise downloads the Python script; that fallback
requires Python 3. POSIX standalone delivery and native lifecycle acceptance remain
open and are not covered by the Windows updater fixes below.

The newest published standalone Agent is **2.4.0** (`agent-v2.4.0`, workflow run
`48939733792`, commit `241cfc7`, published `2026-12-12T06:08:00Z`): the Windows target
is a `.zip`, the other three are `.tar.gz`, and the menus reach them through the pinned
tag, never `releases/latest`. `Agent/smoke_test.py` ran against each of the four
bundles inside the pipeline and all four answered `passed` over nine groups - and the
`help` group now demands the 2.4.0 `account-evidence` subcommand, so a bundle that lost
the account gate could not have been published at all. That Windows binary is published
unsigned and the macOS ones are ad-hoc signed and not notarised, so SmartScreen or
Gatekeeper will intervene once on a first run - that prompt is a missing certificate,
not a licence fault, and the Agent's own answer is unchanged by it.

| Artifact | Size | SHA-256 of the archive |
|---|---:|---|
| `mapsim-license-agent-linux-x64.tar.gz` | 21,130,774 B | `59e73d38b3ee5bb1a0d664d7f1900a0394fe5c93b9432f4764c6aa74e1a667da` |
| `mapsim-license-agent-macos-arm64.tar.gz` | 8,024,817 B | `5111aecc2ca9dfab83411577655c1ab9fadd745a7f74b39005971f0f7bd1e2ba` |
| `mapsim-license-agent-macos-x64.tar.gz` | 8,676,678 B | `96cf830031d926ff06a999ef88bc80a0ffe67bb3b9d6976ac012b4608943ca4e` |
| `mapsim-license-agent-windows-x64.zip` | 8,900,483 B | `25d2c83cff86c6de7de003d6977cba777e0d572bd832f09c5510b41c212d3fbf` |

Three independent copies of those four numbers agree: GitHub's own asset `digest`, the
`checksums` map inside `mapsim-agent-2.4.0-manifest.json`, and the combined
`SHA256SUMS` asset. The manifest additionally records `smoke.result = passed` with ten
invocations per platform, `pyinstaller 6.22.3`, and the inner executable digests
(`binary_sha256`) that a customer's updater checks after unpacking.

### Windows Agent updates and status (menu 1.7.3)

All update entry points include an already-installed Agent. Retries recheck the
release; versions come from the executable rather than an `agent.version` sidecar.
Archive and executable digests are verified before replacement, and the previous
EXE is retained as `.previous`. A locked file or failed download is reported as an
incomplete upgrade, not a successful update.

Existing renewal-task actions are migrated from Python to the standalone EXE and
read back, without recreating removed schedules or changing the task's triggers,
principal or settings. Status separates **Dashboard autostart** from **Agent
renewal task**, showing task state, result and run times. `Ready` is not evidence
of a successful server renewal. Close and reopen the menu after a self-update.

These paths now have a witness on real machines next to the isolated regression test.
The two blocks below were read back on 2026-12-10 from a Windows desktop and a Linux
x86_64 host that updated themselves; the numbers are from the installed files and from
the updater's own journal, not from a push or a tag. Agent **2.3.7** is what those
machines run and control center **1.8.0** is what delivered it, so where a heading on
this page says "menu 1.7.3" it names the release that introduced a behaviour, not the
newest shipped build. The companion website **1.16.5** is live and answers
`/v1/version` with commit `73ba5e7`, built `2026-12-10T05:24:01Z`. A GitHub push proves
publication only - what follows proves installation.

### Real updates observed on installed machines (2026-12-10)

**Windows - a 2.3.5 to 2.3.7 self-update, closed by digest.** Everything in this table
was read out of `%LOCALAPPDATA%\MapsimBOT` on the machine that installed from the
published one-line bootstrap:

| Artefact | Measured on the installed machine | Identity |
|---|---|---|
| `mapsim-menu.ps1` | 333,635 B, sha256 `2497e7cb1598f2c26ecee82f549511382d60b7919547e06dd4adef3470967516`, `$MapsimMenuVersion = '1.8.0'`, one leading BOM (`ef bb bf 23 20 4d`) | **byte-identical** to the published file on `main`; equal to the repository working tree (`339,714 B`, 6,079 CRLF pairs) after line-ending normalisation, sha `518737ff6d2bea31776c874aedbf01b528758ba967e2cbc57e642310cc59e8c3` |
| `agent\dist\agent.version` | `2.3.7` | the newest published tag |
| `agent\dist\mapsim-license-agent.exe` | 9,092,117 B, sha256 `9b02d081b748b2378a6cbb7322059b50fffc15be7f53f7c9058dfe655ef166ac`, `MZ` header | `windows-x64.binary_sha256` in the **agent-v2.3.7** manifest (generated `2026-12-10T07:23:22Z`, commit `e9f8a9a`, smoke `passed`, 10 runs) |
| `agent\dist\mapsim-license-agent.exe.previous` | 9,091,218 B, sha256 `22a8e631052ce19babf5ca297d67e67b4fd2d338c40360991e17a99b4eff15dc`, `MZ` header | `windows-x64.binary_sha256` in the **agent-v2.3.5** manifest (generated `2026-12-09T04:06:17Z`, commit `014cbb7`, smoke `passed`, 9 runs) |

The `.previous` row is the whole point. Retaining the old executable is a code path
that is easy to write and hard to prove, and here it held the exact binary the previous
release published - which means this machine really walked **2.3.5 → 2.3.7** through the
menu rather than being reinstalled. Two older menu copies sit beside it, and one of them
is why the self-updater now counts byte-order marks instead of trusting a download:
`mapsim-menu.ps1.bak-152corrupt` is 194,795 B and opens with **two** BOMs
(`ef bb bf ef bb bf 23 20`), while the healthy 1.8.0 file opens with exactly one. The
pre-corruption copy `mapsim-menu.ps1.bak-1335` is 202,547 B with a single BOM. One
leftover is recorded rather than hidden: `agent\mapsim_license_agent.py` on this machine
is still 72,333 B at `AGENT_VERSION = "2.3.2"` (sha `3972b25edaa5ac8d…`). Windows runs
the frozen EXE, so that source copy is superseded, not executed - it is listed so nobody
later mistakes it for the installed Agent.

**Linux x86_64 - the unattended chain, closed by the updater's own journal.** Read over
SSH from a hosting account running the dashboard under a non-root user; the host reports
`Linux 5.15.0-190-generic x86_64`, `Python 3.10.12` and `GLIBC 2.35-0ubuntu3.14`, which
sits inside the published support baseline. Installed under
`~/.local/share/MapsimBOT`, reached as `~/.local/bin/Mapsim_BOT` (a symlink to the menu):

| Artefact | Measured on the installed host | Identity |
|---|---|---|
| `mapsim-menu.sh` | 183,381 B, sha256 `1669b3deee169ed286d0e3c53d638191a98d0610dfb25c41e1865295de756405`, `MENU_VERSION=1.8.0` on line 67, mtime `2026-12-09 14:21:08` | byte-identical to the published file on `main`, and to the repository working tree (`188,592 B`, 5,211 CRLF pairs) once normalised to LF |
| `agent/mapsim_license_agent.py` | 97,873 B, sha256 `806f8b99682717200b53edfd7eb8a86bad8b5416b5efc55e3cfb25dcfc4ab66b`, `AGENT_VERSION = "2.3.7"` on line 63, mtime `2026-12-10 03:01:29` | byte-identical to the published file on `main`, and to the repository working tree (`100,279 B`, 2,406 CRLF pairs) once normalised to LF |

The menu file's mtime is the second printed by the updater for its own install, and that
updater is a timer, not a person: `mapsim-dashboard-update.timer`
(`OnBootSec=2min`, `OnUnitActiveSec=1h`, `Persistent=true`) runs
`mapsim-menu.sh --auto-update`, and its journal names every control center it wrote -

```
Dec 09 05:12:08 sh[1769090]: control center updated to 1.7.3 - it is used from the next start.
Dec 09 07:14:08 sh[1865507]: control center updated to 1.7.5 - it is used from the next start.
Dec 09 08:15:08 sh[1917082]: control center updated to 1.7.7 - it is used from the next start.
Dec 09 09:16:08 sh[1968048]: control center updated to 1.7.8 - it is used from the next start.
Dec 09 12:19:08 sh[2090644]: control center updated to 1.7.9 - it is used from the next start.
Dec 09 14:21:08 sh[2172145]: control center updated to 1.8.0 - it is used from the next start.
```

Five unattended passes took the host from 1.7.3 to 1.8.0 in one afternoon, each one
landing on the hourly tick and each one silent apart from that single line. The Agent
version moved the same way, as reported by the licence-refresh service on its own
hourly timer: `agent=2.3.2` up to `Dec 09 05:12:07`, `agent=2.3.5` from `Dec 09
06:13:07`, `agent=2.3.7` from `Dec 10 03:34:07`, still `2.3.7` with `status=ACTIVE` at
`Dec 10 08:39:07`. Retained backups on that host reach further back than the journal -
`agent/mapsim_license_agent.py.bak-2.3.0` (63,700 B, `AGENT_VERSION = "2.3.0"`) and
`mapsim-menu.sh.bak-1.3.5` (118,330 B, `MENU_VERSION=1.3.5`), both dated 2026-11-29 - so
the same install has carried 1.3.5 → 1.8.0 and 2.3.0 → 2.3.7 without being rebuilt.

Two limits are part of this record, not footnotes to it. First, the Linux witness is the
**source** path: `AGENT_BIN` points at `$AGENT_DIR/dist/mapsim-license-agent`, and that
file exists nowhere on the host - a search that ran as root found no copy of the frozen
`mapsim-license-agent-linux-x64` binary either, so the published Linux archive is
verified by manifest only and has not been executed on this machine. Second, the
`2.3.7` Agent write at `03:01:29` is credited to a person, not to the timer: `last`
shows an interactive session `mapsim pts/0 Thu Dec 10 02:56:44 → 03:03:12` and the shell
history for it ends with `Mapsim_BOT`. The menu chain above was unattended; that one
Agent step was a manual run of the same code path.

**macOS - published, manifest-verified, and not executed.** No macOS machine was
available to install on when this was written, so the platform carries **no** execution
claim. The `agent-v2.3.7` manifest records `macos-arm64` and `macos-x64` artifacts whose
smoke runs passed inside the build pipeline, which is CI evidence about the build
runners, not about a Mac a customer owns.

**Other Windows machines - testimony, not evidence.** The owner reports that a second
Windows laptop updated as well. It has not been read back, so it is recorded here as
corroboration and nothing more.

---

## Language (English / فارسی)

The dashboard and the Windows `Mapsim_BOT` control center both speak English
and Persian. The two languages share one code path - no logic, no calculation
and no trading value differs between them; only the visible text is swapped.
The macOS / Linux menu (`mapsim-menu.sh`) stays English: those terminals shape
Persian themselves, so the language switch is a Windows feature.

**Dashboard (web page).** The `EN` / `FA` pill in the masthead switches the
language instantly. The pill always names the language it switches **to**, not
the one already on screen: it reads `FA` while the page is English and `EN`
while it is Persian, and the tooltip says the same thing, so the button never
offers the language you are already reading. The choice is stored in the browser
(`mapsim.lang`), so the next visit opens in the same language. In Persian the
page switches to `dir="rtl"`, uses a Persian font stack (Vazirmatn, IRANSansX,
IRANSans, Segoe UI, Tahoma) and normalises letter spacing, so nothing is clipped
or reversed.

**Control center (its own window, Windows).** Press **L** in the main menu (or
pick the `Language` item) to toggle between English and Persian. The item
follows the same rule as the web pill - it shows the language you are about to
switch to, `Language: FA` in the English menu and `زبان: EN` in the Persian one,
while the `Language` row of the panel keeps showing the language in use. The
choice is saved in `%APPDATA%\MapsimDashboard\dashboard-lang` on Windows and is
read on the next start; the panel is redrawn in the selected language.

In Persian the control center opens a small window of its own instead of
drawing into the console. A Windows console cannot do either half of Persian
typography - it shows every letter on its own and it lays a line that mixes
Persian with numbers and English words out piece by piece from the left - so the
sentence reads scrambled in Windows 10, Windows 11, Windows Server and in every
font, and no console setting fixes it. The window keeps the same menu code and
paints it into a right-to-left log with an input box and a `تأیید` button, so
only the destination of the text changes.

A window is not a fixed-width console, so the page is drawn for the window
instead of copied from the console: the header is a real wordmark
(`MAPSIM BOT`) with a subtitle instead of the console's block-art logo, the
separators are measured from the window width so they span the whole page,
every line keeps its own indent, and every line is aligned once - right for
Persian - so nothing is ragged. The menu keeps the same items, colours and
numbering as the console, wraps long text instead of running off the page, and
counts `۱` to `۱۴` plus `L` for the language. It picks the first font it finds
from Vazirmatn, Vazir, IRANSansX, IRANSans, IRANYekan, Sahel, Shabnam, Segoe UI
and Tahoma - all of them shape Persian - so nothing has to be installed. Answers
typed with a Persian keyboard (`۱`, `۲`, and بله / خیر for yes / no) are
understood everywhere the menu asks for a number or a y/n. If the window cannot
be opened, the menu says so and stays usable in the console.

English is unchanged: it still runs in the console with the same box frame and
the same layout as before. Pressing **L** in the Persian window closes it and
brings the console back - including the console window that the `Mapsim_BOT`
shortcut hides while the Persian window is open - so the English menu is never
painted into a right-to-left page. `-Console` (or `MAPSIM_MENU_CONSOLE=1`)
forces the console even for Persian, for terminals such as Windows Terminal that
can render the text themselves.

**What stays in English.** Anything that is an original name rather than a
label is never translated: symbols and tickers, Expert Advisor input names, CSV
rule names, log lines and log categories, file paths, JSON field names,
account/ticket numbers and the standard trading jargon the EA prints. A line
with no dictionary entry is printed exactly as the English build prints it, so
a string that is not translated yet can never look broken.

**Adding a language string.** Every new page, card or field only needs one line
in `web/i18n.fa.js` (`"English text": "متن فارسی"`); composed sentences
(`"Session: ASIA · closed"`) use the ordered pattern list in the same file. The
menu uses the same idea: an entry in the `FaText` table in `mapsim-menu.ps1`,
and a pattern in `FaRules` when the line mixes fixed text with live values.

### Branded errors (menu 1.4.0)

No problem the control center reports is bare text any more. Every failure
verdict (`[FAIL]`, `[WARN]`) and every error line goes through one chokepoint,
`Write-MapsimError`, which prints the Mapsim network emblem - three nodes of the
logo's ring, joined the way the logo joins them - the `MAPSIM` wordmark and a
brand rule above the message. The accent is the logo's own magenta `#F213EF`
into purple `#8311EC`, sent as 24-bit ANSI, the same two colours the dashboard
and the customer site use. The message itself is not rewritten: same sentence,
same dictionary entry, same wording in both languages.

The Persian window shows the same error as a branded strip under the title bar:
the real transparent emblem (the owner's `mapsim-logo.jpeg`, carried inside the
script as base64 so nothing has to be downloaded), a dark tile with the brand
hairline, a severity bar on the reading edge and one slow sheen crossing the
tile. The strip hides itself after a few seconds and on every page change, and
the timer only runs while an error is on screen. The emblem is docked to the
edge the page is read from, so Persian reads logo-first from the right and
English from the left. A console cannot animate, so the English console and the
macOS / Linux menu get the same banner without the motion.

`mapsim-menu.sh` carries the identical banner through `msg_err` and
`msg_problem`, so a terminal on any platform reads the same way. Informational
notices (an update is available, a choice is out of range) keep their plain
amber line - they are not problems.

This is a presentation layer: no menu item, number, licence rule or calculation
changed, and no new dashboard release was created. Only the menu's own
self-update counter advanced (1.3.9 -> 1.4.0), which is what makes installed
copies pick the change up on their next start.

### A log that scrolls (menu 1.4.1)

The Persian window's log had `ScrollBars = 'None'`, on the belief that a
right-to-left RichTextBox paints its scrollbar over the text. With no bar the
control has no scroll range at all: `ScrollToCaret()` had nothing to move, the
wheel had nothing to turn, and every line below the window's bottom edge was
simply unreachable. A long page - the licence screen above all - therefore ended
in mid-sentence with no way to read the rest.

The belief was measured and found false on this build: a docked log of 908 px
reports 891 px of client area with the bar shown, so the control reserves the
bar's width and no text runs under it. The bar is now `Vertical`, sitting at the
reading edge (left in Persian, right in English), and the caret follow that was
already in `Write-GuiLine` finally moves the page.

Two further gaps were closed with it. Windows delivers a wheel turn to the
control that holds the focus, and while the menu asks a question that is the
answer box, not the log - measured: a turn over the log moved it 0 lines with the
box focused and 18 with the log focused. A small message filter now hands the
turn to the log whenever the pointer is over it, without taking the focus off
the answer box, and it is re-pointed when a language change recreates the log's
handle. And the answer strip and the error strip each take height from the log
when they appear, which left the line just printed - usually the question itself
- below the new bottom edge; the log now follows the caret on every size change.

Again a presentation layer only: no menu item, number, licence rule or
calculation changed and no new dashboard release was created. Only the menu's
self-update counter advanced (1.4.0 -> 1.4.1).

## Access the dashboard from the internet

By default the dashboard listens on `127.0.0.1` and can only be opened on the
same computer - and in that mode there is **nothing to type**: the licence is
verified backstage on every request. To watch it from other machines (your
phone, another computer, the office), run it with **public mode**: it binds to
`0.0.0.0` and a short **access key** protects the port. The easiest way is the
control center: run `Mapsim_BOT`, choose **7) Access mode (local / internet)**
(or start with menu 2 and pick "internet") — it checks the licence and the port,
creates the key if needed and prints the ready-to-open link. For scripted
installs:

```sh
# macOS / Linux (install + start, public)
sh install.sh --public

# or, for an installed dashboard (the licence is read from ~/.mapsim):
mapsim-dashboard --bind 0.0.0.0 --access-key "a-long-enough-secret" --no-browser
```

```powershell
# Windows (install + start, public)
.\install.ps1 -Public
```

The key is resolved in this order: the `--access-key` argument, the
`MAPSIM_DASHBOARD_ACCESS_KEY` environment variable, then
`~/.mapsim/dashboard.access` (`%USERPROFILE%\.mapsim\dashboard.access` on
Windows). It must be at least 12 characters. Open
`http://<machine-ip>:8765/?k=<key>` once from any device: the key is exchanged
for an HttpOnly, SameSite=Strict session cookie (12 hours, kept in server
memory only) and the address bar is cleaned by a redirect. A public bind
**without** a key is refused at startup with a four-line explanation - the
port is never left open.

> Security notes
> - The licence gate runs on every request regardless of the access mode; the
>   access key only protects the port, it never replaces the licence.
> - For anything beyond a trusted LAN, put the dashboard behind **HTTPS**
>   (for example `caddy reverse-proxy --from https://dash.example.com
>   --to 127.0.0.1:8765`) or an **SSH tunnel** / VPN, because the key and the
>   cookie travel unencrypted over plain HTTP.
> - On Linux you may need to open the port, e.g. `sudo ufw allow 8765/tcp`.
> - On Windows the installer adds a firewall rule when it can; otherwise run
>   PowerShell as Administrator once.

---

## Run at startup (background service)

To have the dashboard start automatically after every reboot:

```sh
sh install.sh --service        # macOS/Linux (add --public if it must also be reachable remotely)
```

```powershell
.\install.ps1 -Service         # Windows: scheduled task that starts at logon
```

This installs:
- **Linux** — a systemd service (`systemctl status mapsim-dashboard`) that
  starts at boot. Run as root for a system-wide service; otherwise it becomes
  a user service that survives logout (`loginctl enable-linger`).
- **macOS** — a per-user LaunchAgent that starts at login and restarts the app
  only if it crashes (`launchctl list | grep mapsim`).
- **Windows** — a scheduled task `MapsimDashboard` that starts at logon and
  restarts on failure (`Get-ScheduledTask MapsimDashboard`).

Restarts are capped on every operating system (systemd `StartLimitBurst`,
launchd `ThrottleInterval`, task `RestartCount 3`), so a broken install cannot
spin forever in the background. After installing, `Mapsim_BOT` → **5) Service
management** has start / stop / restart / enable / disable / status; **6) Remove
auto-start service** uninstalls it.

When you stop the dashboard (menu 3, `Mapsim_BOT --stop`), the menu stops every
process of the packaged app — PyInstaller onefile runs a parent and a child, and
killing only one leaves the other holding the port — and also stops the service
when it is enabled, so nothing restarts behind your back. An update restarts the
service afterwards with the new version.

### Background processes and logs

- The dashboard runs as one process tree. `Mapsim_BOT --status` shows the PID,
  port and URL; `Mapsim_BOT --stop` stops the whole tree and verifies the port
  was released.
- Only startup and error lines are logged (HTTP access lines are off in the
  dashboard itself). `dashboard.log` is capped: past 256 KB the newest 200
  lines are kept, and the same rule applies to the app's own windowed-build log.
  Nothing grows without bound.
- Service output goes to the service manager (systemd journal, `journalctl
  --user -u mapsim-dashboard`) or to the same capped `dashboard.log` on macOS,
  so access logs never fill the disk.


To remove the service (the app stays installed):

```sh
sh install.sh --remove-service
```

```powershell
.\install.ps1 -RemoveService
```

---

## Remove everything (uninstall)

> Prefer the control-centre menu? **Item 8** is now an uninstall submenu on both
> Windows (`Mapsim_BOT`) and macOS/Linux (`Mapsim_BOT` / `mapsim-menu.sh`). It
> removes each component on its own - dashboard, License Agent, Expert Advisor,
> the control-centre menu, or logs/caches - or all at once. It **keeps** the
> analysis database and the licence (`.mapsim`) by default so a reinstall reuses
> the same device and spends no new rebind; only the explicit **clean** option
> deletes them, and it writes a timestamped backup archive first. MetaTrader and
> your charts are never touched, and the Expert is only removed with MT5 closed.
> The commands below are the equivalent all-at-once clean removal run without
> opening the menu.

To stop the dashboard and delete every file it installed:

```sh
sh install.sh --uninstall      # macOS/Linux
```

```powershell
.\install.ps1 -Uninstall       # Windows
```

This removes the app, the auto-start service/task, the `mapsim-dashboard` and
`Mapsim_BOT` commands, the `PATH` line the installer added to your shell startup
files, the desktop shortcut / app-menu entry, the saved license (`~/.mapsim`)
and the log folder. Nothing is left behind and MetaTrader 5 / the Expert
Advisor are never touched. Manual equivalent:

- **macOS** — quit the app, then delete `~/Applications/MapsimDashboard.app`
  and `~/Library/Application Support/MapsimDashboard`; remove
  `~/.local/bin/mapsim-dashboard` and `~/.local/bin/Mapsim_BOT`, and the
  `# Mapsim BOT: put ~/.local/bin on PATH` block from your shell startup file;
  if a service was installed also delete `~/Library/LaunchAgents/com.mapsim.dashboard.plist`
  and run `launchctl bootout gui/$UID ~/Library/LaunchAgents/com.mapsim.dashboard.plist`.
- **Linux** — `pkill -f MapsimDashboard`, then delete `~/.local/share/MapsimDashboard`,
  `~/.local/bin/mapsim-dashboard`, `~/.local/bin/Mapsim_BOT`,
  `~/.local/share/applications/mapsim-dashboard.desktop` and
  `~/.config/mapsim-dashboard`, and remove the
  `# Mapsim BOT: put ~/.local/bin on PATH` block from your shell startup file;
  if a root service was installed also run
  `sudo systemctl disable --now mapsim-dashboard.service` and delete
  `/etc/systemd/system/mapsim-dashboard.service`.
- **Windows** — end `MapsimDashboard.exe` in Task Manager, then delete
  `%LOCALAPPDATA%\MapsimDashboard`, `%APPDATA%\MapsimDashboard` and the
  `Mapsim Live Dashboard` shortcut; if a service was installed also run
  `Unregister-ScheduledTask -TaskName MapsimDashboard -Confirm:$false`.

---

## Run the app (end users)

You can use the one-command installer above, or install manually:

1. Open the **Releases** page of this repository and download the archive for
   your system:

   | System | Asset |
   |---|---|
   | macOS (Apple Silicon) | `MapsimDashboard-macos-arm64.zip` |
   | macOS (Intel) | `MapsimDashboard-macos-x64.zip` |
   | Windows x64 | `MapsimDashboard-windows-x64.zip` |
   | Linux x64 | `MapsimDashboard-linux-x64.tar.gz` |

2. Unpack and start the app:
   - **macOS** — open `MapsimDashboard.app`. If macOS blocks it, right-click the
     app and choose **Open**.
   - **Windows** — run `MapsimDashboard.exe`. If SmartScreen appears, choose
     **More info → Run anyway**.
   - **Linux** — `chmod +x MapsimDashboard` once, then run it.

The dashboard opens in your browser at `http://127.0.0.1:8765/`. If that port is
busy, start it from a terminal with `--port 8799` (or any free port).

Each release ships a `.sha256` checksum file next to the archive. Verify it
before running a downloaded build.

### Where the data comes from

The app only reads data. It accepts a snapshot from any of these sources:

1. **Local MetaTrader 5 — detected automatically.** The dashboard scans the
   default MT5 data folders for `MapsimLive/snapshot.json`:
   - Windows: `%APPDATA%\MetaQuotes\Terminal\<instance>\MQL5\Files\MapsimLive\snapshot.json`
     for every installed terminal, plus portable installs under
     `%ProgramFiles%\MetaTrader 5\MQL5\Files`
   - macOS: `~/Library/Application Support/net.metaquotes.wine.metatrader5/drive_c/Program Files/MetaTrader 5/MQL5/Files/MapsimLive/snapshot.json`
   - Linux (Wine): `~/.wine/drive_c/Program Files/MetaTrader 5/MQL5/Files/MapsimLive/snapshot.json`

   When several terminals or snapshots exist, the newest file wins. The path is
   resolved once at startup: with a single MT5 data folder the dashboard picks
   up the snapshot as soon as the EA writes it, even if MT5 was started after
   the app. With several terminals, start MT5 first and restart the app if the
   wrong snapshot was chosen. If MT5 uses a custom data folder, use one of the
   options below instead.
2. **Snapshot file** — `--file /path/to/snapshot.json` or the
   `MAPSIM_SNAPSHOT` environment variable.
3. **User data folder** — if started with no arguments and a `snapshot.json`
   exists in the per-user folder below, it is used automatically:
   - macOS: `~/Library/Application Support/MapsimDashboard/snapshot.json`
   - Windows: `%APPDATA%\MapsimDashboard\snapshot.json`
   - Linux: `~/.local/share/MapsimDashboard/snapshot.json`
4. **Link tab** — connect over SFTP from inside the dashboard. The password is
   kept in memory only and is never returned by the local API or written to
   logs.

If no data is available, the UI opens in a waiting state. Simulated data is
never shown automatically.

### The SYSTEM tab (2.0.0)

The last tab answers the question the other tabs leave open: is this setup
healthy right now? It is built from one server-side document
(`GET /api/system`), so it reports what the dashboard is actually doing, not
what the browser guesses.

- **Headline figures** - licence state, days remaining, snapshot age and the
  version pair (dashboard and the Expert build that wrote the snapshot).
- **Licence terms** - product, expiry date, days left, the account inside the
  licence and the account the terminal is logged into. Since 2.1.0 the customer
  never sees a username, a device fingerprint or an internal file path here.
- **What the licence allows** - new entries, position management, device app,
  device assistance, MT5 terminal and database, each marked ALLOWED or
  BLOCKED, so a licence that was downgraded without notice is visible
  immediately.
- **Transport and exposure** - the access mode ("none (this computer)" on
  loopback, "access key" beyond it), the bind address, uptime, the snapshot
  source (local file or SFTP), schema, sequence, size and read counters.
- **Health checklist** - six rows (licence, freshness, terminal, account
  binding, transport, exposure) in ok / attention / critical state, summarised
  in one badge.
- **Renewal** - the shop link (`shop.mapsim.shop`), the release page and the
  days left beside them, so renewal never needs a hunt for a URL.

The tab refreshes every five seconds while it is open and writes nothing. It
reads the same snapshot as the other tabs: in remote mode the transport row
says SFTP and the freshness row follows the polled file, exactly like the rest
of the dashboard.

### Logs

Fatal startup errors and redirected output in windowed builds are written to
`dashboard.log` in the same per-user folder.

---

## Build locally (maintainers)

You need Python 3.9–3.13 and local access to the private dashboard source
folder. The source is never modified.

```bash
cd Dashboard_Release

python3 -m venv .venv
source .venv/bin/activate          # Windows: .venv\Scripts\activate
python -m pip install --upgrade pip
python -m pip install -r requirements-build.txt

python build.py --source /absolute/path/to/dashboard-source --out dist
```

Outputs:

| System | Artifact |
|---|---|
| macOS | `dist/MapsimDashboard.app` |
| Windows | `dist/MapsimDashboard.exe` |
| Linux | `dist/MapsimDashboard` |

`dist/SHA256SUMS` contains the checksum of the executable.

### Verify the build

Since 2.1.0 there is no licence file and no username/password to pass. The
smoke test starts the artifact in demo mode on a free port and accepts either
outcome that proves the build works: a healthy `/api/snapshot` payload, or the
licence gate's branded bilingual notice (403 locked / 503 fixable) with its
public `notice.css`.

```bash
# macOS
python smoke_test.py --artifact dist/MapsimDashboard.app

# Windows
python smoke_test.py --artifact dist/MapsimDashboard.exe

# Linux
python smoke_test.py --artifact dist/MapsimDashboard

# license-free variant (always serves data)
python smoke_test.py --artifact dist/MapsimDashboardFree.exe --license-free
```

The smoke test fetches the bundled page, stylesheet, script and logo on a
healthy answer, then stops the whole process tree and confirms the port was
released. CI runs the same command on every platform; no credential is created
on the runner and nothing is attached to the release.

### What is bundled

Only these files are copied into the build:

- `live_dashboard.py`, `lease_gate.py`, `market_engine.py`, `mock_feed.py`,
  `news_feed.py`
- `mapsim_license_agent.py` from the product repo's `Agent/` folder (licensed
  variant only), bundled as data so `lease_gate` can import the Agent's own
  verifier inside the one-file build
- `web/` (the UI)
- `Logo/` (logo and icon)
- `runtime/candles_sampled.json` (sample candles for the Market tab)

These are rejected and never copied:

- `sftp.evd` and any `*.evd`, `*.p12`, `*.pfx`, `*.key`, `*.pem`
- `runtime/snapshot.json` (live account data)
- `backup_*` folders, `.env`, `.DS_Store`, live logs

### Safety checks in `build.py`

- The source is only read; staging happens inside `Dashboard_Release/.build`
  and is deleted afterwards.
- SHA-256 hashes of every whitelisted source file (and the bundled Agent) are
  compared before and after the build; any difference fails the build.
- The finished artifact is scanned for the password value stored in
  `sftp.evd`; a match fails the build and the value is never printed.
- `PYTHONDONTWRITEBYTECODE=1` prevents even `__pycache__` from appearing next
  to the source.
- `validate_bundled_agent()` runs before any staging: a build is refused when
  the Agent it is about to bundle carries no readable `AGENT_VERSION`, sits
  below the key-format floor (**Agent 2.3.3**, the first verifier that opens
  both device-key seals), or is behind the newest published `agent-vX.Y.Z`. A
  dashboard release can therefore no longer ship the combination that turned an
  active licence into a tampering accusation. `--allow-agent-skew` is the
  maintainer override, and an unreachable GitHub answer warns rather than
  failing an offline build. `Tools/test_build_guard.py` pins all of it.

### `build.py` options

| Option | Purpose |
|---|---|
| `--source` | **Required.** Path to the private dashboard source folder |
| `--license-free` | Build the free variant (no licence gate, no Agent bundled) |
| `--out` | Output folder (default `./dist`) |
| `--name` | Artifact name (default `MapsimDashboard`) |
| `--console` | Keep a console window (debugging only) |
| `--icon` | Custom `.png`, `.ico` or `.icns` icon |
| `--keep-stage` | Keep `.build/` for inspection |
| `--skip-secret-scan` | Skip the credential scan (not recommended) |
| `--allow-agent-skew` | Ship despite a bundled licence verifier behind the published Agent (maintainer override; the key-format floor is still enforced) |

---

## Automated releases

The workflow builds on four GitHub-hosted runners:

- `macos-latest` (Apple Silicon)
- `macos-15-intel` (Intel)
- `windows-latest` (x64)
- `ubuntu-22.04` (x64)

It runs from **Actions → dashboard-build → Run workflow**, or automatically when
a tag starting with `dashboard-v` is pushed. Other tags in this repository are
not affected.

The workflow file lives at the repository root (`.github/workflows/`) because
GitHub only reads workflows from that location; it operates on the
`Dashboard_Release/` folder.

### Setup

1. Keep the dashboard source in a **private** repository.
2. In this repository, under **Settings → Secrets and variables → Actions**:
   - Variables: `SOURCE_REPO` = `owner/private-source-repo`,
     `SOURCE_SUBPATH` = folder that contains `live_dashboard.py` (optional).
   - Secret: `SOURCE_REPO_TOKEN` = a fine-grained token with read-only
     **Contents** access to that private repository.
3. Push a release tag:

   ```bash
   git tag dashboard-v1.0.0
   git push origin dashboard-v1.0.0
   ```

The release job attaches every archive and its `.sha256` checksum to the GitHub
release. The private source token is used only inside the runner and is never
written to disk or to the release.

The tag must match `DASHBOARD_VERSION` in the source (`dashboard-v1.0.6` ↔
`DASHBOARD_VERSION = "1.0.6"`). The first build step compares the two and fails
with `tag ... does not match DASHBOARD_VERSION` otherwise — the footer and the
update checker read that constant, so a mismatch would ship a build that reports
the wrong version.

If `SOURCE_REPO` is not configured, the build stops with a clear error instead
of producing an incomplete release.

### Optional code signing

Signing is skipped automatically unless the following secrets exist.

| Secret | Purpose |
|---|---|
| `MACOS_CERTIFICATE_P12` | Developer ID certificate (Base64) |
| `MACOS_CERTIFICATE_PASSWORD` | Password for the `.p12` |
| `MACOS_SIGNING_IDENTITY` | e.g. `Developer ID Application: Name (TEAMID)` |
| `APPLE_ID` | Apple ID for notarization |
| `APPLE_TEAM_ID` | Apple Team ID |
| `APPLE_APP_PASSWORD` | App-specific password |
| `WINDOWS_CERTIFICATE_PFX` | Code-signing certificate (Base64) |
| `WINDOWS_CERTIFICATE_PASSWORD` | Password for the `.pfx` |

Never commit certificates, passwords or tokens to the repository.

---

## Security notes

- **Never commit** `sftp.evd`, `*.evd`, `.env`, `snapshot.json`, backups or any
  credential. The release folder's `.gitignore` covers the common cases.
- Binaries are distributed through **Releases**, not committed to the
  repository. The repository should contain only the build tooling.
- PyInstaller protects distribution, not the source itself. Python bytecode and
  frontend assets can be extracted from a frozen app. Use Nuitka/PyArmor or a
  native rewrite if stronger protection is required.
- Do not attach the private source archive to a release.

---

## Troubleshooting

| Problem | Fix |
|---|---|
| `PyInstaller is not installed` | `python -m pip install -r requirements-build.txt` |
| `source folder not found` | Pass the correct absolute path with `--source` |
| App opens but shows no data | Use `--file`, `MAPSIM_SNAPSHOT`, or the Link tab |
| Port already in use | Start again with `--port <free-port>` |
| macOS reports a damaged app | Download the build again; signed/notarized builds are recommended |
| Windows SmartScreen warning | Use a signed build, or **More info → Run anyway** |
| Linux: `Permission denied` | `chmod +x MapsimDashboard` |
| Runtime `certifi` / `paramiko` error | Rebuild with `requirements-build.txt` |

For a failed packaged run, attach the `dashboard.log` file from the per-user
folder. It never contains the SFTP password.

---

## License

See the `LICENSE` file in the repository root.
