# Mapsim BOT control center - interactive management menu for Windows.
#
# Single source of truth for installing, starting, stopping, servicing and
# removing the Mapsim Live Dashboard. install.ps1 only downloads this file
# and runs it.
#
# Usage:
#   Mapsim_BOT                  open the interactive menu
#   Mapsim_BOT -Status          one-line status
#   Mapsim_BOT -AutoUpdate      unattended update pass (what the hourly task runs)
#   Mapsim_BOT -UpdateNow       update everything now, whatever the policy says
#   Mapsim_BOT -ExpertBuild best   install the most capable build this CPU can run
#   .\mapsim-menu.ps1 -Bootstrap [-Public] [-Service] [-NoLaunch] [-Version X]
#                              [-ExpertBuild portable|best|<target>]
param(
  [switch]$Bootstrap,
  [switch]$Public,
  [switch]$Service,
  [switch]$NoLaunch,
  [switch]$Status,
  [switch]$Stop,
  [switch]$RemoveService,
  [switch]$Uninstall,
  [switch]$Console,
  [switch]$AutoUpdate,
  [switch]$UpdateNow,
  [string]$Version,
  # Which Expert build to install when the repository publishes more than one:
  # portable (the default, runs on every 64-bit CPU), best (the most capable build
  # this machine can run) or the name of one target, e.g. avx2.
  [string]$ExpertBuild
)

$ErrorActionPreference = 'Stop'
$Repo = 'MAPSIM-co/Mapsim_Assistance_Bot'
# Bumped whenever this file changes in a way an installed copy must receive: at
# start the menu compares this number with the copy published on main and
# replaces its own installed file when that one is newer (Update-MenuSelf).
# One control centre, one number: the macOS/Linux file (mapsim-menu.sh) carries
# the same value and the two are bumped together, so the version a customer reads
# is the version of the product, not the version of one platform's script.
# 1.7.1: nothing in this file changed - it has piped the serial to the Agent for
# a long time - but the two menu files are one program and carry one version, so
# the handoff fix in mapsim-menu.sh moves this number with it.
# 1.7.4: menu box graphics. The "Versions & updates" heading was one column short
# of its own frame, and the Agent renewal row printed locale-dependent DateTimes
# (with year and seconds) that overflowed the fixed 79-column box on some
# machines. The heading width is corrected, the timestamps are formatted
# compactly and locale-independently, and the row renderer now clamps any
# over-wide value so the frame can never break on any computer.
# 1.7.5: uninstall is now a submenu. The old item 8 could only wipe the whole
# install and never touched the Expert. It now removes each component separately
# (dashboard, Agent, Expert, menu) or all at once, and follows a product standard:
# the analysis database and the licence are kept unless the customer chooses the
# clean uninstall, which writes a timestamped backup first. MetaTrader itself and
# the user's charts are never removed, and the Expert is only taken out with MT5
# closed. The snapshot / data source picker the Linux and macOS menus have always
# had is now here too: it was not broken on Windows, only left out, because a
# single terminal is auto-detected from a predictable %APPDATA% path. The frozen
# dashboard already honours a MAPSIM_SNAPSHOT / --file override, so with several
# terminals or a custom MT5 data folder the customer can now pin the file here.
# 1.7.6: the clean uninstall (and the menu / everything paths) now really finishes
# on Windows. The old code only stopped the dashboard, so a licence renewal running
# as mapsim-license-agent.exe stayed in Task Manager and locked its folder, and it
# tried to delete mapsim-menu.ps1 from the very process executing it - which Windows
# never allows - so the AppData folders survived. Every Mapsim process is stopped
# first, the folder that holds the running script is removed by a detached helper
# once this window exits, and the desktop shortcut is cleared from the real,
# OneDrive-redirected and public desktops (a renamed icon included).
# 1.7.7: the licence cycle no longer strands a machine. Removing the licence and
# activating the same serial again on the SAME computer reported "this licence
# belongs to another machine", because the Agent deleted ~/.mapsim\device.json and
# the server re-bound the seat to a brand new device id. The menu now preserves that
# identity across any licence removal, and a tampered or stale local licence file is
# explained as a local fix (item 4 refresh) instead of a server lock - the admin panel
# really does still show the licence active, because only this machine was blocked.
# 1.7.9: and the dashboard's own answer is printed with the reason, not only the
# verdict. Gate 2.2.0 sends one sentence per block code plus a technical line (code,
# Agent reason, who decided it, which versions), so "This licence is locked" can no
# longer stand in for eight different problems and a screenshot is enough to help.
# 1.8.0: the licence screen now asks both halves and reports when they disagree. An
# installed dashboard judges the lease with the copy of the Agent frozen inside its
# own build, so a build older than the licence files on the machine can refuse a
# licence the Agent on that same machine calls ACTIVE - which is exactly how a laptop
# ended up locked, told to contact support, while its serial was active on the site.
# The menu is the one part of the product that updates itself, so it is the one place
# that can still reach a customer stranded on an old build and say: update this.
$MapsimMenuVersion = '1.9.1'
$MenuUrl = "https://raw.githubusercontent.com/$Repo/main/Dashboard_Release/mapsim-menu.ps1"

# raw.githubusercontent.com can hand back the file from before the newest push
# for up to five minutes, and a query string does not help: measured on this
# machine, ?v=<ticks> still returned 1.3.2 several minutes after 1.3.3 was
# pushed, while the same file addressed by commit returned 1.3.3 at once. A
# file pinned to a commit is immutable, so one API call removes the window.
# When the API cannot be reached the plain main URL is used, which is what this
# menu always did, so a rate limit or a firewall never blocks an install.
function Get-PinnedUrl([string]$Path) {
  $plain = "https://raw.githubusercontent.com/$Repo/main/$Path"
  try {
    $headers = @{ 'User-Agent' = 'Mapsim-BOT'; 'Accept' = 'application/vnd.github.sha' }
    $raw = (Invoke-WebRequest -Uri "https://api.github.com/repos/$Repo/commits/main" -Headers $headers -TimeoutSec 10 -UseBasicParsing).Content
    if ($raw -is [byte[]]) { $raw = [Text.Encoding]::ASCII.GetString($raw) }
    $sha = ([string]$raw).Trim()
    if ($sha -match '^[0-9a-f]{40}$') { return "https://raw.githubusercontent.com/$Repo/$sha/$Path" }
  } catch { }
  return $plain
}
$AgentPath = 'Agent/mapsim_license_agent.py'
$MenuPathInRepo = 'Dashboard_Release/mapsim-menu.ps1'
# Used only when GitHub cannot be reached at all (offline, DNS, rate limit), so
# a first install can never land on a build older than the newest release known
# when this file was written. It is never installed over a newer build.
$FallbackVersion = 'dashboard-v2.1.0'
$AppDir = Join-Path $env:LOCALAPPDATA 'MapsimDashboard'
$Binary = Join-Path $AppDir 'MapsimDashboard.exe'
# Kept outside AppDir: an update replaces AppDir wholesale, and a menu that
# lived inside it would be deleted mid-update along with the running script.
$MenuDir = Join-Path $env:LOCALAPPDATA 'MapsimBOT'
$MenuPath = Join-Path $MenuDir 'mapsim-menu.ps1'
$ShimPath = Join-Path $AppDir 'Mapsim_BOT.cmd'
$ConfigDir = Join-Path $env:APPDATA 'MapsimDashboard'
$EnvFile = Join-Path $ConfigDir 'dashboard-access.env'
$PidFile = Join-Path $ConfigDir 'dashboard.pid'
$PortFile = Join-Path $ConfigDir 'dashboard.port'
$LogFile = Join-Path $ConfigDir 'dashboard.log'
$LogMaxBytes = 262144
$LogKeepLines = 200
$TaskName = 'MapsimDashboard'
# policy=auto on Windows needs the same background heartbeat the macOS/Linux
# timer has: the hourly task below runs this same file with -AutoUpdate, so a
# release published while nobody opened the menu is still installed.
$UpdateTaskName = 'MapsimDashboardUpdate'
$LicenseDir = Join-Path ([Environment]::GetFolderPath('UserProfile')) '.mapsim'
# 1.5.0: one licence, no second credential. The dashboard verifies the Agent's
# lease backstage on every request; on this computer nothing is ever asked.
# Internet mode is protected by a random access key kept in this file (the
# dashboard build reads it itself). The menu prints one ready link that carries
# the key once and turns it into a 12 h session cookie - no username, no
# password, no browser dialog. The old derived login (dashboard.license /
# dashboard.auth) and the python no-login bridge are gone; Remove-LegacyPieces
# clears them from machines that still carry an older install.
$AccessKeyFile = Join-Path $LicenseDir 'dashboard.access'
# The licence Agent (the EA half): the only thing on the customer machine that
# talks to the licence server. It used to have its own menu
# (Agent\mapsim-license.ps1), which meant two menus for one product; the
# customer now does everything from here and never sees a second entry point.
$AgentDir = Join-Path $MenuDir 'agent'
$AgentExe = Join-Path $AgentDir 'dist\mapsim-license-agent.exe'
$AgentPy = Join-Path $AgentDir 'mapsim_license_agent.py'
$AgentUrl = "https://raw.githubusercontent.com/$Repo/main/Agent/mapsim_license_agent.py"
$AgentLeaseFile = Join-Path $LicenseDir 'lease.json'
# The MQL5 folder(s) the Agent writes the lease into. One path per line; empty
# or missing means the Expert cannot see the licence at all.
$AgentMql5File = Join-Path $LicenseDir 'ea_mql5.txt'
$AgentTaskName = 'MapsimLicenseAgent'
$script:AgentLauncher = $null
$script:AgentSummary = $null
$script:AgentFields = $null
$script:DashboardAnswer = $null
$script:DashboardAnswerAt = [DateTime]::MinValue
$script:AgentOutput = ''
$VersionFile = Join-Path $ConfigDir 'dashboard.version'
$UpdatePolicyFile = Join-Path $ConfigDir 'update-policy'
$UpdateCacheFile = Join-Path $ConfigDir 'update-cache.json'
$UpdateLogFile = Join-Path $ConfigDir 'update.log'
$EaCacheFile = Join-Path $ConfigDir 'ea-cache.json'

# ---------------------------------------------------------------- language (presentation only)
# Menu text is translated at the output layer: the Write-Host replacement below,
# Ui-Row, Ui-Item and Read-Default pass every string through Find-FaText before it
# is printed. A string with no entry and no matching pattern is printed unchanged,
# so both languages run exactly the same code and a missing line can never break
# the menu. The choice is stored in %APPDATA%\MapsimDashboard\dashboard-lang;
# press L in the main menu to switch.
#
# Persian is not drawn by the console: a console shows Persian letters unjoined
# and lays a line that mixes Persian with numbers and English words out piece by
# piece from the left, so the sentence reads scrambled on every Windows version
# and in every font. Persian mode therefore uses the window host below, which is
# the only host that shapes and orders the text correctly. English and the
# non-interactive switches keep the plain console.
$MenuLangFile = Join-Path $ConfigDir 'dashboard-lang'
$script:MapsimLang = 'en'
try {
  if (Test-Path $MenuLangFile) {
    $savedLang = (Get-Content -Path $MenuLangFile -Raw).Trim().ToLowerInvariant()
    if ($savedLang -eq 'fa') { $script:MapsimLang = 'fa' }
  }
} catch { }

$script:FaWord = @{
  'running'  = 'در حال اجرا'
  'stopped'  = 'متوقف'
  'enabled'  = 'فعال'
  'disabled' = 'غیرفعال'
  'installed'= 'نصب‌شده'
  'yes'      = 'بله'
  'no'       = 'خیر'
  'unknown'  = 'نامشخص'
  'saved'    = 'ذخیره‌شده'
  'not set'  = 'تنظیم‌نشده'
  'notify'   = 'اطلاع‌دهی'
  'auto'     = 'خودکار'
  'off'      = 'خاموش'
  'local'    = 'محلی'
  'internet' = 'اینترنت'
  'free'     = 'آزاد'
  'active'   = 'فعال'
  'not active' = 'غیرفعال'
}

$script:FaText = @{
  # --- main frame ---------------------------------------------------------
  'Dashboard'                         = 'داشبورد'
  'App'                               = 'برنامه'
  'Version'                           = 'نسخه'
  'Menu'                              = 'منو'
  'Service'                           = 'اجرای خودکار'
  'Dashboard autostart'               = 'اجرای خودکار داشبورد'
  'Agent renewal task'                = 'زمان‌بند تمدید Agent'
  'Close and reopen the menu to run the installed update.' = 'برای اجرای بروزرسانی نصب‌شده، منو را ببندید و دوباره باز کنید.'
  'Agent update was not applied; the existing standalone version is retained.' = 'بروزرسانی Agent اعمال نشد؛ نسخهٔ مستقل موجود حفظ شد.'
  'The existing Agent renewal task could not be reconciled.' = 'اصلاح زمان‌بند تمدید Agent موجود انجام نشد.'
  'No previously selected MT5 folder is available; select a terminal in the Expert menu.' = 'پوشهٔ متاتریدر انتخاب‌شدهٔ قبلی در دسترس نیست؛ ترمینال را در منوی اکسپرت انتخاب کنید.'
  'Invalid terminal selection; nothing was changed.' = 'انتخاب ترمینال نامعتبر است؛ چیزی تغییر نکرد.'
  'Invalid Expert build metadata.' = 'اطلاعات بیلد اکسپرت نامعتبر است.'
  'Expert source integrity verification failed.' = 'بررسی صحت فایل مبدأ اکسپرت ناموفق بود.'
  'Expert staging verification failed.' = 'بررسی فایل آماده‌شدهٔ اکسپرت ناموفق بود.'
  'Installed Expert read-back failed.' = 'بررسی مجدد اکسپرت نصب‌شده ناموفق بود.'
  'The Expert catalogue is present but invalid; installation refused.' = 'فهرست بیلدهای اکسپرت موجود ولی نامعتبر است؛ نصب رد شد.'
  'Invalid Agent binary filename in manifest.' = 'نام فایل اجرایی Agent در manifest نامعتبر است.'
  'Agent staging digest mismatch.' = 'هاش فایل آماده‌شدهٔ Agent مطابقت ندارد.'
  'Installed Agent digest read-back failed.' = 'بررسی مجدد هاش Agent نصب‌شده ناموفق بود.'
  'Installed Agent version read-back failed.' = 'بررسی مجدد نسخهٔ Agent نصب‌شده ناموفق بود.'
  'Expert'                            = 'اکسپرت'
  'License'                           = 'لایسنس'
  'Access'                            = 'دسترسی'
  'Disk'                              = 'دیسک'
  'not installed'                     = 'نصب نشده'
  'unknown'                           = 'نامشخص'
  'saved'                             = 'ذخیره‌شده'
  'not set'                           = 'تنظیم‌نشده'

  # --- main menu items ----------------------------------------------------
  'Status'                            = 'وضعیت'
  'Start dashboard'                   = 'اجرای داشبورد'
  'Stop dashboard'                    = 'توقف داشبورد'
  'Install / update dashboard'        = 'نصب / بروزرسانی داشبورد'
  'Service management (start/stop/restart/enable/disable)' = 'مدیریت اجرای خودکار (اجرا / توقف / ری‌استارت / فعال / غیرفعال)'
  'Remove auto-start service'         = 'حذف اجرای خودکار'
  'Access mode (local / internet)'    = 'حالت دسترسی (فقط این رایانه / اینترنت)'
  'Uninstall everything'              = 'حذف کامل برنامه'
  'Uninstall / remove (menu, dashboard, agent, Expert)' = 'حذف / پاک کردن (منو، داشبورد، Agent، اکسپرت)'
  # --- uninstall submenu (1.7.5) -----------------------------------------
  'Uninstall - what stays and what goes' = 'حذف - چه چیزی می‌ماند و چه چیزی پاک می‌شود'
  'Database'                          = 'دیتابیس'
  'present (kept unless clean uninstall)' = 'موجود (حفظ می‌شود مگر در حذف کامل)'
  'none yet'                          = 'هنوز نیست'
  'active (kept unless clean uninstall)' = 'فعال (حفظ می‌شود مگر در حذف کامل)'
  'none'                              = 'هیچ'
  'Uninstall the dashboard (keeps licence and database)' = 'حذف داشبورد (لایسنس و دیتابیس می‌مانند)'
  'Uninstall the License Agent'        = 'حذف Agent لایسنس'
  'Uninstall the Expert Advisor (from MetaTrader 5)' = 'حذف اکسپرت (از متاتریدر ۵)'
  'Uninstall the control center menu'  = 'حذف منوی کنترل'
  'Remove logs and caches only (safe housekeeping)' = 'فقط حذف لاگ‌ها و کش‌ها (نگهداری بی‌خطر)'
  'Uninstall everything - KEEP licence and database' = 'حذف همه - لایسنس و دیتابیس بمانند'
  'Clean uninstall - BACK UP, then remove everything' = 'حذف کامل - اول پشتیبان، سپس پاک کردن همه'
  'Expert Advisor: install / update'  = 'اکسپرت: نصب / بروزرسانی'
  'Expert Advisor: version check'     = 'اکسپرت: بررسی نسخه'
  'Disk space / server storage'       = 'فضای دیسک / ذخیره‌سازی'
  'Snapshot file / data source'        = 'فایل snapshot / منبع داده'
  'License (one serial: Expert + dashboard)' = 'لایسنس (یک سریال: اکسپرت + داشبورد)'
  'ready'                             = 'آماده'
  'not built'                         = 'ساخته نشده'
  'Update policy (notify / auto / off)' = 'روش بروزرسانی (اطلاع / خودکار / خاموش)'
  'Exit'                              = 'خروج'
  # The L item names the language it switches TO, never the one on screen, so
  # it reads "Language: FA" in English and "زبان: EN" in Persian.
  'Language: FA'                      = 'زبان: EN'

  # --- versions & updates (1.5.4) ----------------------------------------
  # One block answers one question: which version of each of the three parts is
  # on this machine and is a newer one published. The labels Version, Menu and
  # Expert already exist; these are the lines that were still untranslated.
  'Versions & updates'                = 'نسخه‌ها و بروزرسانی'
  'Policy'                            = 'روش بروزرسانی'
  'Update'                            = 'بروزرسانی'
  'up to date'                        = 'به‌روز'
  'Update everything now'             = 'بروزرسانی همه (منو + داشبورد + اکسپرت)'
  'please choose 1-14, U or L.'       = 'یک شماره از ۱ تا ۱۴ یا U یا L را وارد کنید.'
  'nothing new on GitHub - everything is up to date.' = 'چیز جدیدی در گیت‌هاب نیست — همه چیز به‌روز است.'
  'Dashboard version'                 = 'نسخهٔ داشبورد'
  'Menu version'                      = 'نسخهٔ منو'
  'Expert version'                    = 'نسخهٔ اکسپرت'
  'everything is up to date'          = 'همه چیز به‌روز است'
  'the update pass is running, please wait ...' = 'بروزرسانی در حال اجراست، لطفاً صبر کنید ...'
  'update pass finished - check each component result above.' = 'بررسی بروزرسانی پایان یافت؛ نتیجهٔ هر مؤلفه را در بالا بررسی کنید.'
  'hourly update task installed (checks GitHub every hour).' = 'زمان‌بند بروزرسانی ساعتی نصب شد (هر ساعت گیت‌هاب را بررسی می‌کند).'
  'hourly update task removed.'       = 'زمان‌بند بروزرسانی ساعتی حذف شد.'
  'GitHub could not be checked - the versions above may be old.' = 'گیت‌هاب بررسی نشد — نسخه‌های بالا ممکن است قدیمی باشند.'
  'Mapsim updates'                    = 'بروزرسانی‌های Mapsim'
  'applies to: the dashboard, the Agent, the Expert Advisor and the menu itself' = 'شمول: داشبورد، Agent، اکسپرت ادوایزر و خودِ منو'
  'hourly background check: installed' = 'بررسی پس‌زمینهٔ ساعتی: نصب است'
  'hourly background check: not installed' = 'بررسی پس‌زمینهٔ ساعتی: نصب نیست'
  '2) auto   - install a new version automatically, at menu start and every hour' = '۲) خودکار — نسخهٔ جدید را خودکار نصب کن، هم در شروع منو و هم هر ساعت'

  # --- prompts ------------------------------------------------------------
  'Enter Number Of List'              = 'شماره گزینه را وارد کنید'
  'choose 1-7'                        = 'یک شماره از ۱ تا ۷ وارد کنید'
  'choose 1-4 (0 = back)'             = 'یک شماره از ۱ تا ۴ وارد کنید (۰ = بازگشت)'
  'choose 1 or 2'                     = '۱ یا ۲ را وارد کنید'
  'port'                              = 'پورت'
  'choose another port'               = 'پورت دیگری وارد کنید'
  'Press Enter to continue'           = 'برای ادامه کلید Enter را بزنید'
  'Press Enter to open the menu'      = 'برای باز شدن منو کلید Enter را بزنید'

  # --- service menu -------------------------------------------------------
  'auto-start task'                   = 'اجرای خودکار'
  '1) Status / details'               = '۱) وضعیت / جزئیات'
  '2) Install and enable (start now and at every logon)' = '۲) نصب و فعال‌سازی (همین حالا و در هر ورود ویندوز اجرا شود)'
  '3) Start now'                      = '۳) اجرای همین حالا'
  '4) Stop now'                       = '۴) توقف همین حالا'
  '5) Restart now'                    = '۵) ری‌استارت همین حالا'
  '6) Enable at logon'                = '۶) فعال‌سازی در شروع ویندوز'
  '7) Disable at logon'               = '۷) غیرفعال‌سازی در شروع ویندوز'
  '0) Back to the main menu'          = '۰) بازگشت به منوی اصلی'
  'auto-start task:'                  = 'اجرای خودکار:'
  'task installed and enabled: the dashboard starts now and at every logon.' = 'اجرای خودکار نصب و فعال شد: داشبورد همین حالا و در هر ورود ویندوز اجرا می‌شود.'
  'the task was not installed.'       = 'اجرای خودکار نصب نشد.'
  'not installed yet - use menu 4.'   = 'هنوز نصب نشده — از گزینه ۴ استفاده کنید.'

  # --- update policy ------------------------------------------------------
  'dashboard updates'                 = 'بروزرسانی داشبورد'
  '1) notify - check when the menu starts and tell me (default)' = '۱) اطلاع‌دهی — هنگام باز شدن منو بررسی شود و نتیجه اعلام شود (پیش‌فرض)'
  '2) auto   - install a new version automatically when the menu starts' = '۲) خودکار — نسخه جدید هنگام باز شدن منو نصب شود'
  '4) check now'                      = '۴) بررسی فوری'
  'policy: notify.'                   = 'روش بروزرسانی: اطلاع‌دهی.'
  'policy: auto - a new release installs at menu start.' = 'روش بروزرسانی: خودکار — نسخه جدید هنگام باز شدن منو نصب می‌شود.'
  'policy: off.'                      = 'روش بروزرسانی: خاموش.'
  'could not reach GitHub (offline or rate limited).' = 'به GitHub دسترسی نبود (اینترنت قطع است یا درخواست‌ها زیاد بوده).'
  'please choose 1-4.'                = 'یک شماره از ۱ تا ۴ وارد کنید.'
  'please choose 1-7.'                = 'یک شماره از ۱ تا ۷ وارد کنید.'

  # --- access and status messages -----------------------------------------
  'how should the dashboard be reachable?' = 'داشبورد از کجا در دسترس باشد؟'
  '1) local only   (this computer, http://127.0.0.1)' = '۱) فقط این رایانه (http://127.0.0.1)'
  '2) internet     (any device + this computer, one ready link)' = '۲) اینترنت (هر دستگاه + این رایانه، یک لینک آماده)'
  'the dashboard is not installed yet - use menu 4.' = 'داشبورد هنوز نصب نشده — از گزینه ۴ استفاده کنید.'
  'the auto-start task is not installed - choose 2 first.' = 'اجرای خودکار نصب نشده — ابتدا گزینه ۲ را انتخاب کنید.'
  'start requested.'                  = 'درخواست اجرا ثبت شد.'
  'restart requested.'                = 'درخواست ری‌استارت ثبت شد.'
  'task stopped. It starts again at the next logon while it is enabled.' = 'اجرای خودکار متوقف شد. تا وقتی فعال باشد، در ورود بعدی ویندوز دوباره اجرا می‌شود.'
  'enabled: the dashboard starts automatically at the next logon.' = 'فعال شد: داشبورد در ورود بعدی ویندوز خودکار اجرا می‌شود.'
  'installed : yes'                   = 'نصب‌شده: بله'
  'enabled (starts at the next logon)' = 'فعال (در ورود بعدی ویندوز اجرا می‌شود)'
  'no (choose 6 to enable it)'        = 'خیر (برای فعال‌سازی گزینه ۶ را بزنید)'
  'installed : no (choose 2 to install it)' = 'نصب‌شده: خیر (برای نصب گزینه ۲ را بزنید)'
  'dashboard : not running'           = 'داشبورد: اجرا نشده'
  'dashboard is up to date'            = 'داشبورد بروز است'

  # --- language ----------------------------------------------------------
  'Language'                          = 'زبان'
  'Persian'                           = 'فارسی'
  'English'                           = 'انگلیسی'
  'Dashboard control center'          = 'مرکز کنترل داشبورد'
  'please choose 1-14 or L.'          = 'یک شماره از ۱ تا ۱۴ یا L را وارد کنید.'
  'bye.'                              = 'خداحافظ.'

  # --- window host --------------------------------------------------------
  'note: the Persian window could not be opened; the menu continues in this console.' = 'توجه: پنجره فارسی باز نشد؛ منو در همین پنجره متنی ادامه پیدا می‌کند.'
  'note: Persian needs the window; press L and choose English for the console.' = 'توجه: فارسی به پنجره نیاز دارد؛ کلید L را بزنید و انگلیسی را برای همین پنجره متنی انتخاب کنید.'

  # --- license -----------------------------------------------------------
  # One serial, two programs: the dashboard login is derived from the Expert
  # licence, so the customer never buys or types a second one.
  'the dashboard is restarting ...' = 'داشبورد دوباره اجرا می‌شود ...'
  'activate your serial in menu 12 (item 1), then start the dashboard again.' = 'سریال خود را در منوی ۱۲ (مورد ۱) فعال کنید، سپس داشبورد را دوباره اجرا کنید.'
  'back.'                             = 'بازگشت.'
  'cancelled.'                        = 'لغو شد.'
  'cancelled - the running dashboard was not changed.' = 'لغو شد — داشبورد در حال اجرا تغییر نکرد.'
  'the license check failed:'         = 'بررسی لایسنس انجام نشد:'
  'the dashboard was not started. Fix the licence from the License menu (menu 12).' = 'داشبورد اجرا نشد. لایسنس را از منوی License (گزینه ۱۲) اصلاح کنید.'
  'the installed dashboard build does not support the license yet.' = 'نسخه نصب‌شده داشبورد هنوز از لایسنس پشتیبانی نمی‌کند.'
  'update it from menu 4 (Install / update dashboard).' = 'آن را از گزینه ۴ (نصب / بروزرسانی داشبورد) بروزرسانی کنید.'
  'no (choose 2 to install it)'       = 'خیر (برای نصب گزینه ۲ را بزنید)'

  # --- licence agent (the Expert's serial) ---------------------------------
  # One menu for the whole product: the Agent used to have its own window.
  'Expert licence'                    = 'لایسنس اکسپرت'
  'not activated'                     = 'فعال نشده'
  'not readable - the Agent is missing' = 'خوانده نشد — Agent موجود نیست'
  'the licence Agent script was downloaded.' = 'اسکریپت Agent لایسنس دانلود شد.'
  'hint: check the internet, then try again; the dashboard is not affected.' = 'راهنما: اینترنت را بررسی کنید و دوباره تلاش کنید؛ به داشبورد دست زده نشد.'
  'the licence Agent is not installed yet.' = 'Agent لایسنس هنوز نصب نشده است.'
  # The standalone build removed the Python requirement, so the old "install
  # Python 3 or copy the exe by hand" hint is gone with the code that printed it.
  'error: only the Agent script is installed and this Windows has no Python 3.' = 'خطا: فقط اسکریپت Agent نصب شده و این ویندوز Python 3 ندارد.'
  'the Agent script is used instead - it needs Python 3 on this machine.' = 'اسکریپت Agent استفاده می‌شود — این راه به Python 3 روی این سیستم نیاز دارد.'
  'the standalone Agent needs no Python - run the licence install again once GitHub is reachable.' = 'Agent مستقل به Python نیاز ندارد — پس از دسترسی به GitHub دوباره نصب لایسنس را اجرا کنید.'
  'the licence Agent is not available - automatic refresh was not installed.' = 'Agent لایسنس در دسترس نیست — به‌روزرسانی خودکار نصب نشد.'
  'Agent renewal action is configured; the schedule state is unchanged.' = 'فرمان تمدید Agent تنظیم شده است؛ وضعیت زمان‌بند تغییر نکرده است.'
  'the EA reads the licence from <MQL5>\Files\MapsimLive.' = 'اکسپرت لایسنس را از <MQL5>\Files\MapsimLive می‌خواند.'
  'MQL5 folder (empty = find it automatically)' = 'مسیر پوشه MQL5 (خالی = جستجوی خودکار)'
  'continue with the activation anyway? (y/n)' = 'بدون آن هم فعال‌سازی ادامه یابد؟ (y/N)'
  'licence serial (MAPSIM-XXXX-XXXX-XXXX-XXXX)' = 'سریال لایسنس (MAPSIM-XXXX-XXXX-XXXX-XXXX)'
  'this serial was already used - ask support to move it to this machine.' = 'این سریال قبلاً استفاده شده — برای انتقال به این دستگاه با پشتیبانی تماس بگیرید.'
  'the licence server could not be reached - check the internet and try again.' = 'به سرور لایسنس دسترسی نبود — اینترنت را بررسی و دوباره تلاش کنید.'
  'this licence belongs to another machine - ask support to move it.' = 'این لایسنس برای دستگاه دیگری است — برای انتقال با پشتیبانی تماس بگیرید.'
  'the licence was refreshed.'         = 'لایسنس به‌روز شد.'
  'the licence server could not be reached - check the internet.' = 'به سرور لایسنس دسترسی نبود — اینترنت را بررسی کنید.'
  'automatic licence refresh removed.' = 'به‌روزرسانی خودکار لایسنس حذف شد.'
  'automatic licence refresh enabled (every hour).' = 'به‌روزرسانی خودکار لایسنس فعال شد (هر ساعت).'
  'the scheduled refresh could not be created.' = 'به‌روزرسانی زمان‌بندی‌شده ساخته نشد.'
  # --- the install the shop's launcher runs --------------------------------
  'this machine has no licence yet - paste the serial the shop sent you.' = 'این سیستم هنوز لایسنس ندارد — سریالی را که فروشگاه فرستاده جای‌گذاری کنید.'
  'a licence is already stored on this machine - nothing is asked for it again.' = 'لایسنس روی این سیستم ذخیره است — دوباره چیزی پرسیده نمی‌شود.'
  'the licence Agent could not be installed - the Expert cannot be activated yet.' = 'Agent لایسنس نصب نشد — هنوز نمی‌توان اکسپرت را فعال کرد.'
  'the dashboard, the licence and the Expert are installed on this machine.' = 'داشبورد، لایسنس و اکسپرت روی این سیستم نصب هستند.'
  'installation state'                 = 'وضعیت نصب'
  'licence Agent'                      = 'Agent لایسنس'
  'in grace - refresh it (item 4)'      = 'در دوره مهلت — به‌روزرسانی کنید (گزینه ۴)'
  'the licence FILE on this machine is damaged or stale - the licence itself is still active on the website. Refresh it (item 4) to rebuild the local file; this is not a server lock and needs no support' = 'فایل لایسنس روی این دستگاه آسیب‌دیده یا کهنه است — خودِ لایسنس همچنان در سایت فعال است. با گزینه ۴ (به‌روزرسانی) فایل محلی بازسازی می‌شود؛ این قفلِ سرور نیست و به پشتیبانی نیازی ندارد'
  'this computer names a different device than the licence holds - refresh (item 4) or reactivate (item 1) first, it is usually only the local file. If it keeps saying another machine, the seat was left on an old identity by an earlier build: rebind this computer on your account page (the licence is yours), entering the device id shown by item 6' = 'این رایانه دستگاهی غیر از دستگاهِ ثبت‌شدهٔ لایسنس را نام می‌برد — نخست با گزینه ۴ (به‌روزرسانی) یا گزینه ۱ (فعال‌سازی دوباره) تلاش کنید، معمولاً فقط فایل محلی است. اگر باز گفت دستگاه دیگری است، یعنی شناسهٔ این دستگاه در نسخه‌های قبلی عوض شده: لایسنس را از صفحهٔ کاربری خود به این رایانه منتقل (rebind) کنید و شناسهٔ دستگاه را از گزینه ۶ بردارید'
  'no serial is stored here - the licence was removed on this machine.' = 'سریالی اینجا ذخیره نشده — لایسنس از روی این دستگاه حذف شده است.'
  'activate it again (item 1) with the serial you bought; the device is already registered, so it reuses it.' = 'با همان سریالی که خریده‌اید دوباره فعالش کنید (گزینه ۱)؛ دستگاه از پیش ثبت شده، پس همان را به کار می‌گیرد.'
  'this serial has already been consumed - use the licence you own, or contact support.' = 'این سریال پیش‌تر مصرف شده — از لایسنس خود استفاده کنید یا با پشتیبانی تماس بگیرید.'
  'this machine was refused by the licence server - send the device identity (item 6) to support.' = 'سرور لایسنس این دستگاه را رد کرد — شناسه دستگاه (گزینه ۶) را برای پشتیبانی بفرستید.'
  'this computer''s clock is behind the last licence check - turn on set-time-automatically in Windows, sync the clock, then refresh (item 4). Nothing on the server is locked' = 'ساعت این رایانه از آخرین بررسی لایسنس عقب‌تر است — تنظیم ساعت خودکار ویندوز را روشن کنید، ساعت را هم‌گام کنید و سپس به‌روزرسانی (گزینه ۴) را بزنید. هیچ‌چیز روی سرور قفل نشده است'
  'the licence server closed this serial (revoked, suspended or banned) - only support can open it again; send the device identity from item 6' = 'سرور لایسنس این سریال را بسته (باطل، معلق یا بن) — تنها پشتیبانی می‌تواند بازش کند؛ شناسهٔ دستگاه را از گزینه ۶ بفرستید'
  # 1.8.0: the two halves of one licence disagreeing. A customer who is told the
  # licence is locked while his own account page says active needs to know which of
  # the two programs is the old one, in his own language.
  'the licence agent on this computer accepts this licence but the installed dashboard refuses it.' = 'ایجنتِ لایسنس روی این رایانه این لایسنس را می‌پذیرد، اما داشبوردِ نصب‌شده آن را رد می‌کند.'
  'the dashboard judges the licence with the copy of the agent frozen inside its own build, so a build older than the files on this machine cannot read what a newer one sealed. Update it from the main menu (item 4) and start the dashboard again - nothing on the licence server is locked.' = 'داشبورد لایسنس را با نسخه‌ای از ایجنت که داخل بستهٔ خودش منجمد شده می‌سنجد، پس نسخه‌ای که از فایل‌های این رایانه کهنه‌تر است نمی‌تواند آنچه نسخهٔ تازه‌تر مهر کرده بخواند. از منوی اصلی (گزینه ۴) به‌روزرسانی‌اش کنید و دوباره داشبورد را اجرا کنید — هیچ‌چیز روی سرور لایسنس قفل نشده است.'
  'this build refuses a licence the agent accepts - update it (main menu item 4)' = 'این نسخهٔ داشبورد لایسنسی را که ایجنت می‌پذیرد رد می‌کند — به‌روزرسانی‌اش کنید (گزینه ۴ منوی اصلی)'
  'the device key on this computer was sealed by another licence agent build - update the dashboard (main menu item 4), then refresh the licence here (item 4). The serial is active on your account page and nothing is locked' = 'کلید دستگاهِ این رایانه را نسخهٔ دیگری از ایجنت لایسنس مهر کرده است — نخست داشبورد را به‌روز کنید (گزینه ۴ منوی اصلی)، سپس لایسنس را همین‌جا به‌روزرسانی کنید (گزینه ۴). سریال شما در صفحهٔ حسابتان فعال است و هیچ‌چیز قفل نشده است'
  'no licence on this machine'          = 'لایسنسی روی این سیستم نیست'
  'no MetaTrader folder registered'     = 'هیچ پوشه‌ی متاتریدر ثبت نشده'
  'every hour - runs through Python'    = 'هر ساعت — با Python اجرا می‌شود'
  'every hour'                          = 'هر ساعت'
  'standalone Agent'                    = 'Agent مستقل'
  'terminal folder'                     = 'پوشه‌ی ترمینال'
  'refresh task'                        = 'وظیفه‌ی به‌روزرسانی'
  'this machine has no licence to remove.' = 'لایسنسی برای حذف روی این دستگاه نیست.'
  'remove the licence from this machine? the Expert stops trading and the dashboard closes with it (y/n)' = 'لایسنس از این دستگاه حذف شود؟ اکسپرت معامله نمی‌کند و داشبورد هم با آن بسته می‌شود (y/N)'
  'the licence was removed from this machine.' = 'لایسنس از این دستگاه حذف شد.'
  'this computer keeps its identity, so no rebind is spent.' = 'این رایانه شناسه خود را نگه می‌دارد، بنابراین سهمیه تغییر دستگاه مصرف نمی‌شود.'
  # A verdict is a word, never a sentence: it is printed inside a line.
  'ACTIVE'                            = 'فعال'
  'GRACE'                             = 'دورهٔ ارفاق'
  'NO_LEASE'                          = 'بدون لایسنس'
  'assist'                            = 'دستیار'
  'full'                              = 'کامل'

  # --- start / stop / status lines ---------------------------------------
  'note: the auto-start task was stopped for this manual start (it starts again at the next logon).' = 'توجه: برای این اجرای دستی، اجرای خودکار موقتاً متوقف شد (در ورود بعدی ویندوز دوباره اجرا می‌شود).'
  'note: the auto-start task is installed and will start the dashboard again at the next logon (menu 6 removes it).' = 'توجه: اجرای خودکار نصب است و در ورود بعدی ویندوز داشبورد را دوباره اجرا می‌کند (گزینه ۶ آن را حذف می‌کند).'
  'dashboard is up:'                  = 'داشبورد اجرا شد:'
  'auto-start task stopped (it starts again at the next logon; menu 6 removes it).' = 'اجرای خودکار متوقف شد (در ورود بعدی ویندوز دوباره اجرا می‌شود؛ گزینه ۶ آن را حذف می‌کند).'
  'the dashboard is not running.'     = 'داشبورد اجرا نشده است.'
  'the dashboard was not restarted.'  = 'داشبورد ری‌استارت نشد.'
  'disabled: it will not start automatically any more. The running dashboard keeps running until you stop it (4).' = 'غیرفعال شد: دیگر خودکار اجرا نمی‌شود. داشبوردِ در حال اجرا تا وقتی خودتان متوقفش نکنید (گزینه ۴) اجرا می‌ماند.'
  'busy (another program)'            = 'در استفاده برنامه دیگر'

  # --- disk ---------------------------------------------------------------
  'disk space:'                       = 'فضای دیسک:'
  'dashboard folders:'                = 'پوشه‌های داشبورد:'
  'logs are trimmed automatically above 256 KB (the newest lines are kept).' = 'لاگ‌ها بالای ۲۵۶ کیلوبایت خودکار کوتاه می‌شوند (جدیدترین خطوط می‌مانند).'
  'trimmed automatically above 256 KB' = 'بالای ۲۵۶ کیلوبایت خودکار کوتاه می‌شود'
  'hint: free up space by removing old dashboard logs or an unused MT5 copy.' = 'راهنما: با حذف لاگ‌های قدیمی داشبورد یا یک نسخه بلااستفاده MT5 فضا آزاد کنید.'

  # --- main menu actions --------------------------------------------------
  'no service is installed.'          = 'اجرای خودکار نصب نشده است.'
  'remove the auto-start service? (y/n)' = 'اجرای خودکار حذف شود؟ (y/N)'
  'service removed (the app itself stays installed).' = 'اجرای خودکار حذف شد (خود برنامه نصب‌شده می‌ماند).'
  'local only: the dashboard opens on this computer without a login (the licence is still checked).' = 'فقط محلی: داشبورد روی این رایانه بدون پرسیدن ورود باز می‌شود (لایسنس همچنان بررسی می‌شود).'
  'internet: one ready link opens the dashboard on any device (no username, no password).' = 'اینترنت: یک لینک آماده داشبورد را روی هر دستگاه باز می‌کند (بدون نام کاربری و رمز).'
  '1) local only'                     = '۱) فقط این رایانه'
  '2) internet (any device on your network / the internet)' = '۲) اینترنت (هر دستگاه در شبکه یا اینترنت)'
  'saved: internet access on 0.0.0.0.' = 'ذخیره شد: دسترسی اینترنت روی 0.0.0.0.'
  'saved: local only.'                = 'ذخیره شد: فقط این رایانه.'
  'restart the dashboard now? (y/n)'  = 'داشبورد همین حالا ری‌استارت شود؟ (y/N)'
  'stop it and restart with the new settings? (y/n)' = 'متوقف شود و با تنظیمات جدید اجرا شود؟ (y/N)'
  'error: could not reach GitHub to find the latest Expert version.' = 'خطا: برای یافتن آخرین نسخه اکسپرت به GitHub دسترسی نبود.'

  # --- expert advisor -----------------------------------------------------
  'error: could not determine the latest Expert version - check your internet connection.' = 'خطا: آخرین نسخه اکسپرت مشخص نشد — اتصال اینترنت را بررسی کنید.'
  'error: no MetaTrader 5 data folder (MQL5) was found.' = 'خطا: پوشه داده MetaTrader 5 (MQL5) پیدا نشد.'
  'hint: install MT5, run it once (File -> Open Data Folder), then retry.' = 'راهنما: MT5 را نصب و یک بار اجرا کنید (منوی File ← Open Data Folder) و دوباره تلاش کنید.'
  'MQL5 folders found:'               = 'پوشه‌های MQL5 پیدا شده:'
  'next steps in MetaTrader 5:'       = 'مراحل بعدی در MetaTrader 5:'
  '1) restart MetaTrader 5'           = '۱) MetaTrader 5 را ری‌استارت کنید'
  '2) allow DLL imports in the EA options' = '۲) در تنظیمات اکسپرت اجازه وارد کردن DLL را بدهید'
  '3) attach the Mapsim Assistance Bot Expert to your chart' = '۳) اکسپرت Mapsim Assistance Bot را روی چارت خود بیندازید'
  '4) activate your serial in the License menu (item 4)' = '۴) سریال خود را در منوی License فعال کنید (مورد ۴)'
  '5) the same serial opens the dashboard (main menu - 2)' = '۵) همان سریال داشبورد را نیز باز می‌کند (منوی اصلی — گزینه ۲)'
  'Expert Advisor: not installed through Mapsim_BOT' = 'اکسپرت: از طریق Mapsim_BOT نصب نشده'
  '(could not check - no internet?)'  = '(بررسی نشد — اینترنت قطع است؟)'
  'a newer version is available - install it now? (y/n)' = 'نسخه جدیدتری موجود است — همین حالا نصب شود؟ (y/N)'

  # --- uninstall / bootstrap ---------------------------------------------
  'Mapsim Live Dashboard removed completely (MT5 and the EA were not touched).' = 'Mapsim Live Dashboard کامل حذف شد (به MT5 و اکسپرت دست زده نشد).'
  'public access: reachable from other devices on 0.0.0.0.' = 'دسترسی عمومی: از دستگاه‌های دیگر روی 0.0.0.0 در دسترس است.'
  'service removed.'                  = 'اجرای خودکار حذف شد.'
  'note: the dashboard needs a valid Mapsim license before it runs.' = 'توجه: داشبورد پیش از اجرا به لایسنس معتبر Mapsim نیاز دارد.'
  'open Mapsim_BOT and choose 12 (License).' = 'Mapsim_BOT را باز کنید و گزینه ۱۲ (لایسنس) را انتخاب کنید.'
  'the dashboard was not started: a valid Mapsim license is required.' = 'داشبورد اجرا نشد: لایسنس معتبر Mapsim لازم است.'
  'auto-start task started again with the new version.' = 'اجرای خودکار با نسخه جدید دوباره اجرا شد.'
  'stopping the manually started dashboard - the task will run it.' = 'داشبوردی که دستی اجرا شده بود متوقف می‌شود — اجرای خودکار آن را اجرا می‌کند.'

  # --- licence screens (values, tags, rows) --------------------------------
  # The three verdict tags: the whole point is that these are the only words a
  # customer has to recognise to know whether something is fine.
  '[ OK ]'                            = '[ موفق ]'
  '[WARN]'                            = '[ هشدار ]'
  '[FAIL]'                            = '[ خطا ]'
  '[INFO]'                            = '[ اطلاع ]'
  'Licence'                           = 'لایسنس'
  'Valid to'                          = 'معتبر تا'
  'Terminal'                          = 'متاتریدر'
  'Refresh'                           = 'بروزرسانی'
  'Next step'                         = 'قدم بعدی'
  'Result'                            = 'نتیجه'
  'Product'                           = 'محصول'
  'Grace to'                          = 'مهلت تا'
  'Lease'                             = 'مهلت تمدید'
  'Rights'                            = 'دسترسی‌ها'
  'Agent'                             = 'ایجنت'
  'Device'                            = 'دستگاه'
  'Note'                              = 'یادداشت'
  'Password'                          = 'رمز عبور'
  'Account'                           = 'حساب'
  'Files'                             = 'فایل‌ها'
  'Expert licence - the serial from the shop' = 'لایسنس اکسپرت — همان سریالی که از فروشگاه خریدید'
  'Support'                           = 'پشتیبانی'
  'Activate the Expert with a serial' = 'فعال‌سازی اکسپرت با سریال'
  'Show the Expert licence in detail' = 'نمایش جزئیات لایسنس اکسپرت'
  'Register the MetaTrader folder (MQL5)' = 'ثبت پوشه متاتریدر (MQL5)'
  'Refresh the Expert licence now'   = 'به‌روزرسانی فوری لایسنس اکسپرت'
  'Verify the licence locally (no internet)' = 'بررسی لایسنس به‌صورت محلی (بدون اینترنت)'
  'Device identity (send this to support)' = 'شناسه دستگاه (برای ارسال به پشتیبانی)'
  'Automatic refresh on / off'      = 'روشن/خاموش کردن بروزرسانی خودکار'
  'Remove the licence from this machine' = 'حذف لایسنس از این رایانه'
  'Back to the main menu'           = 'بازگشت به منوی اصلی'

  # --- licence verdicts and one-line results --------------------------------
  'not registered - the Expert cannot read the licence' = 'ثبت نشده — اکسپرت لایسنس را نمی‌بیند'
  'hourly task installed'           = 'زمان‌بند ساعتی نصب است'
  'not scheduled - item 7 turns it on' = 'زمان‌بند نصب نیست — گزینه ۷ آن را روشن می‌کند'
  'not in this lease yet - refresh the licence (item 4)' = 'در این نسخه از لایسنس نیست — آن را به‌روزرسانی کنید (گزینه ۴)'
  'nothing to do - the Expert and the dashboard are ready' = 'کاری لازم نیست — اکسپرت و داشبورد آماده‌اند'
  'activate the Expert first - item 1 asks for the serial' = 'ابتدا اکسپرت را فعال کنید — گزینه ۱ سریال را می‌پرسد'
  'the licence has expired - it still works for a few days, renew it now' = 'لایسنس منقضی شده — چند روز مهلت دارد، همین حالا تمدید کنید'
  'the licence is not active - refresh it (item 4), then contact support if it stays red' = 'لایسنس فعال نیست — گزینه ۴ را بزنید و اگر قرمز ماند با پشتیبانی تماس بگیرید'
  'register the MetaTrader folder (item 3) or the Expert reads no licence' = 'پوشه متاتریدر را ثبت کنید (گزینه ۳) وگرنه اکسپرت لایسنس نمی‌بیند'
  'install or update it from the main menu, item 4.' = 'آن را از منوی اصلی، گزینه ۴ نصب یا به‌روزرسانی کنید.'
  'no licence on this machine yet - item 4 activates one.' = 'هنوز لایسنسی روی این رایانه نیست — گزینه ۴ آن را فعال می‌کند.'
  'the serial from the shop is the only thing you need.' = 'تنها چیزی که لازم دارید همان سریال فروشگاه است.'
  'the MetaTrader folder is registered - the Expert can read the licence now.' = 'پوشه متاتریدر ثبت شد — اکسپرت اکنون لایسنس را می‌بیند.'
  'the MetaTrader folder was not registered - the Expert reads no licence without it.' = 'پوشه متاتریدر ثبت نشد — بدون آن اکسپرت لایسنس نمی‌بیند.'
  'item 6 asks again; the folder ends in \MQL5.' = 'گزینه ۶ دوباره می‌پرسد؛ نام پوشه با \MQL5 تمام می‌شود.'
  'registered now:' = 'ثبت‌شده در حال حاضر:'
  'MetaTrader 5 folders found on this computer:' = 'پوشه‌های متاتریدر ۵ پیدا شده روی این رایانه:'
  'example: C:\Users\<you>\AppData\Roaming\MetaQuotes\Terminal\<terminal-id>\MQL5' = 'نمونه: C:\Users\<you>\AppData\Roaming\MetaQuotes\Terminal\<terminal-id>\MQL5'
  'pick a number, or paste the folder (Enter = search again, 0 = back)' = 'یک شماره بزنید یا مسیر پوشه را بچسبانید (Enter = جستجوی دوباره، 0 = بازگشت)'
  'looking for the MetaTrader 5 folder ...' = 'در جستجوی پوشه متاتریدر ۵ ...'
  'reason:' = 'دلیل:'
  'that folder was not registered - name another one.' = 'آن پوشه ثبت نشد — مسیر دیگری را وارد کنید.'
  'if that is not your MetaTrader 5, choose this item again and name the folder yourself.' = 'اگر این متاتریدر ۵ شما نیست، همین گزینه را دوباره بزنید و مسیر را خودتان بنویسید.'
  'hint: open MetaTrader 5 once, then choose this item again and give the folder that contains MQL5.' = 'راهنما: متاتریدر ۵ را یک بار باز کنید، بعد همین گزینه را دوباره بزنید و پوشه‌ای را که MQL5 در آن است بدهید.'
  'step 1 of 2: tell the Agent where MetaTrader keeps its files.' = 'گام ۱ از ۲: محل فایل‌های متاتریدر را به ایجنت بگویید.'
  'step 2 of 2: paste the serial exactly as the shop sent it.' = 'گام ۲ از ۲: سریال را دقیقاً همان‌طور که فروشگاه فرستاده بچسبانید.'
  'no serial was entered - nothing was changed.' = 'سریالی وارد نشد — هیچ چیز تغییر نکرد.'
  'the serial was accepted by the licence server.' = 'سریال توسط سرور لایسنس پذیرفته شد.'
  'the licence is active but no MetaTrader folder receives it yet - register the folder (item 3).' = 'لایسنس فعال است ولی پوشه‌ی متاتریدر هنوز آن را نمی‌گیرد — ثبت پوشه (گزینه ۳).'
  'the licence could not be read back - open the licence detail (item 2).' = 'وضعیت لایسنس دوباره خوانده نشد — جزئیات لایسنس را باز کنید (گزینه ۲).'
  'that serial is not valid - check for a typo in what you pasted.' = 'این سریال معتبر نیست — با دقت بررسی کنید درست چسبانده اید.'
  'activation stopped on this machine - nothing was sent to the licence server.' = 'فعال‌سازی روی این رایانه متوقف شد — هیچ چیز به سرور لایسنس فرستاده نشد.'
  'the line above names the account and the reason; the account evidence (item 10) shows what this machine can read.' = 'خط بالا هم حساب را می‌گوید هم دلیلش را؛ شواهد حساب (گزینه ۱۰) نشان می‌دهد این رایانه اصلاً چه چیزی را می‌تواند بخواند.'
  'this licence is revoked or suspended - contact support.' = 'این لایسنس باطل یا معلق شده — با پشتیبانی تماس بگیرید.'
  'next, in MetaTrader 5:'         = 'مرحله بعد، در متاتریدر ۵:'
  '1  open the chart you trade on' = '۱  چارتی که می‌خواهید معامله کنید را باز کنید'
  '2  attach Mapsim_Assistance_Bot and allow DLL imports' = '۲  اکسپرت Mapsim_Assistance_Bot را روی چارت بیندازید و اجازه DLL بدهید'
  'the same serial opens the dashboard - start it from the main menu (2).' = 'همان سریال داشبورد را هم باز می‌کند — از منوی اصلی (گزینه ۲) اجرا کنید.'
  'the dashboard reads the same licence - nothing else to renew.' = 'داشبورد همان لایسنس را می‌خواند — چیز دیگری برای تمدید نیست.'
  'the Expert keeps working while the current lease lasts.' = 'تا پایان مهلت فعلی، اکسپرت به کار خود ادامه می‌دهد.'
  'the licence on this machine is valid - no internet needed.' = 'لایسنس روی این رایانه معتبر است — به اینترنت نیاز نیست.'
  'the licence on this machine is not valid - the reason is printed above.' = 'لایسنس روی این رایانه معتبر نیست — دلیل در بالای صفحه نوشته شده است.'
  'refresh it (item 4); if it stays red, send item 6 to support.' = 'گزینه ۴ را بزنید؛ اگر باز قرمز ماند گزینه ۶ را برای پشتیبانی بفرستید.'
  'cancelled - the licence was not touched.' = 'لغو شد — به لایسنس دست زده نشد.'
  'the serial is not lost: item 1 activates it again on this machine.' = 'سریال از بین نرفته: گزینه ۱ دوباره آن را روی این رایانه فعال می‌کند.'
  # --- 1.9.0: the account gate -------------------------------------------
  # Every sentence batch 1.9.0 added, in the same order the screens print them:
  # the two account rows first (a label is worth nothing if the value under it is
  # still English), then the six state notes, then the four refusal answers.
  # None of these lines may use the word "terminal" in English: the coverage
  # harness in Tools\test_menu_170.ps1 only audits dictionary lines that contain
  # build/Expert/CPU/instruction/terminal, and the menu's own vocabulary for the
  # program folder is "MetaTrader folder".
  'Licence account' = 'حسابِ لایسنس'
  'Detected account' = 'حسابِ تشخیص‌داده‌شده'
  'Broker' = 'کارگزاری'
  'Evidence age' = 'قدمِ شواهد'
  'Account rule' = 'قاعدهٔ حساب'
  'Licences here' = 'لایسنس‌های این رایانه'
  'Last refusal' = 'آخرین رد شدن'
  'Refusal note' = 'یادداشتِ رد شدن'
  'not bound yet - this licence names no trading account' = 'هنوز بست نشده — هیچ حساب معاملاتی برای این لایسنس ثبت نشده است'
  'this lease carries the account binding' = 'این مهلت، بستِ حساب را روی خودش دارد'
  'the server says this licence is exempt' = 'سرور می‌گوید این لایسنس از این قاعده مستثنا است'
  'the EA reported this account while it was fresh' = 'اکسپرتِ روی این رایانه این حساب را در بازهٔ تازگی گزارش کرده است'
  'the EA here has not reported it recently enough' = 'اکسپرتِ این رایانه این حساب را بیشتر از بازهٔ تازگی گزارش نکرده است'
  'no registered folder has written an account file yet' = 'هیچ پوشهٔ ثبت‌شدهٔ متاتریدر هنوز فایل حساب ننوشته است'
  'two folders disagree, so neither one is safe to pick' = 'دو پوشهٔ متاتریدر در حساب اختلاف دارند، پس هیچ‌کدام با اطمینان قابل انتخاب نیست'
  'the folder named here reports no trading account' = 'پوشه‌ای که اینجا نام برده شده هیچ حساب معاملاتی گزارش نمی‌کند'
  'the account evidence here could not be read' = 'شواهد حساب روی این رایانه خوانده نشد'
  'Show the trading account this machine sees (offline)' = 'نمایش حساب معاملاتی‌ای که این رایانه می‌بیند (آفلاین)'
  'the licence Agent could not read this machine.' = 'ایجنتِ لایسنس نتوانست این رایانه را بخواند.'
  'the folders this machine can read an account from:' = 'پوشه‌هایی که این رایانه می‌تواند از آن‌ها حساب بخواند:'
  'if two lines disagree, register the folder you trade on (item 3) and pick it here (item 10).' = 'اگر دو خط با هم اختلاف دارند، پوشه‌ای را که روی آن معامله می‌کنید ثبت کنید (گزینه ۳) و همین‌جا (گزینه ۱۰) همان را انتخاب کنید.'
  'broker / server name as MetaTrader shows it (Enter = skip)' = 'نام کارگزاری / سرور همان‌طور که متاتریدر نشان می‌دهد (Enter = رد شدن)'
  'this machine cannot tell which MetaTrader folder to read - name one, or type the account number itself.' = 'این رایانه نمی‌تواند بگوید کدام پوشهٔ متاتریدر را بخواند - یکی را نام ببرید، یا خودِ شمارهٔ حساب را بنویسید.'
  'folder number from the list above, or the account number (Enter = stop)' = 'شمارهٔ پوشه از فهرست بالا، یا شمارهٔ حساب (Enter = توقف)'
  'that number is not in the list - nothing was chosen.' = 'این شماره در فهرست نیست - چیزی انتخاب نشد.'
  'that is neither a folder number from the list nor an account number - nothing was chosen.' = 'این نه شمارهٔ پوشهٔ همان فهرست است و نه شمارهٔ حساب - چیزی انتخاب نشد.'
  'no account was detected on this machine - type the account number yourself? (y/n)' = 'هیچ حسابی روی این رایانه تشخیص داده نشد - شمارهٔ حساب را خودتان وارد کنید؟ (y/n)'
  'the licence is kept on this machine; the hourly check will activate it as soon as the account is registered.' = 'لایسنس روی این رایانه نگه داشته شده؛ بررسی ساعتی به‌محض ثبت شدن حساب، آن را فعال می‌کند.'
  'trading account number as MetaTrader shows it' = 'شمارهٔ حساب معاملاتی همان‌طور که متاتریدر نشان می‌دهد'
  'no number was typed - the licence server will answer for this machine.' = 'شماره‌ای وارد نشد - سرور لایسنس برای این رایانه پاسخ می‌دهد.'
  'the account number to use instead (Enter = stop, nothing is sent)' = 'شمارهٔ حسابی که به‌جای آن استفاده شود (Enter = توقف، چیزی فرستاده نمی‌شود)'
  'this licence has no trading account on record, so the server will not sign a lease that can open new trades.' = 'این لایسنس هیچ حساب معاملاتی ثبت‌شده‌ای ندارد، پس سرور مجوزی را که بتواند معاملهٔ جدید باز کند امضا نمی‌کند.'
  'register the account on your MAPSIM account page, then refresh it here (item 4) - the serial stays on this machine, you do not need it again.' = 'حساب را در صفحهٔ حساب MAPSIM خود ثبت کنید، بعد اینجا (گزینه ۴) تازه‌اش کنید - سریال روی این رایانه مانده و دوباره به آن نیاز ندارید.'
  'nothing was spent and nothing was locked: the licence itself is unchanged while it waits.' = 'هیچ چیزی خرج نشده و هیچ چیزی قفل نشده: خودِ لایسنس در زمان انتظار دست‌نخورده می‌ماند.'
  'the account this licence is bound to is not the one this MetaTrader is running on.' = 'حسابی که این لایسنس به آن بسته شده، همان حسابی نیست که این متاتریدر رویش اجرا شده است.'
  'check which folder you trade on (item 10); if you really moved to another account, change it yourself on your account page - one change per paid term.' = 'بررسی کنید روی کدام پوشه معامله می‌کنید (گزینه ۱۰)؛ اگر واقعاً به حساب دیگری رفته‌اید، خودتان در صفحهٔ حسابتان عوضش کنید - یک تغییر در هر دورهٔ پرداختی.'
  'this is not a device problem, so there is nothing for support to move. The current lease keeps working until its own expiry.' = 'این مشکلِ دستگاه نیست، پس چیزی برای انتقال به پشتیبانی وجود ندارد. مهلت فعلی تا انقضای خودش کار می‌کند.'
  'two MetaTrader folders on this machine report different accounts, so nothing could be chosen safely.' = 'دو پوشهٔ متاتریدر روی این رایانه حساب‌های متفاوتی گزارش می‌کنند، پس هیچ‌کدام با اطمینان قابل انتخاب نبود.'
  'register the folder you trade on (item 3), or run the account evidence (item 10) and pick one of them.' = 'پوشه‌ای را که روی آن معامله می‌کنید ثبت کنید (گزینه ۳)، یا شواهد حساب (گزینه ۱۰) را اجرا کنید و یکی را انتخاب کنید.'
  'this licence has no trading account on record - register it on your MAPSIM account page, then refresh (item 4); the serial stays on this machine and nothing was spent' = 'این لایسنس هیچ حساب معاملاتی ثبت‌شده‌ای ندارد - در صفحهٔ حساب MAPSIM ثبتش کنید، بعد تازه کنید (گزینه ۴)؛ سریال روی این رایانه می‌ماند و چیزی خرج نشده است'
  'the account this licence is bound to is not the one this MetaTrader runs on - check it (item 10) and change it yourself on your account page if you moved; this is not a device problem' = 'حسابِ بستِ این لایسنس همان حسابی نیست که متاتریدر رویش اجرا می‌شود - بررسی کنید (گزینه ۱۰) و اگر جابه‌جا شده‌اید خودتان در صفحهٔ حسابتان عوضش کنید؛ این مشکلِ دستگاه نیست'
  'two MetaTrader folders on this machine report different accounts - pick one (item 10) before activating, or the licence may bind to the wrong number' = 'دو پوشهٔ متاتریدر روی این رایانه حساب‌های متفاوتی گزارش می‌کنند - قبل از فعال‌سازی یکی را انتخاب کنید (گزینه ۱۰)، وگرنه لایسنس ممکن است به شمارهٔ اشتباه بسته شود'
  'nothing was sent to the licence server - the licence was not changed.' = 'هیچ چیز به سرور لایسنس فرستاده نشد - لایسنس تغییر نکرد.'
  'this machine now checks the licence every hour by itself.' = 'این رایانه حالا هر ساعت خودش لایسنس را بررسی می‌کند.'
  'automatic refresh is not installed on this machine - item 7 turns it on.' = 'تازه‌سازی خودکار روی این رایانه نصب نیست - گزینه ۷ روشنش می‌کند.'
  'nothing was lost: fix the account and refresh again (item 4) - the serial is not asked for a second time.' = 'چیزی از دست نرفته: حساب را درست کنید و دوباره تازه کنید (گزینه ۴) - سریال برای بار دوم خواسته نمی‌شود.'
  'the serials are not lost: they are the ones the shop sent you.' = 'سریال‌ها از بین نرفته‌اند: همان‌هایی که فروشگاه برایتان فرستاده است.'
  # --- 1.9.1 (B-130): the other half of code 14 ---------------------------
  # Exit 14 that came back from the licence server rather than stopping on this machine.
  'the licence server refused this request - no lease was written on this machine.' = 'سرور لایسنس این درخواست را رد کرد — هیچ مهلتی روی این رایانه نوشته نشد.'
  'the line above is the reason the licence server gave; nothing was written on this machine and the licence itself is unchanged.' = 'خط بالا دلیلی است که سرور لایسنس گفته؛ روی این رایانه چیزی نوشته نشده و خودِ لایسنس دست‌نخورده است.'

  # --- 1.5.0: one licence, no second credential ---------------------------
  'Show what the dashboard answers (licence check)' = 'نمایش پاسخ داشبورد (بررسی لایسنس)'
  'ready - the same licence opens the dashboard' = 'آماده — همان لایسنس داشبورد را باز می‌کند'
  'grace period - renew now, the dashboard stays open for now' = 'دوره ارفاق — همین حالا تمدید کنید؛ داشبورد فعلاً باز می‌ماند'
  'not activated - the dashboard shows a fix-it page' = 'فعال نشده — داشبورد صفحه رفع مشکل نشان می‌دهد'
  'not active - the dashboard shows a fix-it page' = 'فعال نیست — داشبورد صفحه رفع مشکل نشان می‌دهد'
  'open this link on any device - no username, no password (valid 12 hours).' = 'این لینک را روی هر دستگاه باز کنید — بدون نام کاربری و رمز (۱۲ ساعت معتبر).'
  'on a VPS use the public IP of the server if it differs from the address above.' = 'روی VPS اگر IP عمومی سرور با نشانی بالا فرق دارد، از همان IP عمومی استفاده کنید.'
  'not needed on this computer (the licence is checked backstage).' = 'روی این رایانه لازم نیست (لایسنس در بک‌صحنه بررسی می‌شود).'
  'local only - no sign-in on this computer' = 'فقط این رایانه — بدون ورود روی این رایانه'
  'internet - one ready link (menu 2 prints it)' = 'اینترنت — یک لینک آماده (گزینه ۲ آن را چاپ می‌کند)'
  'the installed build is too old - menu 4' = 'نسخه نصب‌شده خیلی قدیمی است — گزینه ۴'
  'start the dashboard from the menu (2) - it prints one ready link, no username or password.' = 'داشبورد را از منو (گزینه ۲) اجرا کنید — یک لینک آماده چاپ می‌کند، بدون نام کاربری و رمز.'
  'starting the dashboard ...' = 'در حال اجرای داشبورد ...'
  'please choose 0-10.' = 'یک شماره از ۰ تا ۱۰ وارد کنید.'
  'choose 2 or activate once - the menu downloads it automatically.' = 'گزینه ۲ را بزنید یا یک بار فعال‌سازی کنید — منو آن را خودکار دانلود می‌کند.'
  'this machine could not be identified - send the device identity (item 6) to support.' = 'این رایانه شناسایی نشد — شناسه دستگاه (گزینه ۶) را برای پشتیبانی بفرستید.'
  # --- 1.5.0 coverage top-up: every literal the body prints has a Persian ----
  'the dashboard update continues; run install.ps1 once to refresh the menu.' = 'بروزرسانی داشبورد ادامه دارد؛ یک‌بار install.ps1 را اجرا کنید تا منو تازه شود.'
  '3) off    - never check for a new dashboard (the menu still fixes itself)' = '۳) خاموش — هرگز داشبورد جدید بررسی نشود (منو خودش را درست می‌کند)'
  'checking GitHub ...' = 'در حال بررسی GitHub ...'
  'English is active.' = 'انگلیسی فعال است.'
  'error: Python 3 was not found, and no frozen Agent is installed.' = 'خطا: Python 3 پیدا نشد و نسخه بسته‌بندی‌شده Agent هم نصب نیست.'
  'error: the dashboard needs an active Expert licence - it was not started.' = 'خطا: داشبورد به لایسنس فعال اکسپرت نیاز دارد — اجرا نشد.'
  'note: the refresh task was created but its power flags were not cleared.' = 'توجه: وظیفه به‌روزرسانی ساخته شد ولی پرچم‌های برق آن پاک نشد.'
  'note: the refresh task was created but still stops on battery power.' = 'توجه: وظیفه به‌روزرسانی ساخته شد ولی هنوز روی باتری متوقف می‌شود.'
  'nothing was changed.' = 'هیچ چیز تغییر نکرد.'
  'replace it? (y/n)' = 'جایگزین شود؟ (y/n)'
  'starting the updated dashboard again ...' = 'در حال اجرای دوباره داشبوردِ بروزرسانی‌شده ...'
  'the installed copy keeps working.' = 'نسخه نصب‌شده به کار خود ادامه می‌دهد.'
  # 1.6.1: the Expert's instruction set. A file name cannot say what a CPU can run,
  # so these lines report what MetaTrader itself wrote in its log.
  'an instruction-set build is published too - the portable one was chosen.' = 'یک بیلد مخصوص مجموعه‌دستورات هم منتشر شده — نسخه قابل‌حمل انتخاب شد.'
  'the Expert is downloaded from the tag, not from the newest commit - ask the seller to publish a new tag.' = 'اکسپرت از تگ دانلود می‌شود، نه از تازه‌ترین کامیت — از فروشنده بخواهید تگ تازه‌ای منتشر کند.'
  'MetaTrader refused the installed Expert on this machine.' = 'متاتریدر اکسپرت نصب‌شده را روی این ماشین رد کرد.'
  'the published Expert must be compiled as X64 Regular to run on every 64-bit CPU.' = 'اکسپرت منتشرشده باید با X64 Regular کامپایل شود تا روی همهٔ پردازنده‌های ۶۴بیتی اجرا شود.'
  'an earlier Expert build was refused by this CPU - the log still shows that attempt.' = 'یک بیلد قبلیِ اکسپرت روی این پردازنده رد شده بود — لاگ هنوز آن تلاش را نشان می‌دهد.'
  'the terminal refused this Expert' = 'متاتریدر این اکسپرت را رد کرد'
  # 1.7.0: the build catalogue. One compiled Expert per CPU target, and the menu says
  # which one it chose and on what grounds, because "it picked avx2" is not an answer
  # a customer can check.
  'published Expert builds:' = 'بیلدهای منتشرشدهٔ اکسپرت:'
  'this version carries no build catalogue - the packaged Expert is installed as it is.' = 'این نسخه فهرست بیلد ندارد — اکسپرت بسته‌بندی‌شده همان‌طور که هست نصب می‌شود.'
  'the default build runs on every 64-bit CPU' = 'بیلد پیش‌فرض روی همهٔ پردازنده‌های ۶۴بیتی اجرا می‌شود'
  'this CPU reports no accelerated instruction set, so the portable build is the only one it can run' = 'این پردازنده هیچ مجموعه‌دستور شتاب‌دهنده‌ای را گزارش نمی‌کند، پس بیلد قابل‌حمل تنها بیلدی است که می‌تواند اجرا کند'
  'ARM64 emulation uses the portable build conservatively' = 'برای شبیه‌سازی ARM64، بیلد قابل‌حمل با احتیاط انتخاب می‌شود'
  'the portable build is missing; no accelerated build can substitute for it' = 'بیلد قابل‌حمل موجود نیست؛ هیچ بیلد شتاب‌یافته‌ای جایگزین آن نمی‌شود'
  'no published build has verified support on this machine' = 'پشتیبانی این دستگاه از هیچ بیلد منتشرشده‌ای تأیید نشده است'
  'the catalogue lists no published build' = 'فهرست بیلد، بیلد منتشرشده‌ای را نشان نمی‌دهد'
  'restart MetaTrader 5 and attach the Expert again.' = 'متاتریدر ۵ را دوباره باز کنید و اکسپرت را دوباره به چارت بیندازید.'
  'if MetaTrader still refuses this build, the portable one replaces it on the next run.' = 'اگر متاتریدر هنوز این بیلد را رد می‌کند، در اجرای بعدی نسخهٔ قابل‌حمل جایش می‌گیرد.'
  'CPU instruction-set detection unavailable; using the portable build' = 'تشخیص مجموعه‌دستور پردازنده در دسترس نیست؛ بیلد قابل‌حمل انتخاب می‌شود'
  'Mapsim_BOT -ExpertBuild best installs the best build with verified CPU support.' = 'با Mapsim_BOT -ExpertBuild best بهترین بیلدی که پشتیبانی پردازنده از آن تأیید شده نصب می‌شود.'
  # The verdict words the dashboard's own licence check prints (lease_gate).
  # message= lines: the same titles the dashboard notice page shows.
  # action= lines: the same next steps, word for word from lease_gate.
}

# Each rule matches the trimmed line and receives {0}, {1} ... for its groups.
# The groups are translated by the same lookup before the rule text is built,
# so "service    : installed, enabled, running" translates in one step and a new
# value word only needs a dictionary entry, never a new rule.
# Label rules come first, then the values they can contain.
$script:FaRules = @(
  # --- lines that look like a label but are not ---------------------------
  @{ p = '^version\s*:\s*(.+)  \(update (.+) available - menu 4\)$'; r = 'نسخه: {0}  (بروزرسانی {1} موجود است — گزینه ۴)' }
  @{ p = '^warning: this license expires in (\d+) day\(s\) - renew it soon\.$'; r = 'هشدار: این لایسنس تا {0} روز دیگر منقضی می‌شود — زودتر تمدید کنید.' }

  # --- label : value lines ------------------------------------------------
  @{ p = '^system\s*:\s*(.+)$'; r = 'سیستم: {0}' }
  @{ p = '^app\s*:\s*(.+)$'; r = 'برنامه: {0}' }
  @{ p = '^version\s*:\s*(.+)$'; r = 'نسخه: {0}' }
  @{ p = '^dashboard\s*:\s*(.+)$'; r = 'داشبورد: {0}' }
  @{ p = '^service\s*:\s*(.+)$'; r = 'اجرای خودکار: {0}' }
  @{ p = '^bind\s*:\s*(.+)$'; r = 'آدرس اتصال: {0}' }
  @{ p = '^license\s*:\s*(.+)$'; r = 'لایسنس: {0}' }
  @{ p = '^Expert licence\s*:\s*(.+)$'; r = 'لایسنس اکسپرت: {0}' }
  @{ p = '^expert\s*:\s*(.+)$'; r = 'اکسپرت: {0}' }
  @{ p = '^disk\s*:\s*(.+)$'; r = 'دیسک: {0}' }
  @{ p = '^firewall\s*:\s*(.+)$'; r = 'فایروال: {0}' }
  @{ p = '^port (\d+)\s*:\s*(.+)$'; r = 'پورت {0}: {1}' }
  @{ p = '^installed\s*:\s*(.+)$'; r = 'نصب‌شده: {0}' }
  @{ p = '^enabled\s*:\s*(.+)$'; r = 'فعال: {0}' }
  @{ p = '^running\s*:\s*(.+)$'; r = 'اجرا: {0}' }
  @{ p = '^url\s*:\s*(.+)$'; r = 'آدرس: {0}' }
  @{ p = '^logs\s*:\s*(.+)$'; r = 'لاگ‌ها: {0}' }
  @{ p = '^account\s*:\s*(.+)$'; r = 'حساب: {0}' }
  @{ p = '^expires\s*:\s*(.+) \((\d+) day\(s\) left\)$'; r = 'انقضا: {0} ({1} روز باقی‌مانده)' }
  @{ p = '^status\s*:\s*(.+) - (.+)$'; r = 'وضعیت: {0} — {1}' }
  @{ p = '^warning\s*:\s*(.+)$'; r = 'هشدار: {0}' }
  @{ p = '^installed version\s*:\s*(.+)$'; r = 'نسخه نصب‌شده: {0}' }
  @{ p = '^last updated\s*:\s*(.+)$'; r = 'آخرین بروزرسانی: {0}' }
  @{ p = '^latest version\s*:\s*(.+)$'; r = 'آخرین نسخه: {0}' }

  # --- values inside those lines -----------------------------------------
  # The only English a Persian customer could still meet in the licence flow is
  # this sentence, printed when a newer Agent replaces the installed one.
  @{ p = '^\(replaced (.+) with (.+)\)$'; r = '(نسخه {0} با {1} جایگزین شد)' }
  # The standalone Agent install puts a version and a file name into these lines,
  # so they belong to the rules and not to the literal table.
  @{ p = '^downloading the licence Agent (\S+) \((.+)\) \.\.\.$'; r = 'در حال دانلود Agent لایسنس {0} ({1}) ...' }
  @{ p = '^the licence Agent (\S+) is installed\.$'; r = 'Agent لایسنس نسخه {0} نصب شد.' }
  @{ p = '^\(replaced (\S+)\)$'; r = '(نسخه {0} جایگزین شد)' }
  @{ p = '^the licence Agent is in use - version (\S+) keeps running\.$'; r = 'Agent لایسنس در حال استفاده است — نسخه {0} به کار ادامه می‌دهد.' }
  @{ p = '^the licence is verified on this machine and (\d+) MetaTrader folder\(s\) receive it\.$'; r = 'لایسنس روی این سیستم تأیید شد و {0} پوشه‌ی متاتریدر آن را می‌گیرد.' }
  @{ p = '^the serial was accepted but the licence reads (\S+) - refresh it \(item 4\)\.$'; r = 'سریال پذیرفته شد ولی وضعیت لایسنس {0} است — به‌روزرسانی کنید (گزینه ۴).' }
  @{ p = '^the licence could not be refreshed \(code (\d+)\) - the current lease keeps working\.$'; r = 'لایسنس به‌روز نشد (کد {0}) — لایز فعلی همچنان کار می‌کند.' }
  @{ p = '^the refresh task starts a file that is no longer the Agent \((.+)\) - fixing it\.$'; r = 'وظیفه‌ی به‌روزرسانی فایلی را اجرا می‌کند که دیگر Agent نیست ({0}) — در حال اصلاح.' }
  @{ p = '^not complete yet: (.+) - open Mapsim_BOT and follow the lines above\.$'; r = 'نصب کامل نیست: {0} — Mapsim_BOT را باز کنید و خطوط بالا را دنبال کنید.' }
  @{ p = '^(\d+) folder\(s\) receive the licence$'; r = '{0} پوشه لایسنس را می‌گیرد' }
  @{ p = '^agent      : standalone build (.*)$'; r = 'Agent          : نسخه مستقل {0}' }
  @{ p = '^agent      : script (.*) - this needs Python 3$'; r = 'Agent          : اسکریپت {0} — به Python 3 نیاز دارد' }
  # Why the standalone route fell back to the script. The remaining reasons name a
  # file or a digest and stay English on purpose: a customer sends them to support.
  @{ p = '^no licence Agent release could be read from GitHub\.$'; r = 'هیچ انتشاری از Agent لایسنس از GitHub خوانده نشد.' }
  @{ p = '^no Agent build exists for a 32-bit Windows\.$'; r = 'برای ویندوز ۳۲ بیتی ساختی از Agent وجود ندارد.' }
  @{ p = '^the release has no unique windows-x64 build\.$'; r = 'این انتشار دقیقاً یک بیلد windows-x64 معتبر ندارد.' }
  @{ p = '^checksum mismatch for (.+)$'; r = 'هاش {0} با manifest مطابق نیست.' }
  @{ p = '^The (.+) build does not match its published size and digest\.$'; r = 'حجم و هاش بیلد {0} با اطلاعات انتشار مطابقت ندارد.' }
  @{ p = '^Agent update failed: (.+)$'; r = 'بروزرسانی Agent ناموفق بود: {0}' }
  @{ p = '^running \(pid (\d+)\)$'; r = 'در حال اجرا (شناسه {0})' }
  @{ p = '^pid (\d+), port (\d+)$'; r = 'شناسه {0}، پورت {1}' }
  @{ p = '^installed \((.+)\)$'; r = 'نصب‌شده ({0})' }
  @{ p = '^installed, (.+), (.+)$'; r = 'نصب‌شده، {0}، {1}' }
  # The Expert's licence line: a verdict, an optional product and the days left.
  @{ p = '^([A-Z_]+) \((assist|full)\), (\d+) day\(s\) left$'; r = '{0} ({1})، {2} روز باقی‌مانده' }
  @{ p = '^([A-Z_]+), (\d+) day\(s\) left$'; r = '{0}، {1} روز باقی‌مانده' }
  @{ p = '^(.+) \((.*)\) - dashboard will not start$'; r = '{0} ({1}) — داشبورد اجرا نمی‌شود' }
  @{ p = '^dashboard answering \(HTTP (\d+)\)$'; r = 'داشبورد پاسخ می‌دهد (HTTP {0})' }
  @{ p = '^inbound rule for port (\d+) added$'; r = 'قاعده ورودی فایروال برای پورت {0} اضافه شد' }
  @{ p = '^could not add a rule automatically - allow port (\d+) manually if needed$'; r = 'قاعده فایروال خودکار اضافه نشد — در صورت نیاز پورت {0} را دستی باز کنید' }

  # --- one-line messages --------------------------------------------------
  @{ p = '^internet \(0\.0\.0\.0\) - port (\d+)$'; r = 'اینترنت (0.0.0.0) — پورت {0}' }
  @{ p = '^local only - port (\d+)$'; r = 'فقط این رایانه — پورت {0}' }
  @{ p = '^current policy: (.+)$'; r = 'روش بروزرسانی فعلی: {0}' }
  @{ p = '^current bind: (.+)$'; r = 'آدرس اتصال فعلی: {0}' }
  @{ p = '^port (\d+) is busy\.$'; r = 'پورت {0} آزاد نیست.' }
  @{ p = '^port (\d+) is already used by another program\.$'; r = 'پورت {0} را برنامه دیگری استفاده می‌کند.' }
  @{ p = '^error: port (\d+) is already used by another program\.$'; r = 'خطا: پورت {0} را برنامه دیگری استفاده می‌کند.' }
  @{ p = '^note: port (\d+) is busy, using (\d+)\.$'; r = 'توجه: پورت {0} آزاد نبود، از پورت {1} استفاده می‌شود.' }
  @{ p = '^dashboard is up: (.+)$'; r = 'داشبورد اجرا شد: {0}' }
  @{ p = '^it did not answer on port (\d+) - see status \(1\)\.$'; r = 'روی پورت {0} پاسخ نداد — وضعیت (گزینه ۱) را ببینید.' }
  @{ p = '^error: the dashboard did not answer on port (\d+)\.$'; r = 'خطا: داشبورد روی پورت {0} پاسخ نداد.' }
  @{ p = '^the dashboard is already running \(pid (\d+), port (\d+), bind (.+)\)\.$'; r = 'داشبورد از قبل در حال اجراست (شناسه {0}، پورت {1}، آدرس اتصال {2}).' }
  @{ p = '^the dashboard is already running \(pid (\d+)\)\.$'; r = 'داشبورد از قبل در حال اجراست (شناسه {0}).' }
  @{ p = '^dashboard stopped \(pids: (.+)\)\.$'; r = 'داشبورد متوقف شد (شناسه‌ها: {0}).' }
  @{ p = '^latest release: (.+)$'; r = 'آخرین انتشار: {0}' }
  @{ p = '^update available: (.+) -> (.+) \(menu 4 installs it\)$'; r = 'بروزرسانی موجود است: {0} ← {1} (گزینه ۴ نصب می‌کند)' }
  @{ p = '^dashboard update available: (.+) -> (.+) \(menu 4 installs it\)$'; r = 'بروزرسانی داشبورد موجود است: {0} ← {1} (گزینه ۴ نصب می‌کند)' }
  @{ p = '^automatic update: (.+) -> (.+)$'; r = 'بروزرسانی خودکار: {0} ← {1}' }
  @{ p = '^Expert update available: (.+) -> (.+) \(menu 9 installs it\)$'; r = 'بروزرسانی اکسپرت موجود است: {0} ← {1} (گزینه ۹ نصب می‌کند)' }
  @{ p = '^automatic Expert update: (.+) -> (.+)$'; r = 'بروزرسانی خودکار اکسپرت: {0} ← {1}' }
  @{ p = '^(\d+) parts? can be updated - press U$'; r = '{0} بخش آمادهٔ بروزرسانی است — U را بزنید' }
  @{ p = '^old flat copy removed: (.+)$'; r = 'نسخه قدیمیِ هم‌نام در پوشه Experts حذف شد: {0}' }
  @{ p = '^the Expert is now in its own folder: (.+)$'; r = 'اکسپرت از این پس در پوشه خودش است: {0}' }
  @{ p = '^version (\d[\d.]*) is already installed - reinstall\? \(y/n\)$'; r = 'نسخه {0} از قبل نصب است — دوباره نصب شود؟ (y/N)' }
  @{ p = '^latest Expert version: (.+)$'; r = 'آخرین نسخه اکسپرت: {0}' }
  @{ p = '^downloading Expert (.+) \.\.\.$'; r = 'در حال دانلود اکسپرت {0} ...' }
  @{ p = '^choose 1-(\d+) \(or ''a'' for all\)$'; r = 'یک شماره از ۱ تا {0} (یا ''a'' برای همه)' }
  @{ p = '^done\. From now on manage everything with:\s*(.+)$'; r = 'تمام شد. از این پس همه چیز را با این دستور مدیریت کنید:  {0}' }
  @{ p = '^the dashboard was not (.+)-ed\.$'; r = 'داشبورد {0} نشد.' }
  @{ p = '^activation failed \(code (\d+)\)\.$'; r = 'فعال‌سازی ناموفق (کد {0}).' }
  @{ p = '^refresh failed \(code (\d+)\)\.$'; r = 'به‌روزرسانی ناموفق (کد {0}).' }
  @{ p = '^error: the licence Agent could not be installed - (.+)$'; r = 'خطا: Agent لایسنس نصب نشد — {0}' }

  @{ p = '^\[ OK \] (.+)$'; r = '[ موفق ] {0}' }
  @{ p = '^\[WARN\] (.+)$'; r = '[ هشدار ] {0}' }
  @{ p = '^\[FAIL\] (.+)$'; r = '[ خطا ] {0}' }
  @{ p = '^(.+) - grace period, renew now$'; r = '{0} — مهلت پایان، همین حالا تمدید کنید' }
  @{ p = '^linked: (\d+) MetaTrader folder\(s\)$'; r = 'متصل: {0} پوشه متاتریدر' }
  @{ p = '^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}) UTC$'; r = '{0} به وقت جهانی' }
  @{ p = '^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}) UTC - expired$'; r = '{0} به وقت جهانی — منقضی' }
  @{ p = '^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}) UTC\s+\((\d+) day\(s\) left\)$'; r = '{0} به وقت جهانی ({1} روز باقی‌مانده)' }
  @{ p = '^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}) UTC \((\d+) day\(s\)\)$'; r = '{0} به وقت جهانی ({1} روز)' }
  # The dashboard's own answer carries the local date, so it has no UTC suffix
  # and the two rules above miss it. This row is where a Persian customer used
  # to read a date followed by the English "(365 day(s) left)".
  @{ p = '^(\d{4}-\d{2}-\d{2} \d{2}:\d{2})\s+\((\d+) day\(s\) left\)$'; r = '{0} — {1} روز باقی‌مانده' }
  @{ p = '^(\d+) of 8 - no automatic entry$'; r = '{0} از ۸ — بدون ورود خودکار' }
  @{ p = '^(\d+) of 8$'; r = '{0} از ۸' }
  @{ p = '^License valid for (\d+) day\(s\)\.$'; r = 'لایسنس تا {0} روز دیگر معتبر است.' }
  @{ p = '^valid until (.+)\.$'; r = 'معتبر تا {0}.' }

  # --- numbers ------------------------------------------------------------
  @{ p = '^(\S+)\s+([\d.,]+) GB free of\s+([\d.,]+) GB\s+\((\d+)% used\)\s*(.*)$'; r = '{0}   {1} گیگابایت آزاد از {2} گیگابایت ({3}٪ مصرف)   {4}' }
  @{ p = '^([\d.,]+) GB free of ([\d.,]+) GB \((\d+)% used\)$'; r = '{0} گیگابایت آزاد از {1} گیگابایت ({2}٪ مصرف)' }
  @{ p = '^([\d.,]+) GB free of ([\d.,]+) GB$'; r = '{0} گیگابایت آزاد از {1} گیگابایت' }
  @{ p = '^log ([\d.,]+) MB\s+(.+)$'; r = 'لاگ {0} مگابایت   {1}' }
  @{ p = '^([\d.,]+) MB\s+(.+)$'; r = '{0} مگابایت   {1}' }

  # --- 1.5.0: access key link and the dashboard's own licence answer --------
  @{ p = '^next\s*:\s*(.+)$'; r = 'قدم بعدی: {0}' }
  @{ p = '^access\s*:\s*(.+)$'; r = 'دسترسی: {0}' }
  @{ p = '^local\s*:\s*(.+)$'; r = 'محلی: {0}' }
  @{ p = '^remote\s*:\s*(.+)$'; r = 'راه دور: {0}' }
  @{ p = '^sign-in\s*:\s*(.+)$'; r = 'ورود: {0}' }
  @{ p = '^(.+) - expires (.+) UTC$'; r = '{0} — انقضا {1} به وقت جهانی' }

  # --- 1.6.1: which Expert build, and whether this CPU can run it -------------
  @{ p = '^chosen build\s*:\s*(.+)$'; r = 'فایل انتخابی: {0}' }
  @{ p = '^build digest\s*:\s*(.+)$'; r = 'شناسه بیلد: {0}' }
  @{ p = '^the tag (v[\w.]+) is not the newest Expert build\.$'; r = 'تگ {0} تازه‌ترین بیلد اکسپرت نیست.' }
  @{ p = '^this CPU cannot run it - it needs ([A-Za-z0-9]+)$'; r = 'این پردازنده آن را اجرا نمی‌کند — به {0} نیاز دارد' }
  # --- the build catalogue (1.7.0): what exists, what was chosen and why ----------
  @{ p = '^published builds\s*:\s*(.+)$'; r = 'بیلدهای منتشرشده: {0}' }
  @{ p = '^portable fallback\s*:\s*(.+)$'; r = 'بازگشت به نسخهٔ قابل‌حمل: {0}' }
  @{ p = '^this machine gets\s*:\s*(.+)$'; r = 'روی این ماشین نصب می‌شود: {0}' }
  @{ p = '^installed build\s*:\s*(.+)$'; r = 'بیلد نصب‌شده: {0}' }
  @{ p = '^Expert files in (.+) :$'; r = 'فایل‌های اکسپرت در {0}:' }
  @{ p = '^asked for the ([\w.-]+) build$'; r = 'بیلد {0} درخواست شده است' }
  @{ p = '^the ([\w.-]+) requirements are not verified on this machine$'; r = 'پشتیبانی این دستگاه از پیش‌نیازهای {0} تأیید نشده است' }
  @{ p = "^no published build called '([^']+)' \(published: (.+)\)$"; r = 'بیلدی به نام {0} منتشر نشده (منتشرشده: {1})' }
  @{ p = '^this CPU reports ([^,]+), and no published build asks for more$'; r = 'این پردازنده از {0} پشتیبانی می‌کند و هیچ بیلد منتشرشده‌ای بیشتر لازم ندارد' }
  @{ p = '^this CPU cannot run the ([\w.-]+) build - it needs ([A-Za-z0-9]+)\.$'; r = 'این پردازنده بیلد {0} را اجرا نمی‌کند — به {1} نیاز دارد.' }
  @{ p = '^falling back to the portable build \(([\w.-]+)\) \.{3}$'; r = 'در حال بازگشت به بیلد قابل‌حمل ({0}) ...' }
  @{ p = '^the portable build is installed instead \(([\w.-]+)\)\.$'; r = 'بیلد قابل‌حمل به‌جای آن نصب شد ({0}).' }
  @{ p = '^MetaTrader refused the ([\w.-]+) Expert on this machine - installing the portable build of (\S+)\.$'; r = 'متاتریدر اکسپرت {0} را روی این ماشین رد کرد — بیلد قابل‌حمل {1} نصب می‌شود.' }
  @{ p = '^the portable build replaces it: (.+)\.$'; r = 'بیلد قابل‌حمل جای آن را می‌گیرد: {0}.' }
  @{ p = '^cannot choose an Expert build - (.+)\.$'; r = 'انتخاب بیلد اکسپرت ممکن نبود — {0}.' }
  @{ p = '^the (\S+) build is not the file that was published - digest (\S+), recorded (\S+)\.$'; r = 'بیلد {0} همان فایلی نیست که منتشر شده — اثر انگشت {1}، ثبت‌شده {2}.' }
  @{ p = '^the (\S+) build is (\d+) bytes, the catalogue recorded (\d+)\.$'; r = 'بیلد {0} اندازه‌اش {1} بایت است، فهرست {2} را ثبت کرده.' }
  @{ p = '^the catalogue names (.+), which the (\S+) package does not contain\.$'; r = 'فهرست بیلد به {0} اشاره می‌کند که در بستهٔ {1} نیست.' }
  @{ p = '^(.+) - an earlier build was refused here$'; r = '{0} — یک بیلد قبلی روی این ماشین رد شده بود' }
  # 1.9.0: the four lines the account gate prints with a number inside them. The
  # number is a login, a licence count or an exit code, so it is carried through
  # untouched - translating a digit is how a support ticket loses its evidence.
  @{ p = '^this licence will be bound to account (.+) - is that correct\? \(y/n\)$'; r = 'این لایسنس به حساب {0} بسته می‌شود - درست است؟ (y/n)' }
  @{ p = '^(.+) licences are stored on this machine$'; r = '{0} لایسنس روی این رایانه ذخیره شده است' }
  @{ p = '^the licence could not be refreshed \(code (.+)\) - the current lease keeps working\.$'; r = 'لایسنس تازه نشد (کد {0}) - مهلت فعلی همچنان کار می‌کند.' }
  @{ p = '^(\d{4,}) \((detected|stale|missing|ambiguous|unknown|invalid)\)$'; r = '{0} ({1})' }
)

function Find-FaText([string]$Text) {
  return Find-FaTextDepth $Text 0
}

# A string with no entry and no matching rule is printed unchanged, so the two
# languages always run exactly the same code path.
function Find-FaTextDepth([string]$Text, [int]$Depth) {
  if ($script:MapsimLang -ne 'fa' -or [string]::IsNullOrWhiteSpace($Text)) { return $Text }
  if ($Text -match '[\u0600-\u06FF]') { return $Text }
  if ($Text -notmatch '[A-Za-z]') { return $Text }
  $lead = [regex]::Match($Text, '^\s*').Value
  $trail = [regex]::Match($Text, '\s*$').Value
  $core = $Text.Substring($lead.Length, $Text.Length - $lead.Length - $trail.Length)
  if (-not $core) { return $Text }
  if ($script:FaText.ContainsKey($core)) { return $lead + $script:FaText[$core] + $trail }
  foreach ($rule in $script:FaRules) {
    if ($core -match $rule.p) {
      $values = @()
      for ($i = 1; $i -lt $Matches.Count; $i++) { $values += [string]$Matches[$i] }
      if ($Depth -lt 2) {
        for ($i = 0; $i -lt $values.Count; $i++) { $values[$i] = Find-FaTextDepth $values[$i] ($Depth + 1) }
      }
      try { return $lead + ([string]::Format($rule.r, $values)) + $trail } catch { return $Text }
    }
  }
  $word = $core.ToLowerInvariant()
  if ($script:FaWord.ContainsKey($word)) { return $lead + $script:FaWord[$word] + $trail }
  return $Text
}

# Translation-aware Write-Host. Colour and -NoNewline are forwarded untouched, so
# every call site keeps its exact behaviour; only the visible text is swapped.
# In the Persian window the same line is painted into the log instead of the
# console (see "window host" near the end of this file).
function Write-Host {
  [CmdletBinding()]
  param(
    [Parameter(Position = 0, ValueFromRemainingArguments = $true)]
    [object[]]$Object,
    [switch]$NoNewline,
    [object]$Separator,
    [System.ConsoleColor]$ForegroundColor,
    [System.ConsoleColor]$BackgroundColor
  )
  $converted = @()
  foreach ($item in $Object) {
    if ($item -is [string]) { $converted += (Find-FaText $item) } else { $converted += $item }
  }
  if ($script:GuiHost) {
    $glue = ' '
    if ($PSBoundParameters.ContainsKey('Separator')) { $glue = [string]$Separator }
    $line = (@($converted | ForEach-Object { [string]$_ }) -join $glue)
    $tint = $null
    if ($PSBoundParameters.ContainsKey('ForegroundColor')) { $tint = $ForegroundColor }
    Write-GuiLine $line ([bool]$NoNewline) $tint
    return
  }
  $forward = @{}
  if ($PSBoundParameters.ContainsKey('Separator')) { $forward['Separator'] = $Separator }
  if ($PSBoundParameters.ContainsKey('ForegroundColor')) { $forward['ForegroundColor'] = $ForegroundColor }
  if ($PSBoundParameters.ContainsKey('BackgroundColor')) { $forward['BackgroundColor'] = $BackgroundColor }
  if ($NoNewline) { $forward['NoNewline'] = $true }
  Microsoft.PowerShell.Utility\Write-Host -Object $converted @forward
}

# Clear-Host belongs to the host as well: the window empties its log.
function Clear-Host {
  if ($script:GuiHost) { Clear-GuiScreen; return }
  try { [System.Console]::Clear() } catch { }
}

# An answer is tidied, never rewritten when it is secret: a Persian keyboard types
# ۱ ۲ ۳ where the menu compares 1 2 3, so those digits are mapped to the plain
# ones, and بله / خیر are accepted instead of y / n. Passwords and the license code
# are returned exactly as typed.
function ConvertFrom-MenuAnswer([string]$Text) {
  $sb = New-Object System.Text.StringBuilder
  foreach ($ch in ([string]$Text).ToCharArray()) {
    $code = [int]$ch
    if ($code -ge 0x06F0 -and $code -le 0x06F9) { [void]$sb.Append([char](0x30 + $code - 0x06F0)) }
    elseif ($code -ge 0x0660 -and $code -le 0x0669) { [void]$sb.Append([char](0x30 + $code - 0x0660)) }
    else { [void]$sb.Append($ch) }
  }
  $answer = $sb.ToString().Trim()
  switch -Regex ($answer) {
    '^(y|Y|yes|Yes|YES)$|^(بله|بلی|بلي|آره|اره)$' { return 'y' }
    '^(n|N|no|No|NO)$|^(خیر|نه)$' { return 'n' }
  }
  return $answer
}

# The reverse of the digit mapping above, for text that is only shown: a Persian
# list is numbered ۱ ۲ ۳, and typing either form is accepted.
function ConvertTo-FaDigits([string]$Text) {
  $sb = New-Object System.Text.StringBuilder
  foreach ($ch in ([string]$Text).ToCharArray()) {
    $code = [int]$ch
    if ($code -ge 0x30 -and $code -le 0x39) { [void]$sb.Append([char](0x06F0 + $code - 0x30)) }
    else { [void]$sb.Append($ch) }
  }
  return $sb.ToString()
}

# Translation-aware Read-Host. Only the prompt is translated; the answer goes back
# to the same switch statements, so numbers, y/n and the license behave the same in
# both languages and in both hosts.
function Read-Host {
  [CmdletBinding()]
  param(
    [Parameter(Position = 0)]
    [object]$Prompt,
    [switch]$AsSecureString,
    [switch]$MaskInput
  )
  $text = $Prompt
  if ($text -is [string]) { $text = Find-FaText $text }
  $secret = [bool]($AsSecureString -or $MaskInput)
  if ($script:GuiHost) {
    $answer = Read-GuiLine ([string]$text).Trim() $secret
    if ($AsSecureString) {
      # An empty answer stays an empty secure string: ConvertTo-SecureString
      # refuses an empty string, and the license prompt must accept nothing.
      if (-not $answer) { return (New-Object System.Security.SecureString) }
      return (ConvertTo-SecureString -String $answer -AsPlainText -Force)
    }
    if ($secret) { return $answer }
    return (ConvertFrom-MenuAnswer $answer)
  }
  $forward = @{}
  if ($AsSecureString) { $forward['AsSecureString'] = $true }
  if ($MaskInput) { $forward['MaskInput'] = $true }
  if ([string]::IsNullOrEmpty([string]$text)) { $answer = Microsoft.PowerShell.Utility\Read-Host @forward }
  else { $answer = Microsoft.PowerShell.Utility\Read-Host -Prompt $text @forward }
  if ($secret) { return $answer }
  return (ConvertFrom-MenuAnswer $answer)
}
# The cached tag only saves a round trip while a newer release is already known;
# a short life keeps a fresh release visible within minutes instead of hours.
$UpdateCacheTtl = 900
$script:UpdateInstalled = ''
$script:UpdateLatest = ''
$script:UpdateAvailable = $false

function Test-Installed { Test-Path $Binary }

function Get-CurrentBind {
  if (Test-Path $EnvFile) {
    $line = Get-Content $EnvFile | Where-Object { $_ -match '^MAPSIM_DASHBOARD_BIND=' } | Select-Object -Last 1
    if ($line) { return $line -replace '^MAPSIM_DASHBOARD_BIND=', '' }
  }
  return '127.0.0.1'
}

function Get-CurrentPort {
  if (Test-Path $PortFile) {
    $p = (Get-Content $PortFile | Select-Object -Last 1).Trim()
    if ($p -match '^\d+$') { return [int]$p }
  }
  return 8765
}

# Write-EnvFile <bind> [snapshot]
# snapshot omitted -> keep the stored path or auto-detect it; '' -> no override,
# so the dashboard searches by itself. A chosen path is stored quoted because MT5
# folders contain spaces; the menu reads it back with Get-CurrentSnapshot and
# hands it to the dashboard with --file on every start.
function Write-EnvFile([string]$Bind, [string]$Snapshot = '__auto__') {
  New-Item -ItemType Directory -Force $ConfigDir | Out-Null
  if ($Snapshot -eq '__auto__') {
    $snap = Get-CurrentSnapshot
    if (-not $snap -or -not (Test-Path -LiteralPath $snap)) { $snap = Find-Snapshot }
  } else { $snap = $Snapshot }
  $lines = @("MAPSIM_DASHBOARD_BIND=$Bind")
  if ($snap) { $lines += "MAPSIM_SNAPSHOT='$snap'" }
  $lines | Set-Content $EnvFile -Encoding ASCII
}

# The stored data source override, or '' when the dashboard should search itself.
function Get-CurrentSnapshot {
  if (Test-Path $EnvFile) {
    $line = Get-Content $EnvFile | Where-Object { $_ -match '^MAPSIM_SNAPSHOT=' } | Select-Object -Last 1
    if ($line) {
      $v = $line -replace '^MAPSIM_SNAPSHOT=', ''
      if ($v -match "^'(.*)'$") { return $Matches[1] }
      return $v
    }
  }
  return ''
}

# Newest MapsimLive\snapshot.json across the MT5 data folders on this machine.
function Find-Snapshot {
  $best = ''
  $bestT = [DateTime]::MinValue
  foreach ($m in @(Find-Mql5Folders)) {
    $cand = Join-Path $m 'Files\MapsimLive\snapshot.json'
    if (Test-Path -LiteralPath $cand) {
      $item = Get-Item -LiteralPath $cand -ErrorAction SilentlyContinue
      if ($item -and $item.LastWriteTime -gt $bestT) { $best = $cand; $bestT = $item.LastWriteTime }
    }
  }
  return $best
}

# Turn what the customer typed into a snapshot.json path: the file itself, an
# MQL5 folder, or the MetaTrader 5 folder (which may hold one or more MQL5 trees).
function Resolve-SnapshotInput([string]$Raw) {
  $p = ([string]$Raw).Trim().Trim('"', "'")
  if (-not $p) { return '' }
  if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
  if (Test-Path -LiteralPath $p -PathType Container) {
    $hit = @(Get-ChildItem -LiteralPath $p -Recurse -Filter 'snapshot.json' -ErrorAction SilentlyContinue |
      Where-Object { $_.FullName -match '\\MapsimLive\\snapshot\.json$' } |
      Sort-Object LastWriteTime -Descending) |
      Select-Object -First 1
    if ($hit) { return $hit.FullName }
    if (((Split-Path $p -Leaf) -eq 'MQL5')) { return (Join-Path $p 'Files\MapsimLive\snapshot.json') }
    return (Join-Path $p 'MQL5\Files\MapsimLive\snapshot.json')
  }
  return $p
}

# ---------------------------------------------------------------- license
# 1.5.0: the dashboard has no login of its own. It verifies the Agent's lease
# backstage on every request, so the menu only asks the installed build one
# question - is the licence on this machine usable - and prints the answer.

function Get-LicenseField([string]$Text, [string]$Key) {
  if (-not $Text) { return '' }
  $line = ($Text -split "`r?`n") | Where-Object { $_ -like "$Key=*" } | Select-Object -First 1
  if ($line) { return $line.Substring($Key.Length + 1) }
  return ''
}

# Quotes a value so Start-Process passes paths with spaces intact.
function Quote-Arg([string]$Value) {
  if ($Value -match '[\s"]') { return '"' + ($Value -replace '"', '\"') + '"' }
  return $Value
}

# Turns a value into a single-quoted PowerShell literal. The auto-start task runs
# a generated script, and a path with an apostrophe would break a bare literal.
function Get-PsLiteral([string]$Value) {
  return "'" + ([string]$Value -replace "'", "''") + "'"
}

# The dashboard is a windowed app: it has no console, so the result comes back
# in a file (--license-out) instead of stdout. Since 2.1.0 the build checks the
# Agent's lease itself - no licence file, no auth file, no pair to pass.
function Invoke-LicenseCheck {
  $out = [IO.Path]::GetTempFileName()
  try {
    $cliArgs = @(
      '--license-check',
      '--no-browser',
      '--license-out', (Quote-Arg $out)
    ) -join ' '
    Start-Process -FilePath $Binary -ArgumentList $cliArgs -Wait -WindowStyle Hidden | Out-Null
    if (Test-Path $out) { return (Get-Content $out -Raw -ErrorAction SilentlyContinue) }
    return ''
  } finally {
    Remove-Item $out -Force -ErrorAction SilentlyContinue
  }
}

function Test-LicenseSupported {
  if (-not (Test-Path $Binary)) { return $false }
  $text = Invoke-LicenseCheck
  return [bool]($text -match '(?m)^status=')
}

# One dashboard verdict per minute. Asking costs a process start, and the licence
# screens redraw themselves, so the answer is kept; anything on those screens that
# can change the licence clears it (Clear-DashboardAnswer). A build that answers
# nothing at all - older than the licence gate - is cached as the empty string.
function Get-DashboardAnswer {
  if (-not (Test-Path $Binary)) { return '' }
  if ($null -ne $script:DashboardAnswer -and
      (([DateTime]::UtcNow - $script:DashboardAnswerAt).TotalSeconds -lt 60)) {
    return $script:DashboardAnswer
  }
  $text = Invoke-LicenseCheck
  if ($text -notmatch '(?m)^status=') { $text = '' }
  $script:DashboardAnswer = $text
  $script:DashboardAnswerAt = [DateTime]::UtcNow
  return $text
}

function Clear-DashboardAnswer {
  $script:DashboardAnswer = $null
  $script:DashboardAnswerAt = [DateTime]::MinValue
}

# The dashboard's own word when the two halves of one licence disagree, and an
# empty string when they do not. Only one direction is worth interrupting a
# customer for: the Agent accepts the licence, this build refuses it. Both
# refusing is the licence's own problem, and a build that agrees needs no comment.
# The same word on both sides is not a build gap either - that is the Agent's
# verdict, and the screens below already explain it.
function Get-LicenseSkew([string]$AgentState, [string]$Answer) {
  if ($AgentState -ne 'ACTIVE' -and $AgentState -ne 'GRACE') { return '' }
  if ([string]::IsNullOrWhiteSpace($Answer)) { return '' }
  if ((Get-LicenseField $Answer 'ok') -eq 'yes') { return '' }
  $code = Get-LicenseField $Answer 'status'
  if (-not $code -or $code -eq $AgentState) { return '' }
  return $code
}

function Show-LicenseResult([string]$Text) {
  $account = Get-LicenseField $Text 'account'
  $expiry = Get-LicenseField $Text 'expiry_utc'
  $days = Get-LicenseField $Text 'days_left'
  $status = Get-LicenseField $Text 'status'
  $message = Get-LicenseField $Text 'message'
  $action = Get-LicenseField $Text 'action'
  if ($account) { Write-Host "  account : $account" }
  if ($expiry) { Write-Host "  expires : $expiry ($days day(s) left)" }
  if ($message) { Write-Host "  status  : $status - $message" }
  # 1.7.9: gate 2.2.0 writes these two. "detail" is the cause in a sentence and
  # "technical" is the line to quote in a ticket - never a credential, never a path.
  $detail = Get-LicenseField $Text 'detail'
  $technical = Get-LicenseField $Text 'technical'
  if ($detail) { Write-Host "  why     : $detail" }
  if ($technical) { Write-Host "  code    : $technical" }
  if ($action) { Write-Host "  next    : $action" }
}

function Test-LicenseReady {
  if (-not (Test-LicenseSupported)) { return $false }
  $text = Invoke-LicenseCheck
  return ((Get-LicenseField $text 'ok') -eq 'yes')
}

# Interactive gate for anything that starts the dashboard.
function Confirm-License {
  if (-not (Test-LicenseSupported)) {
    Write-Host 'the installed dashboard build does not support the license yet.'
    Write-Host 'update it from menu 4 (Install / update dashboard).'
    return $false
  }
  $text = Invoke-LicenseCheck
  if ((Get-LicenseField $text 'ok') -ne 'yes') {
    Write-Host 'the license check failed:'
    Show-LicenseResult $text
    Write-Host 'the dashboard was not started. Fix the licence from the License menu (menu 12).'
    return $false
  }
  return $true
}

# What the dashboard itself answers for this machine - the same verdict its
# error page would show, printed here so support can read it over the phone.
function Show-LicenseStatus {
  if (-not (Test-LicenseSupported)) {
    Write-Host ''
    Write-Tag 'WARN' 'the installed dashboard build does not support the license yet.'
    Write-Hint 'install or update it from the main menu, item 4.'
    Write-Host ''
    return
  }
  $text = Invoke-LicenseCheck
  $state = Get-LicenseField $text 'status'
  $ok = Get-LicenseField $text 'ok'
  $account = Get-LicenseField $text 'account'
  $expiry = Get-LicenseField $text 'expiry_utc'
  $days = Get-LicenseField $text 'days_left'
  $message = Get-LicenseField $text 'message'
  $action = Get-LicenseField $text 'action'
  $detail = Get-LicenseField $text 'detail'
  $technical = Get-LicenseField $text 'technical'
  $kind = 'FAIL'
  if ($ok -eq 'yes') { $kind = 'OK' }
  elseif ($state -eq 'GRACE') { $kind = 'WARN' }
  if (-not $state) { $state = 'unknown' }

  Write-Host ''
  Ui-Top
  Ui-Status 'Dashboard' $kind $state
  if ($account) { Ui-Row 'Account' $account ($Cyan + $account + $NoColor) }
  if ($expiry) {
    $endPlain = "$expiry UTC"
    if ($days -match '^\d+$') { $endPlain = "$expiry UTC  ($days day(s) left)" }
    Ui-Row 'Valid to' $endPlain ($(if ($kind -eq 'OK') { $Green } else { $Yellow }) + $endPlain + $NoColor)
  }
  Ui-Bottom
  if ($message) { Write-Tag $kind $message }
  # The dashboard build answers with the same words the web page shows, so one
  # screen tells the verdict, the reason and the code that support asks for.
  if ($detail) { Write-Host "  why     : $detail" }
  if ($technical) { Write-Host "  code    : $technical" }
  # 1.8.0: then what the two halves of this licence think of each other. The Agent
  # on this machine accepts the lease and this build refuses it: that is an old
  # build, not a blocked serial, and the sentence has to say which item to press.
  $skew = Get-LicenseSkew ([string]((Get-AgentFields)['status'])) $text
  if ($skew) {
    Write-Host "  verdict : agent $([string]((Get-AgentFields)['status'])) / dashboard $skew"
    Write-Tag 'WARN' 'the licence agent on this computer accepts this licence but the installed dashboard refuses it.'
    Write-Hint 'the dashboard judges the licence with the copy of the agent frozen inside its own build, so a build older than the files on this machine cannot read what a newer one sealed. Update it from the main menu (item 4) and start the dashboard again - nothing on the licence server is locked.'
  }
  if ($action) { Write-Hint $action }
  Write-Host ''
}

function Show-LicenseMenu {
  while ($true) {
    Clear-Host
    Show-Title

    $fields = Get-AgentFields
    $state = [string]$fields['status']
    $folders = Get-AgentTerminalCount
    $hourly = Test-AgentSchedule

    # The Expert half in one line a customer can read. The status word comes
    # from the Agent and is never translated as free text: ACTIVE / GRACE are
    # the two that mean "the Expert will trade".
    if (-not (Test-Path $AgentLeaseFile)) {
      $expKind = 'WARN'; $expText = 'not activated'
    } elseif ($state -eq 'ACTIVE') {
      $expKind = 'OK'; $expText = Get-AgentSummary
    } elseif ($state -eq 'GRACE') {
      $expKind = 'WARN'; $expText = (Get-AgentSummary) + ' - grace period, renew now'
    } else {
      $expKind = 'FAIL'; $expText = Get-AgentSummary
    }

    # The date the customer paid for. A lease signed by a server older than
    # licence platform v1.6.2 carries no end date; saying so beats printing the
    # 72 h lease as if it were the licence, which is what showed "2 days" for a
    # licence with a month left.
    $licUtc = [string]$fields['license_expiry_utc']
    if (-not $licUtc -or $licUtc -eq '-') {
      $endKind = 'WARN'; $endText = 'not in this lease yet - refresh the licence (item 4)'
    } elseif ($state -eq 'ACTIVE') {
      $endKind = 'OK'; $endText = "$licUtc UTC"
    } else {
      $endKind = 'WARN'; $endText = "$licUtc UTC - expired"
    }

    # 1.5.0: the dashboard reads the same lease, so its row is derived from the
    # same verdict - there is no second login to build, seal or compare.
    if ($state -eq 'ACTIVE') { $dashKind = 'OK'; $dashText = 'ready - the same licence opens the dashboard' }
    elseif ($state -eq 'GRACE') { $dashKind = 'WARN'; $dashText = 'grace period - renew now, the dashboard stays open for now' }
    elseif (-not (Test-Path $AgentLeaseFile)) { $dashKind = 'WARN'; $dashText = 'not activated - the dashboard shows a fix-it page' }
    else { $dashKind = 'FAIL'; $dashText = 'not active - the dashboard shows a fix-it page' }
    # 1.8.0: that row was the Agent's answer, printed under the label Dashboard - so
    # on a machine whose installed build was older than its licence files the screen
    # read "ready" while the page next door said locked. Ask the build as well, and
    # let its refusal outrank the Agent's agreement.
    $answer = ''
    if ($state -eq 'ACTIVE' -or $state -eq 'GRACE') { $answer = Get-DashboardAnswer }
    if (Get-LicenseSkew $state $answer) {
      $dashKind = 'WARN'; $dashText = 'this build refuses a licence the agent accepts - update it (main menu item 4)'
    }

    if ($folders -gt 0) { $termKind = 'OK'; $termText = "linked: $folders MetaTrader folder(s)" }
    else { $termKind = 'WARN'; $termText = 'not registered - the Expert cannot read the licence' }

    if ($hourly) { $autoKind = 'OK'; $autoText = 'hourly task installed' }
    else { $autoKind = 'WARN'; $autoText = 'not scheduled - item 7 turns it on' }

    $next = Get-LicenceNextStep $state $folders

    Ui-Top
    Ui-Status 'Licence' $expKind $expText
    Ui-Status 'Valid to' $endKind $endText
    Ui-Status 'Dashboard' $dashKind $dashText
    Ui-Status 'Terminal' $termKind $termText
    Ui-Status 'Refresh' $autoKind $autoText
    Ui-Sep
    Ui-Status 'Next step' $next.Kind $next.Text
    Ui-Sep
    Ui-Head 'Expert licence - the serial from the shop'
    Ui-Item '1' 'Activate the Expert with a serial'
    Ui-Item '2' 'Show the Expert licence in detail'
    Ui-Item '3' 'Register the MetaTrader folder (MQL5)'
    Ui-Item '4' 'Refresh the Expert licence now'
    Ui-Item '5' 'Verify the licence locally (no internet)'
    Ui-Head 'Support'
    Ui-Item '6' 'Device identity (send this to support)'
    Ui-Item '7' 'Automatic refresh on / off'
    Ui-Item '8' 'Remove the licence from this machine'
    Ui-Item '9' 'Show what the dashboard answers (licence check)'
    Ui-Item '10' 'Show the trading account this machine sees (offline)'
    Ui-Sep
    Ui-Item '0' 'Back to the main menu'
    Ui-Bottom

    $c = Read-Host "`nEnter Number Of List"
    switch ($c) {
      '0' { return }
      '1' { Activate-Agent }
      '2' { Show-AgentStatus }
      '3' { $null = Register-AgentTerminal '' }
      '4' { Update-AgentLease }
      '5' { Test-AgentLease }
      '6' { Show-AgentDevice }
      '7' { Toggle-AgentSchedule }
      '8' { Remove-AgentLease }
      '9' { Show-LicenseStatus }
      '10' { Show-AccountEvidence }
      default { Write-Host 'please choose 0-10.' }
    }
    # Whatever was just pressed can have changed the build's answer, so the cached
    # one is dropped instead of shown again on the next redraw.
    Clear-DashboardAnswer
    $null = Read-Host "`nPress Enter to continue"
  }
}

# What the customer should do next, worked out from the same facts the screen
# above prints, so the recommendation and the rows can never disagree.
function Get-LicenceNextStep([string]$State, [int]$Folders) {
  # 1.9.0 (B-124, B-125): a licence this machine kept and the server refused for its ACCOUNT
  # is not "not activated". The serial is already here, the missing half is something the
  # customer can do himself on his account page, and the hourly task retries it - so the next
  # step is that page and then item 4, never the purchase mail and never a support ticket.
  # device.json is what says an activation was ever attempted, so a fresh install pays
  # nothing for this read.
  if (Test-Path (Join-Path $LicenseDir 'device.json')) {
    $af = Get-AgentFields
    $refusal = [string]$af['refusal']
    if ($refusal -eq 'ACCOUNT_REQUIRED') {
      return @{ Kind = 'FAIL'; Text = 'this licence has no trading account on record - register it on your MAPSIM account page, then refresh (item 4); the serial stays on this machine and nothing was spent' }
    }
    if ($refusal -eq 'ACCOUNT_MISMATCH') {
      return @{ Kind = 'FAIL'; Text = 'the account this licence is bound to is not the one this MetaTrader runs on - check it (item 10) and change it yourself on your account page if you moved; this is not a device problem' }
    }
    if (-not $refusal -and [string]$af['account_state'] -eq 'ambiguous') {
      return @{ Kind = 'WARN'; Text = 'two MetaTrader folders on this machine report different accounts - pick one (item 10) before activating, or the licence may bind to the wrong number' }
    }
  }
  if (-not (Test-Path $AgentLeaseFile)) {
    return @{ Kind = 'WARN'; Text = 'activate the Expert first - item 1 asks for the serial' }
  }
  if ($State -eq 'GRACE') {
    return @{ Kind = 'WARN'; Text = 'the licence has expired - it still works for a few days, renew it now' }
  }
  if ($State -eq 'DEVICE_MISMATCH') {
    return @{ Kind = 'FAIL'; Text = 'this computer names a different device than the licence holds - refresh (item 4) or reactivate (item 1) first, it is usually only the local file. If it keeps saying another machine, the seat was left on an old identity by an earlier build: rebind this computer on your account page (the licence is yours), entering the device id shown by item 6' }
  }
  # 1.7.9: the two families that were both reading as a generic failure. A rolled
  # back clock is a Windows setting, and a revoked / suspended / banned serial is
  # genuinely ours to lift. Saying which one it is is the whole point.
  if ($State -eq 'CLOCK_SKEW') {
    return @{ Kind = 'FAIL'; Text = 'this computer''s clock is behind the last licence check - turn on set-time-automatically in Windows, sync the clock, then refresh (item 4). Nothing on the server is locked' }
  }
  if ($State -in @('REVOKED', 'SUSPENDED', 'BANNED_SECURITY', 'BANNED_ADMIN')) {
    return @{ Kind = 'FAIL'; Text = 'the licence server closed this serial (revoked, suspended or banned) - only support can open it again; send the device identity from item 6' }
  }
  # The integrity-family verdicts are produced entirely on this machine (spec 5.6:
  # the local stamp is "not a security boundary"). The server never sees them, so
  # the admin panel keeps reporting the licence as active while only this laptop is
  # blocked - the owner's exact confusion. A partial uninstall can strand the local
  # key and lease out of step; refresh (item 4) recreates the key and rewrites the
  # lease with a matching stamp, so the fix is local and needs no support.
  if ($State -in @('LEASE_TAMPERED', 'LEASE_MALFORMED', 'UNSUPPORTED_LEASE', 'LEASE_SPAN_VIOLATION')) {
    return @{ Kind = 'FAIL'; Text = 'the licence FILE on this machine is damaged or stale - the licence itself is still active on the website. Refresh it (item 4) to rebuild the local file; this is not a server lock and needs no support' }
  }
  # 1.8.0: Agent 2.3.7's own word for "a device key is stored here that I cannot
  # open" - the seal was made by a different build. Nothing is locked and no file is
  # damaged, so it must not read like the family above (which tells him the file is
  # broken) nor like a server block: the fix is the dashboard build and a refresh.
  if ($State -eq 'KEYSTORE_UNREADABLE') {
    return @{ Kind = 'WARN'; Text = 'the device key on this computer was sealed by another licence agent build - update the dashboard (main menu item 4), then refresh the licence here (item 4). The serial is active on your account page and nothing is locked' }
  }
  if ($State -ne 'ACTIVE') {
    return @{ Kind = 'FAIL'; Text = 'the licence is not active - refresh it (item 4), then contact support if it stays red' }
  }
  if ($Folders -le 0) {
    return @{ Kind = 'WARN'; Text = 'register the MetaTrader folder (item 3) or the Expert reads no licence' }
  }
  return @{ Kind = 'OK'; Text = 'nothing to do - the Expert and the dashboard are ready' }
}

# ---------------------------------------------------------------- licence agent
# The half of the product that talks to the licence server. It used to ship
# with its own menu (Agent\mapsim-license.ps1), so a customer had two entry
# points for one product; it is folded in here and the second menu is gone.
#
# The Agent is a single-shot CLI (spec 9.2) and knows nothing about MetaTrader
# folders. Without `link-terminal` the lease is written into ~/.mapsim but never
# reaches <MQL5>\Files\MapsimLive, the EA reads no lease, and the customer sees
# NO_LEASE with no explanation. This menu is the only place that order is
# enforced: link the terminal, then activate, then refresh.
#
# Delivery: the menu is installed alone, so the Agent is fetched the first time
# it is needed. It is fetched as a published *binary* - one executable per
# platform, no interpreter - and only falls back to the script when no binary
# could be installed. See Install-AgentBinary below.

function Test-AgentPresent {
  return ((Test-Path $AgentExe) -or (Test-Path $AgentPy))
}

# AGENT_VERSION of a downloaded Agent file, or '' when the file is missing or
# carries no readable version. The Agent is one script, so the constant is read
# from the text instead of starting an interpreter.
function Get-AgentFileVersion([string]$Path) {
  if (-not (Test-Path $Path)) { return '' }
  $hit = Select-String -Path $Path -Pattern '^\s*AGENT_VERSION\s*=\s*"([0-9][0-9.]*)"' -ErrorAction SilentlyContinue |
         Select-Object -First 1
  if ($hit -and $hit.Matches.Count -gt 0) { return $hit.Matches[0].Groups[1].Value }
  return ''
}

# ------------------------------------------------------------- standalone Agent
# Why this exists: the menu used to download nothing but the Agent *script*, so a
# machine without Python stopped at "Python 3 was not found, and no frozen Agent
# is installed" and the only advice it got was to copy an exe into agent\dist by
# hand - an install that cannot finish on its own. The Agent is now published as
# one standalone executable per platform (Agent\BUILD.md, the agent-build and
# agent-release jobs), and this is the route that fetches it.
#
# Nothing is trusted from a file name. The release manifest
# (mapsim-agent-<version>-manifest.json, written by the agent-release job after it
# re-hashed every artifact it was about to publish) carries this platform's
# archive, its SHA256 and the name of the executable inside it. The archive is
# hashed again here, the executable is hashed against the build record, and the
# file is then started once: an archive that unpacks to a stub, a 32-bit build or
# a version other than the tag never reaches agent\dist.

function Get-AgentInstalledVersion {
  if (Test-Path $AgentExe) {
    try { return Get-AgentBinaryVersion } catch { return '' }
  }
  return Get-AgentFileVersion $AgentPy
}

function Get-AgentVersionLabel {
  $v = Get-AgentInstalledVersion
  if ($v) { return $v }
  if (Test-AgentPresent) { return 'unknown' }
  return 'not installed'
}

function Get-AgentVersionRow {
  $release = Get-AgentRelease
  $latest = if ($release) { [string]$release.ver } else { '' }
  $installed = Get-AgentInstalledVersion
  if ((Test-AgentPresent) -and -not $installed) {
    return @{ text = 'unknown'; kind = 'unknown' }
  }
  return Get-VersionRow $installed $latest
}

function Get-AgentAssetLabel {
  if (-not [Environment]::Is64BitOperatingSystem) { return '' }
  return 'windows-x64'
}

# Newest published Agent release, chosen by version and not by the order the API
# happened to return it in; drafts and prereleases are never offered, exactly as
# for the dashboard. $null means "nothing could be read" - offline, rate limited,
# or nothing published yet - and that is what sends Install-Agent to the script.
function Get-AgentRelease {
  if ($null -ne $script:AgentRelease) { return $script:AgentRelease }
  try {
    $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases?per_page=50" -TimeoutSec 12
    $best = $null
    foreach ($r in @($rel)) {
      if ($r.draft -or $r.prerelease) { continue }
      if ([string]$r.tag_name -notmatch '^agent-v(\d+\.\d+\.\d+)$') { continue }
      $v = [version]$Matches[1]
      if (-not $best -or $v -gt $best.ver) { $best = [pscustomobject]@{ tag = [string]$r.tag_name; ver = $v } }
    }
    $script:AgentRelease = $best
  } catch { $script:AgentRelease = $null }
  return $script:AgentRelease
}

# Probe the executable itself; a sidecar is not version evidence. Cache the answer
# against the file digest so a replacement invalidates it. Empty means unavailable.
function Get-AgentBinaryVersion {
  if (-not (Test-Path $AgentExe)) { return '' }
  $digest = (Get-FileHash -LiteralPath $AgentExe -Algorithm SHA256).Hash
  if ($script:AgentVersionProbe -and $script:AgentVersionProbe.sha -eq $digest) { return $script:AgentVersionProbe.version }
  $answer = Invoke-AgentQuiet $AgentExe @('--version')
  if ($answer.Code -eq 0 -and $answer.Text -match '(?m)\b(\d+\.\d+\.\d+)\s*$') {
    $v = $Matches[1]
    $script:AgentVersionProbe = @{ sha = $digest; version = $v }
    return $v
  }
  return ''
}

# The menu runs with $ErrorActionPreference = 'Stop', and a native command that
# writes to stderr under that setting raises. Every probe of the Agent is a
# question, not a step that may abort the screen, so both streams are gathered at
# 'Continue' and the exit code is handed back beside the text.
function Invoke-AgentQuiet {
  param([string]$File, [string[]]$Arguments)
  $previous = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $text = [string](& $File @($Arguments) 2>&1 | Out-String)
    $code = $LASTEXITCODE
    return @{ Text = $text; Code = $code }
  } finally { $ErrorActionPreference = $previous }
}

# Expand-Archive does not carry the download mark from an archive into its
# contents, so an extracted exe would look like a file this machine built itself.
# The stream is copied when the archive has one; nothing is ever unblocked here,
# and a volume without alternate data streams just carries on.
function Copy-DownloadMark([string]$From, [string]$To) {
  try {
    $mark = @(Get-Content -Path $From -Stream Zone.Identifier -ErrorAction SilentlyContinue)
    if ($mark.Count -eq 0) { return }
    Set-Content -Path $To -Stream Zone.Identifier -Value $mark -Encoding ASCII
  } catch { }
}

# $true when agent\dist holds an Agent at the newest published version, $false
# when there is nothing to install and the caller must fall back. The reason is
# kept in $script:AgentBinaryError so the fallback can name it, instead of telling
# a customer their machine is missing software they never agreed to install. One
# window asks for the Agent many times, so the answer is looked up once.
function Install-AgentBinary([switch]$Force) {
  if ($Force) {
    $script:AgentBinaryDone = $false
    $script:AgentRelease = $null
    $script:AgentVersionProbe = $null
  }
  if ($script:AgentBinaryDone) { return [bool]$script:AgentBinaryOk }
  $script:AgentBinaryDone = $true
  $script:AgentBinaryOk = $false
  $script:AgentBinaryError = ''
  $script:AgentUpdateOutcome = 'failed'
  if (-not (Get-AgentAssetLabel)) {
    $script:AgentBinaryError = 'no Agent build exists for a 32-bit Windows.'
    return $false
  }
  $rel = Get-AgentRelease
  if (-not $rel) {
    $script:AgentBinaryError = 'no licence Agent release could be read from GitHub.'
    return $false
  }
  $version = [string]$rel.ver
  $have = Get-AgentBinaryVersion
  # Up to date, or newer than the published release (a beta build, a source
  # checkout): leave the installed file alone rather than downgrading it.
  if ((Test-Path $AgentExe) -and $have -and -not (Test-NewerDashboardVersion $version $have)) {
    $script:AgentBinaryOk = $true
    $script:AgentUpdateOutcome = 'current'
    return $true
  }
  $base = "https://github.com/$Repo/releases/download/$($rel.tag)"
  $manifestName = "mapsim-agent-$version-manifest.json"
  $tmp = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
  $staged = $null
  $replaced = $false
  $hadExisting = Test-Path -LiteralPath $AgentExe
  New-Item -ItemType Directory -Force $tmp | Out-Null
  try {
    Invoke-WebRequest -Uri "$base/$manifestName" -OutFile (Join-Path $tmp $manifestName) -TimeoutSec 60 -UseBasicParsing
    $manifest = $null
    try {
      $manifest = [IO.File]::ReadAllText((Join-Path $tmp $manifestName), [Text.Encoding]::UTF8) | ConvertFrom-Json
    } catch { $manifest = $null }
    if (-not $manifest -or [string]$manifest.version -ne $version) {
      throw "the published manifest does not report version $version."
    }
    $rows = @($manifest.artifacts | Where-Object { [string]$_.label -eq 'windows-x64' })
    if ($rows.Count -ne 1) { throw 'the release has no unique windows-x64 build.' }
    $row = $rows[0]
    $asset = [string]$row.name
    $want = ([string]$row.sha256).ToLowerInvariant()
    if ($asset -cne 'mapsim-license-agent-windows-x64.zip' -or $want -notmatch '^[a-f0-9]{64}$') {
      throw "the manifest carries no usable digest or filename for $asset."
    }
    Write-Host "downloading the licence Agent $version ($asset) ..."
    Invoke-WebRequest -Uri "$base/$asset" -OutFile (Join-Path $tmp $asset) -TimeoutSec 600 -UseBasicParsing
    $actual = (Get-FileHash -Path (Join-Path $tmp $asset) -Algorithm SHA256).Hash.ToLower()
    if ($actual -ne $want) { throw "checksum mismatch for $asset" }
    # Second channel: the per-target digest published beside the archive. Both
    # come from the same release, so agreeing is a claim about integrity and not
    # about origin - but a pair that disagrees means the release itself is broken,
    # which is a reason to refuse the file rather than pick a number.
    $sidecar = ''
    try {
      Invoke-WebRequest -Uri "$base/$asset.sha256" -OutFile (Join-Path $tmp "$asset.sha256") -TimeoutSec 60 -UseBasicParsing
      $sidecar = ([string](Get-Content -Path (Join-Path $tmp "$asset.sha256") -First 1)).Split()[0].ToLower()
    } catch { $sidecar = '' }
    if ($sidecar -and $sidecar -ne $actual) {
      throw "the published digest for $asset disagrees with the manifest."
    }
    Expand-Archive -Path (Join-Path $tmp $asset) -DestinationPath (Join-Path $tmp 'x') -Force
    $wantName = [string]$row.binary
    if ($wantName -cne 'mapsim-license-agent.exe') { throw 'Invalid Agent binary filename in manifest.' }
    $found = @(Get-ChildItem -Path (Join-Path $tmp 'x') -Recurse -File -Filter $wantName -ErrorAction SilentlyContinue)
    if ($found.Count -ne 1) { throw "$asset does not contain exactly one $wantName." }
    $new = $found[0]
    $binWant = ([string]$row.binary_sha256).ToLower()
    $binActual = (Get-FileHash -Path $new.FullName -Algorithm SHA256).Hash.ToLower()
    if ($binWant -notmatch '^[a-f0-9]{64}$' -or $binActual -ne $binWant) {
      throw "the $wantName inside $asset is not the file the build recorded."
    }
    $answer = Invoke-AgentQuiet $new.FullName @('--version')
    if ($answer.Code -ne 0 -or $answer.Text -notmatch ('(?m)\b' + [regex]::Escape($version) + '\s*$')) {
      throw "the downloaded Agent reports '$($answer.Text.Trim())' instead of $version."
    }
    $distDir = Split-Path $AgentExe -Parent
    New-Item -ItemType Directory -Force $distDir | Out-Null
    $staged = "$AgentExe.$([guid]::NewGuid().ToString('N')).new"
    Copy-Item -LiteralPath $new.FullName -Destination $staged -ErrorAction Stop
    Copy-DownloadMark (Join-Path $tmp $asset) $staged
    if ((Get-FileHash -LiteralPath $staged -Algorithm SHA256).Hash.ToLowerInvariant() -ne $binWant) { throw 'Agent staging digest mismatch.' }
    if ($hadExisting) {
      [IO.File]::Replace($staged, $AgentExe, "$AgentExe.previous")
    } else { [IO.File]::Move($staged, $AgentExe) }
    $replaced = $true
    $script:AgentLauncher = $null
    $script:AgentVersionProbe = $null
    if ((Get-FileHash -LiteralPath $AgentExe -Algorithm SHA256).Hash.ToLowerInvariant() -ne $binWant) {
      throw 'Installed Agent digest read-back failed.'
    }
    if ((Get-AgentBinaryVersion) -ne $version) { throw 'Installed Agent version read-back failed.' }
    Set-Content -Path (Join-Path $distDir 'agent.version') -Value $version -Encoding ASCII
    $script:AgentBinaryOk = $true
    $script:AgentUpdateOutcome = 'updated'
    Write-Host "the licence Agent $version is installed."
    if ($have -and $have -ne $version) { Write-Host "  (replaced $have)" }
    return $true
  } catch {
    $script:AgentBinaryError = $_.Exception.Message
    if ($replaced) {
      try {
        if ($hadExisting) {
          [IO.File]::Replace("$AgentExe.previous", $AgentExe, [NullString]::Value)
        } else {
          # No previous installation: remove the rejected EXE from the active path.
          [IO.File]::Move($AgentExe, $staged)
        }
      } catch {
        $script:AgentBinaryError += " Rollback failed: $($_.Exception.Message)"
      }
      $script:AgentLauncher = $null
      $script:AgentVersionProbe = $null
    }
    $script:AgentBinaryOk = $false
    return $false
  } finally {
    if ($staged -and (Test-Path -LiteralPath $staged)) { Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue }
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
  }
}

# The published script is fetched even when a copy is already installed: a fix
# that lands in the Agent (a server address, a new call) must reach a machine that
# still holds the older file, which the previous early return made impossible.
# Nothing is overwritten unless the published AGENT_VERSION is strictly greater,
# and a failed download leaves the installed copy working.
function Install-AgentScript {
  $local = Get-AgentFileVersion $AgentPy
  try {
    New-Item -ItemType Directory -Force $AgentDir | Out-Null
    # The published bytes, landed as bytes. .Content is a decoded string that
    # still carries the file's own byte-order mark, and Set-Content then writes
    # another one in front of it - the file arrived with two, which is what made
    # the menu greet the customer with "The term '?# Mapsim BOT...' is not
    # recognized" instead of a menu.
    $tmp = "$AgentPy.new"
    Invoke-WebRequest -Uri (Get-PinnedUrl $AgentPath) -OutFile $tmp -TimeoutSec 30 -UseBasicParsing
    $text = ''
    try { $text = [IO.File]::ReadAllText($tmp, [Text.Encoding]::UTF8) } catch { }
    if (-not $text -or $text -notmatch 'AGENT_VERSION') {
      Remove-Item $tmp -Force -ErrorAction SilentlyContinue
      throw 'the downloaded file is not the licence Agent.'
    }
    $remote = ''
    if ($text -match '(?m)^\s*AGENT_VERSION\s*=\s*"([0-9][0-9.]*)"') { $remote = $Matches[1] }
    # same number, older copy, or no version in the published file: keep what is
    # installed and touch nothing.
    if ($local -and (-not $remote -or -not (Test-NewerDashboardVersion $remote $local))) {
      Remove-Item $tmp -Force -ErrorAction SilentlyContinue
      return $true
    }
    Move-Item -Force $tmp $AgentPy
    Write-Host 'the licence Agent script was downloaded.'
    if ($local) { Write-Host "  (replaced $local with $remote)" }
    return $true
  } catch {
    if (Test-AgentPresent) {
      Write-MapsimError "warning: the licence Agent could not be refreshed - $($_.Exception.Message)" 'WARN'
      Write-Host 'the installed copy keeps working.' -ForegroundColor Yellow
      return $true
    }
    Write-MapsimError "error: the licence Agent could not be installed - $($_.Exception.Message)"
    Write-Host 'hint: check the internet, then try again; the dashboard is not affected.' -ForegroundColor Yellow
    return $false
  }
}

# The standalone binary first, the script only when there is no binary to install.
# An install that ends on the script route says so and says why, because that
# route needs Python 3 - the dependency the standalone build exists to remove.
function Install-Agent([switch]$Force) {
  $ok = Install-AgentBinary -Force:$Force
  if (-not $ok) {
    $why = $script:AgentBinaryError
    if (-not $why) { $why = 'the standalone Agent could not be installed.' }
    Write-MapsimError "warning: $why" 'WARN'
    if ((Test-Path $AgentExe) -and (Get-AgentBinaryVersion)) {
      $script:AgentUpdateOutcome = 'retained-existing'
      Write-Host 'Agent update was not applied; the existing standalone version is retained.'
      $ok = $true
    } else {
      Write-Host 'the Agent script is used instead - it needs Python 3 on this machine.'
      $ok = Install-AgentScript
      $script:AgentUpdateOutcome = 'script-fallback'
    }
  }
  if ($ok) {
    $script:AgentLauncher = $null
    if (-not (Sync-AgentTask -Quiet -ExistingOnly)) {
      Write-MapsimError 'The existing Agent renewal task could not be reconciled.' 'WARN'
    }
  }
  return [bool]$ok
}

function Update-AgentComponent {
  if (-not (Test-AgentPresent)) { return }
  try {
    $null = Install-Agent -Force
    Write-UpdateLog "Agent update outcome: $script:AgentUpdateOutcome"
  } catch { Write-MapsimError "Agent update failed: $($_.Exception.Message)" 'WARN' }
}

# A real Python 3, never the Microsoft Store alias. `Get-Command python` answers
# with the App Execution Alias under WindowsApps on a normal Windows 11 machine:
# that path is a reparse stub whose target moves with the Store install and which
# stops existing when the alias is switched off, so a background task pointing at
# it is a task that can die with nobody watching. The per-user install under
# %LOCALAPPDATA%\Python is the first choice, the `py` launcher second, and PATH
# last and only when it does not resolve to WindowsApps. Each candidate is asked
# for its major version, so a stub that answers nothing is skipped instead of
# being handed to the Agent.
function Get-PythonExe {
  $seen = @{}
  $candidates = @()
  foreach ($root in @("$env:LOCALAPPDATA\Python", $env:ProgramFiles, ${env:ProgramFiles(x86)})) {
    if (-not $root -or -not (Test-Path $root)) { continue }
    foreach ($pattern in @('python.exe', 'Python*\python.exe', 'python*\python.exe')) {
      Get-ChildItem -Path (Join-Path $root $pattern) -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch 'WindowsApps' } |
        Sort-Object FullName -Descending |
        ForEach-Object { $candidates += @{ File = $_.FullName; Args = @() } }
    }
  }
  $py = Get-Command py.exe -ErrorAction SilentlyContinue
  if ($py) { $candidates += @{ File = $py.Source; Args = @('-3') } }
  foreach ($name in @('python.exe', 'python3.exe')) {
    $hit = Get-Command $name -ErrorAction SilentlyContinue
    if ($hit -and $hit.Source -and $hit.Source -notmatch 'WindowsApps') {
      $candidates += @{ File = $hit.Source; Args = @() }
    }
  }
  foreach ($c in $candidates) {
    if ($seen[$c.File]) { continue }
    $seen[$c.File] = $true
    $version = (& $c.File @($c.Args) '-c' 'import sys;print(sys.version_info[0])' 2>$null | Out-String).Trim()
    if ($LASTEXITCODE -eq 0 -and $version -eq '3') { return $c }
  }
  return $null
}

# What runs the Agent. A standalone binary in agent\dist is the answer whenever
# one exists, so an interpreter is never in the chain. A machine that only has the
# script and no Python is the broken case this function used to report as the
# customer's problem - it now tries to install the published binary first, once per
# window, and only then says what is missing.
function Get-AgentLauncher([switch]$Quiet) {
  # The cache is only trusted while the file it names still exists: an upgrade that
  # replaces agent\dist mid-window must not leave the rest of the screen calling a
  # path that has been deleted.
  if (Test-Path $AgentExe) {
    $script:AgentLauncher = @{ File = $AgentExe; Args = @() }
    return $script:AgentLauncher
  }
  if ($script:AgentLauncher -and (Test-Path $AgentPy) -and (Test-Path $script:AgentLauncher.File)) { return $script:AgentLauncher }
  $script:AgentLauncher = $null
  if ((Test-Path $AgentPy) -and -not (Get-PythonExe)) {
    if (Install-AgentBinary -and (Test-Path $AgentExe)) {
      $script:AgentLauncher = @{ File = $AgentExe; Args = @() }
      return $script:AgentLauncher
    }
  }
  if (-not (Test-Path $AgentPy)) {
    if (-not $Quiet) {
      Write-Host 'the licence Agent is not installed yet.'
      Write-Host 'choose 2 or activate once - the menu downloads it automatically.'
    }
    return $null
  }
  $python = Get-PythonExe
  if (-not $python) {
    if (-not $Quiet) {
      Write-MapsimError 'error: only the Agent script is installed and this Windows has no Python 3.'
      if ($script:AgentBinaryError) {
        Write-Host ((Find-FaText 'reason:') + ' ' + (Find-FaText $script:AgentBinaryError)) -ForegroundColor Yellow
      }
      Write-Host 'the standalone Agent needs no Python - run the licence install again once GitHub is reachable.' -ForegroundColor Yellow
    }
    return $null
  }
  $script:AgentLauncher = @{ File = $python.File; Args = @($python.Args) + @($AgentPy) }
  return $script:AgentLauncher
}

# The output is captured and re-printed on purpose: in the Persian window a
# child process writes to a console nobody can see, so the same lines must go
# through Write-Host to reach the page. The Agent prints key=value and this menu
# never reformats it - that contract is older than this window.
function Invoke-Agent([string[]]$Arguments, [switch]$Capture, [string]$Stdin) {
  $script:AgentOutput = ''
  $launcher = Get-AgentLauncher
  if (-not $launcher) { return 1 }
  $all = @($launcher.Args) + $Arguments
  # A secret enters the child through its standard input, never through its
  # command line: argv is readable by every other process on the machine (WMI,
  # task manager, any log that records process starts) and a serial that travels
  # there is copied wherever the OS keeps command lines. Piped text stays in this
  # process and the pipe buffer, and nothing writes it to disk.
  if ($PSBoundParameters.ContainsKey('Stdin')) {
    $text = ($Stdin | & $launcher.File @all 2>&1 | Out-String)
  }
  else {
    $text = (& $launcher.File @all 2>&1 | Out-String)
  }
  $code = $LASTEXITCODE
  foreach ($line in ($text -split "`r?`n")) {
    if ($line -ne '') { Write-Host $line }
  }
  # A refused folder carries its reason on the same key=value stream as the
  # fields, so the answer is kept when asked for instead of being parsed twice
  # from a screen that has already been printed.
  if ($Capture) { $script:AgentOutput = $text }
  $script:AgentSummary = $null
  $script:AgentFields = $null
  return $code
}

# The Agent answers `status` with one key=value pair per line. The licence
# screen reads eight of them and every call costs a Python start, so the whole
# answer is parsed once and cached; Invoke-Agent clears it after an action.
function Get-AgentFields {
  if ($script:AgentFields) { return $script:AgentFields }
  $fields = @{}
  # 1.9.0: ask the Agent even with no lease on disk. The state that matters most now is the
  # one the gate creates on purpose - a serial this machine kept and a lease it was refused -
  # and the refusal, the licence count and the evidence all live in the status answer.
  # device.json is what says this machine has ever been through an activation, so a fresh
  # install still pays nothing for the screen.
  if ((Test-Path $AgentLeaseFile) -or (Test-Path (Join-Path $LicenseDir 'device.json'))) {
    $launcher = Get-AgentLauncher -Quiet
    if ($launcher) {
      $all = @($launcher.Args) + @('status')
      $previous = $ErrorActionPreference
      # A rejected lease makes the Agent exit non-zero with the reason on
      # stderr. That answer is data here, not a reason to abort the menu.
      $ErrorActionPreference = 'Continue'
      try { $text = (& $launcher.File @all 2>&1 | Out-String) } finally { $ErrorActionPreference = $previous }
      foreach ($line in ($text -split "`r?`n")) {
        $at = $line.IndexOf('=')
        if ($at -gt 0) { $fields[$line.Substring(0, $at).Trim()] = $line.Substring($at + 1).Trim() }
      }
    }
  }
  $script:AgentFields = $fields
  return $fields
}

# The folder(s) the Agent copies the lease into. The count is what tells a
# customer whether the Expert can see the licence at all.
function Get-AgentTerminalCount {
  if (-not (Test-Path $AgentMql5File)) { return 0 }
  $lines = @(Get-Content -Path $AgentMql5File -ErrorAction SilentlyContinue | Where-Object { $_ -and $_.Trim() -ne '' })
  return $lines.Count
}

function Test-AgentSchedule {
  # `schtasks` prints "ERROR: The system cannot find the file specified" on a
  # machine without the task, and that banner used to land in the middle of the
  # licence screen as if the menu had broken. Both streams are swallowed here;
  # the exit code is the whole answer.
  $previous = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try { & schtasks.exe /Query /TN $AgentTaskName *> $null } finally { $ErrorActionPreference = $previous }
  return ($LASTEXITCODE -eq 0)
}

# One line for the submenu and the main frame, built from the same parse.
function Get-AgentSummary {
  if ($script:AgentSummary) { return $script:AgentSummary }
  if (-not (Test-Path $AgentLeaseFile)) {
    $script:AgentSummary = 'not activated'
    return $script:AgentSummary
  }
  $fields = Get-AgentFields
  $state = [string]$fields['status']
  if (-not $state) {
    $script:AgentSummary = 'not readable - the Agent is missing'
    return $script:AgentSummary
  }
  $summary = $state
  $product = [string]$fields['product']
  if ($product) { $summary = "$summary ($product)" }
  # `days_left` is the licence now, not the 72 h lease (Agent 2.2.0).
  $days = [string]$fields['days_left']
  if ($days -match '^\d+$') { $summary = "$summary, $days day(s) left" }
  $script:AgentSummary = $summary
  return $summary
}

function Show-AgentStatus {
  if (-not (Install-Agent)) { return }
  if (-not (Test-Path $AgentLeaseFile)) {
    Write-Host ''
    Write-Tag 'WARN' 'no licence on this machine yet - item 4 activates one.'
    Write-Hint 'the serial from the shop is the only thing you need.'
    Write-Host ''
    return
  }
  # This screen used to dump the Agent's raw key=value lines. Every field has a
  # label, a colour and a sentence now, because `days_source=lease` answers
  # nothing for a customer.
  $fields = Get-AgentFields
  $state = [string]$fields['status']
  $kind = 'FAIL'
  if ($state -eq 'ACTIVE') { $kind = 'OK' }
  elseif ($state -eq 'GRACE') { $kind = 'WARN' }
  if (-not $state) { $state = 'unknown' }

  $product = [string]$fields['product']
  if (-not $product) { $product = '-' }
  $licUtc = [string]$fields['license_expiry_utc']
  $licDays = [string]$fields['days_left']
  $leaseUtc = [string]$fields['lease_expiry_utc']
  $leaseDays = [string]$fields['lease_days']
  $graceUtc = [string]$fields['grace_until_utc']
  $agent = [string]$fields['agent']
  $device = [string]$fields['device']
  if (-not $device) { $device = '-' }
  $rights = @(([string]$fields['entitlements']) -split ',' | Where-Object { $_ -ne '' })
  $entry = @($rights | Where-Object { $_ -like 'ENTRY_*' }).Count
  $rightsText = "$($rights.Count) of 8"
  if ($entry -eq 0) { $rightsText = "$rightsText - no automatic entry" }

  $note = [string]$fields['warning']

  Write-Host ''
  Ui-Top
  Ui-Status 'Result' $kind $state
  Ui-Row 'Product' $product ($Cyan + $product + $NoColor)
  if ($licUtc -and $licUtc -ne '-') {
    $endPlain = "$licUtc UTC"
    if ($licDays -match '^\d+$') { $endPlain = "$endPlain  ($licDays day(s) left)" }
    Ui-Row 'Valid to' $endPlain ($(if ($kind -eq 'OK') { $Green } else { $Yellow }) + $endPlain + $NoColor)
  } else {
    Ui-Status 'Valid to' 'WARN' 'not in this lease yet - refresh the licence (item 7)'
  }
  if ($graceUtc -and $graceUtc -ne '-' -and $kind -ne 'OK') {
    Ui-Row 'Grace to' "$graceUtc UTC" ($Yellow + "$graceUtc UTC" + $NoColor)
  }
  # The lease is the renewal ticket, not the licence: it is printed small and
  # last, so nobody reads "2 days" as the end of what they paid for.
  if ($leaseUtc -and $leaseUtc -ne '-') {
    $leasePlain = "$leaseUtc UTC auto-renews"
    if ($leaseDays -match '^\d+$') { $leasePlain = "$leaseUtc UTC ($leaseDays day(s))" }
    Ui-Row 'Lease' $leasePlain ($(if ($leaseDays -eq '0') { $Yellow } else { $Green }) + $leasePlain + $NoColor)
  }
  Ui-Row 'Rights' $rightsText ($Cyan + $rightsText + $NoColor)
  Ui-Row 'Agent' $agent ($Cyan + $agent + $NoColor)
  Ui-Row 'Device' $device ($Cyan + $device + $NoColor)
  # 1.9.0: the account rows, from the same cached status answer. A licence that reads ACTIVE
  # while carrying no account is the case B-122 shipped, and until now nothing on this
  # screen said so.
  Add-AccountRows $fields
  if ($note) { Ui-Status 'Note' 'WARN' $note }
  Ui-Bottom
  Write-Host ''
}

# The folders the Agent has already recorded - one path per line in
# ea_mql5.txt. A machine that has one is asked before it is replaced.
function Get-AgentRecordedTerminals {
  if (-not (Test-Path $AgentMql5File)) { return @() }
  return @(Get-Content -Path $AgentMql5File -ErrorAction SilentlyContinue |
           Where-Object { $_ -and $_.Trim() -ne '' } |
           ForEach-Object { $_.Trim() })
}

# The Agent's own reason for refusing a folder, taken from its `message=` line.
# The Agent knows which folders it saw and what it looked for, so its sentence is
# better than anything this menu can guess from an exit code.
function Get-AgentMessage([string]$Text) {
  if (-not $Text) { return '' }
  $line = @($Text -split "`r?`n" | Where-Object { $_ -match '^message=' }) | Select-Object -First 1
  if (-not $line) { return '' }
  return ([string]$line).Substring('message='.Length).Trim()
}

# The Agent's own name for the refusal it just exited on, read from its `error=` line. An exit
# code says how a command ended; this says why, and reading the first as the second is B-130.
# The answer is empty when the stream carried no token, which tells the caller to stop short of
# any claim about what did or did not reach the licence server.
function Get-AgentError([string]$Text) {
  if (-not $Text) { return '' }
  $line = @($Text -split "`r?`n" | Where-Object { $_ -match '^error=' }) | Select-Object -First 1
  if (-not $line) { return '' }
  return ([string]$line).Substring('error='.Length).Trim().ToUpperInvariant()
}

# ---------------------------------------------------------------- account gate (1.9.0)
# Agent 2.4.0 prints what this machine can PROVE about the trading account, and this menu is
# the layer that has to say something about it. B-125 is the defect being closed: an account
# refusal used to arrive here as exit 16, the customer was told his licence had moved to
# another computer, and he went to the wrong self-service page and then to a support ticket
# for something his own account page solves. Six answers that were one are separated below,
# each with the step he can take himself (brief S6.5).

# One parser for every key=value stream the Agent writes. activate, refresh, status and
# account-evidence print the same account_* fields on purpose, so the menu must never have
# to learn two spellings of one fact.
function Get-AgentEvidence([string]$Text) {
  $fields = @{}
  foreach ($line in ([string]$Text -split "`r?`n")) {
    $at = $line.IndexOf('=')
    if ($at -gt 0) { $fields[$line.Substring(0, $at).Trim()] = $line.Substring($at + 1).Trim() }
  }
  return $fields
}

# Runs the Agent and keeps the answer instead of printing it. The evidence block becomes
# labelled rows below, and dumping the raw stream on top of them would put
# account_candidate=1|C:\...\MQL5|8000123|42|fresh in front of a Persian customer as his
# only clue, which is not an answer to anything.
function Invoke-AgentSilent([string[]]$Arguments) {
  $launcher = Get-AgentLauncher -Quiet
  if (-not $launcher) { return '' }
  $previous = $ErrorActionPreference
  # A machine that cannot answer exits non-zero with the reason on the same stream. That is
  # data for the caller here, not a reason to abort the menu.
  $ErrorActionPreference = 'Continue'
  try { return (& $launcher.File (@($launcher.Args) + $Arguments) 2>&1 | Out-String) }
  finally { $ErrorActionPreference = $previous }
}

# A state word is not a sentence. Each of these says what the menu makes of it, because
# account_state=stale printed on its own tells a customer nothing at all.
function Get-AccountStateNote([string]$State) {
  switch ($State) {
    'detected'  { return 'the EA reported this account while it was fresh' }
    'stale'     { return 'the EA here has not reported it recently enough' }
    'missing'   { return 'no registered folder has written an account file yet' }
    'ambiguous' { return 'two folders disagree, so neither one is safe to pick' }
    'unknown'   { return 'the folder named here reports no trading account' }
    'invalid'   { return 'the account evidence here could not be read' }
    default     { return '' }
  }
}

# The account rows, printed inside whatever frame the caller already opened: the licence
# detail (item 2) and the evidence screen (item 10) share this, so the two can never
# disagree about what one state word is worth.
# Two facts, two rows. What the licence is REGISTERED for and what this machine can PROVE
# today are kept apart exactly as the Agent keeps them apart (lease_account versus
# account_login): collapse them and "register your account" becomes the same screen as
# "you chose the wrong folder", and those are two different pages of the portal.
function Add-AccountRows($Fields) {
  $state = [string]$Fields['account_state']
  if (-not $state) { $state = 'unknown' }
  $login = [string]$Fields['account_login']
  $bound = [string]$Fields['lease_account']
  if ($bound -eq '-') { $bound = '' }
  $kind = 'WARN'
  if ($state -eq 'detected' -and $login) { $kind = 'OK' }
  if ($state -eq 'ambiguous' -or $state -eq 'invalid') { $kind = 'FAIL' }
  if ($bound) {
    Ui-Row 'Licence account' $bound ($Cyan + $bound + $NoColor)
  }
  else {
    Ui-Status 'Licence account' 'WARN' 'not bound yet - this licence names no trading account'
  }
  if ($login) {
    Ui-Status 'Detected account' $kind "$login ($state)"
  }
  else {
    Ui-Status 'Detected account' $kind (Get-AccountStateNote $state)
  }
  $broker = [string]$Fields['account_broker']
  if ($broker) { Ui-Row 'Broker' $broker ($Cyan + $broker + $NoColor) }
  $age = [string]$Fields['account_age']
  if ($login -and $age -match '^\d+$') { Ui-Row 'Evidence age' "$age s" ($Cyan + "$age s" + $NoColor) }
  $gate = [string]$Fields['gate_signed']
  if ($gate -and $gate -ne '-') {
    # 1 means this lease was signed with the account rule written on it; 0 means the server
    # said it does not apply. Neither is a fault, so neither is printed red, and - (a server
    # older than the rule) never reaches this row at all.
    Ui-Row 'Account rule' $(if ($gate -eq '1') { 'this lease carries the account binding' } else { 'the server says this licence is exempt' }) ''
  }
  $held = [string]$Fields['licences']
  if ($held -match '^\d+$' -and [int]$held -gt 1) {
    Ui-Status 'Licences here' 'WARN' "$held licences are stored on this machine"
  }
  $refusal = [string]$Fields['refusal']
  if ($refusal) {
    # The server's own answer outlived the process that received it, so an operator opening
    # this screen tomorrow reads the same refusal the customer saw at the till.
    Ui-Status 'Last refusal' 'FAIL' $refusal
    $why = [string]$Fields['refusal_message']
    if ($why) { Ui-Row 'Refusal note' $why ($Yellow + $why + $NoColor) }
  }
}

# Item 10: what this machine can prove about the trading account, offline. Nothing is sent
# and nothing is written, so a technician can open it in the middle of an incident without
# changing the licence (brief S7.2 steps 1-4 belong here, not only inside activation).
function Show-AccountEvidence {
  if (-not (Install-Agent)) { return }
  $text = Invoke-AgentSilent @('account-evidence')
  $fields = Get-AgentEvidence $text
  if (-not $fields.Count) {
    Write-Tag 'FAIL' 'the licence Agent could not read this machine.'
    return
  }
  Write-Host ''
  Ui-Top
  Add-AccountRows $fields
  Ui-Bottom
  $note = [string]$fields['account_note']
  if ($note) { Write-Hint $note }
  $rows = @($text -split "`r?`n" | Where-Object { $_ -like 'account_candidate=*' })
  if ($rows.Count -gt 0) {
    Write-Host ''
    Write-Host ((Find-FaText 'the folders this machine can read an account from:')) -ForegroundColor Cyan
    foreach ($row in $rows) {
      $bits = @(([string]$row).Substring('account_candidate='.Length) -split '\|')
      $who = [string]$bits[2]
      if (-not $who) { $who = 'no account' }
      Write-Host ('   ' + [string]$bits[0] + ') ' + [string]$bits[1] + '  ->  ' + $who + '  (' + [string]$bits[3] + ' s, ' + [string]$bits[4] + ')')
    }
    if ($rows.Count -gt 1) {
      Write-Hint 'if two lines disagree, register the folder you trade on (item 3) and pick it here (item 10).'
    }
  }
}

# The broker half of the pair. The server refuses a number with no broker
# (reason=broker_missing), so a manual entry asks for both halves and says why it is asking.
function Read-AgentBroker {
  $b = Read-Host 'broker / server name as MetaTrader shows it (Enter = skip)'
  return [string]$b
}

# S7.2 steps 5 and 6, in the menu's own window. The Agent skips its console question when a
# caller pipes standard input - there is nobody at that stdin - so the control centre is the
# layer that asks, and it asks BEFORE anything is sent: the number agreed here is the number
# the licence is enforced against for the whole of its term (B-122).
# Returns @{ Go; Login; Broker; Terminal }. An empty Login is not "send nothing": it means
# send what the machine detected and let the server decide (brief S6.1).
function Read-AgentAccount($Fields, [string]$Text) {
  $answer = @{ Go = $true; Login = ''; Broker = ''; Terminal = '' }
  $state = [string]$Fields['account_state']
  $login = [string]$Fields['account_login']
  $broker = [string]$Fields['account_broker']

  if ($state -eq 'ambiguous') {
    # The Agent has already refused to pick (that refusal is exit 19). A folder can be named
    # here, and a number typed here outranks every folder - step 6 is the customer's own word
    # against our evidence, and it is the only thing that can resolve a folder list he
    # recognises and we cannot.
    Write-Host ''
    Write-Hint 'this machine cannot tell which MetaTrader folder to read - name one, or type the account number itself.'
    $rows = @($Text -split "`r?`n" | Where-Object { $_ -like 'account_candidate=*' })
    foreach ($row in $rows) {
      $bits = @(([string]$row).Substring('account_candidate='.Length) -split '\|')
      Write-Host ('   ' + [string]$bits[0] + ') ' + [string]$bits[1] + '  ->  ' + [string]$bits[2])
    }
    $pick = Read-Host 'folder number from the list above, or the account number (Enter = stop)'
    if (-not $pick) { $answer.Go = $false; return $answer }
    $index = 0
    if (([int]::TryParse($pick, [ref]$index)) -and ($index -ge 1) -and ($index -le $rows.Count)) {
      $hit = @($rows | Where-Object { $_ -like ('account_candidate=' + $index + '|*') } | Select-Object -First 1)
      if (-not $hit) {
        Write-Tag 'WARN' 'that number is not in the list - nothing was chosen.'
        $answer.Go = $false
        return $answer
      }
      $answer.Terminal = ([string]$hit[0] -split '\|')[1]
      return $answer
    }
    # An account number is four digits or more; a folder index never is. Anything shorter,
    # or anything with letters in it, is refused here rather than sent: a typo bound to the
    # licence stays bound to it for the whole of the paid term (B-122).
    if ($pick -match '^\d{4,}$') {
      $answer.Login = [string]$pick
      if (-not $broker) { $answer.Broker = Read-AgentBroker }
      return $answer
    }
    Write-Tag 'WARN' 'that is neither a folder number from the list nor an account number - nothing was chosen.'
    $answer.Go = $false
    return $answer
  }

  if (-not $login) {
    # Nothing was detected. The account may already be registered on the portal - which is
    # the state the gate exists to encourage - and stopping here would be this menu deciding
    # a question the server answers better. So say what will happen, and let him choose.
    Write-Host ''
    Write-Tag 'WARN' (Get-AccountStateNote $state)
    $a = Read-Default 'no account was detected on this machine - type the account number yourself? (y/n)' 'n'
    if ($a -ne 'y') {
      Write-Hint 'the licence is kept on this machine; the hourly check will activate it as soon as the account is registered.'
      return $answer
    }
    $typed = Read-Host 'trading account number as MetaTrader shows it'
    if (-not $typed) {
      Write-Tag 'WARN' 'no number was typed - the licence server will answer for this machine.'
      return $answer
    }
    $answer.Login = [string]$typed
    if (-not $broker) { $answer.Broker = Read-AgentBroker }
    return $answer
  }

  Write-Host ''
  $ok = Read-Default "this licence will be bound to account $login - is that correct? (y/n)" 'y'
  if ($ok -eq 'y') { return $answer }
  $typed = Read-Host 'the account number to use instead (Enter = stop, nothing is sent)'
  if (-not $typed) { $answer.Go = $false; return $answer }
  $answer.Login = [string]$typed
  if (-not $broker) { $answer.Broker = Read-AgentBroker }
  return $answer
}

# The one place the four account answers are written, because the same refusal arrives from
# activate, from refresh and from the bootstrap retry, and three copies of four sentences is
# how two of them end up disagreeing. B-125 is the rule this enforces: an account problem is
# never described as a device problem. Returns $true when it spoke, so the caller can leave
# everything else to the default branch.
function Write-AccountGateNote([int]$Code) {
  switch ($Code) {
    14 {
      # B-130: exit 14 is not one event. The Agent reaches it from four local stops that never
      # open a socket, from a 401 or 422 answer of the licence server, and from a lease it was
      # handed and refused to write. Only the first group may be reported as "nothing was sent":
      # saying it to a customer whose refusal came back from the server sends him to the wrong
      # page, so the branch reads the Agent's own token. A stream that names nothing takes the
      # server wording, which is the one that never claims a network call did not happen.
      $stopped = @('ACCOUNT_DECLINED', 'ACCOUNT_INVALID', 'TERMINAL_NOT_FOUND', 'BAD_CONFIG')
      if ($stopped -contains (Get-AgentError $script:AgentOutput)) {
        Write-Tag 'FAIL' 'activation stopped on this machine - nothing was sent to the licence server.'
        Write-Hint 'the line above names the account and the reason; the account evidence (item 10) shows what this machine can read.'
      }
      else {
        Write-Tag 'FAIL' 'the licence server refused this request - no lease was written on this machine.'
        Write-Hint 'the line above is the reason the licence server gave; nothing was written on this machine and the licence itself is unchanged.'
      }
      return $true
    }
    17 {
      Write-Tag 'FAIL' 'this licence has no trading account on record, so the server will not sign a lease that can open new trades.'
      Write-Hint 'register the account on your MAPSIM account page, then refresh it here (item 4) - the serial stays on this machine, you do not need it again.'
      Write-Hint 'nothing was spent and nothing was locked: the licence itself is unchanged while it waits.'
      return $true
    }
    18 {
      Write-Tag 'FAIL' 'the account this licence is bound to is not the one this MetaTrader is running on.'
      Write-Hint 'check which folder you trade on (item 10); if you really moved to another account, change it yourself on your account page - one change per paid term.'
      Write-Hint 'this is not a device problem, so there is nothing for support to move. The current lease keeps working until its own expiry.'
      return $true
    }
    19 {
      Write-Tag 'FAIL' 'two MetaTrader folders on this machine report different accounts, so nothing could be chosen safely.'
      Write-Hint 'register the folder you trade on (item 3), or run the account evidence (item 10) and pick one of them.'
      return $true
    }
  }
  return $false
}

# Ask the customer for the MQL5 folder: a number from the list this machine can
# see, or any path he can copy out of MetaTrader (File -> Open Data Folder).
# The typed text is only a proposal: the Agent maps a Windows path, completes a
# folder that holds MQL5 and refuses a tree that is not a terminal, so nothing
# wrong is stored here.
# Returns @{ Kind = 'path'|'back'|'search'; Value = <text> }.
function Read-AgentMql5Folder {
  # A folder that already receives the lease comes first: on a machine with two
  # terminals that is the one the Expert is attached to.
  $list = @(Find-Mql5Folders |
            Sort-Object @{ Expression = { if (Test-Path (Join-Path $_ 'Files\MapsimLive')) { 0 } else { 1 } } },
                        @{ Expression = { [string]$_ } })
  if ($list.Count -gt 0) {
    Write-Host 'MetaTrader 5 folders found on this computer:'
    for ($i = 0; $i -lt $list.Count; $i++) {
      Write-Host ("  {0}) {1}" -f ($i + 1), $list[$i])
    }
  }
  Write-Hint 'example: C:\Users\<you>\AppData\Roaming\MetaQuotes\Terminal\<terminal-id>\MQL5'
  $answer = [string](Read-Host 'pick a number, or paste the folder (Enter = search again, 0 = back)')
  $answer = $answer.Trim().Trim('"').Trim("'")
  if (-not $answer) { return @{ Kind = 'search'; Value = '' } }
  if ($answer.ToLower() -in @('0', 'b', 'back', 'q')) { return @{ Kind = 'back'; Value = '' } }
  if ($answer -match '^\d+$') {
    $index = [int]$answer
    if ($index -ge 1 -and $index -le $list.Count) { return @{ Kind = 'path'; Value = [string]$list[$index - 1] } }
  }
  return @{ Kind = 'path'; Value = $answer }
}

# Register the MQL5 folder. Without it in ea_mql5.txt the lease has nowhere to
# go and the Expert only ever sees NO_LEASE - it is a missing path, not a bad
# licence.
#
# 1.5.1: the automatic search runs first, and when it finds nothing the customer
# names the folder himself - a number from the list above, or any path he can
# copy out of MetaTrader. A wrong folder used to be stored without a word and
# failed hours later inside the terminal, far from the person who typed it; now
# the Agent's own reason is printed and he is asked again, up to three times.
function Register-AgentTerminal([string]$Target) {
  if (-not (Install-Agent)) { return $false }
  if (-not $Target) { Write-Host 'the EA reads the licence from <MQL5>\Files\MapsimLive.' }
  $recorded = @(Get-AgentRecordedTerminals)
  if ($recorded.Count -gt 0) {
    Write-Host 'registered now:'
    foreach ($line in $recorded) { Write-Host "  $line" -ForegroundColor Cyan }
  }
  for ($attempt = 1; $attempt -le 3; $attempt++) {
    $path = $Target
    # After a refusal the customer is asked, and a machine that already has a
    # folder registered is asked too: a search cannot pick between two
    # terminals, and silently replacing a working entry is worse than asking.
    if (($attempt -gt 1) -or ((-not $path) -and ($recorded.Count -gt 0))) {
      $pick = Read-AgentMql5Folder
      if ($pick.Kind -eq 'back') { Write-Hint 'back.'; return $false }
      if ($pick.Kind -eq 'search') { $path = '' } else { $path = $pick.Value }
    }
    $call = @('link-terminal')
    if ($path) { $call += @('--path', $path) }
    else { Write-Host 'looking for the MetaTrader 5 folder ...' }
    $code = Invoke-Agent $call -Capture
    if ($code -eq 0) {
      Write-Tag 'OK' 'the MetaTrader folder is registered - the Expert can read the licence now.'
      if (-not $path) {
        Write-Hint 'if that is not your MetaTrader 5, choose this item again and name the folder yourself.'
      }
      return $true
    }
    $reason = Get-AgentMessage $script:AgentOutput
    if ($reason) { Write-Hint ((Find-FaText 'reason:') + ' ' + $reason) }
    if ($attempt -ge 3) { break }
    Write-Tag 'WARN' 'that folder was not registered - name another one.'
  }
  Write-Tag 'WARN' 'the MetaTrader folder was not registered - the Expert reads no licence without it.'
  Write-Hint 'hint: open MetaTrader 5 once, then choose this item again and give the folder that contains MQL5.'
  return $false
}

function Activate-Agent {
  if (-not (Install-Agent)) { return }
  if (-not (Test-Path $AgentLeaseFile)) {
    # Order matters the first time: a lease with no terminal path is a licence
    # the EA cannot see.
    Write-Host ''
    Write-Hint 'step 1 of 2: tell the Agent where MetaTrader keeps its files.'
    if (-not (Register-AgentTerminal '')) {
      $a = Read-Default 'continue with the activation anyway? (y/n)' 'n'
      if ($a -ne 'y') { return }
    }
  }
  Write-Host ''
  Write-Hint 'step 2 of 2: paste the serial exactly as the shop sent it.'
  $serial = Read-Host 'licence serial (MAPSIM-XXXX-XXXX-XXXX-XXXX)'
  if (-not $serial) { Write-Tag 'WARN' 'no serial was entered - nothing was changed.'; return }
  # No --product: the serial decides which product was bought (D-68), so this
  # one menu activates the assistant and the full licence alike.
  #
  # The serial is piped to the Agent, not passed to it: `activate` reads standard
  # input when --serial is omitted (cmd_activate in the Agent). An argument would
  # put the licence into the process command line, which every other program on
  # this machine can read and which Windows copies into its process-creation
  # logging; a clipboard step would put it somewhere the user cannot see either.
  # Step 1-4 of S7.2 happen here, before the serial is spent: the account this machine can
  # prove is read offline, shown, and agreed. Running the activation to find out what the
  # machine would report is precisely how B-123 bound a licence to whichever snapshot.json
  # had been touched last, and B-122 let it through.
  $evText = Invoke-AgentSilent @('account-evidence')
  $ev = Get-AgentEvidence $evText
  if ($ev.Count) {
    Write-Host ''
    Ui-Top
    Add-AccountRows $ev
    Ui-Bottom
    $evNote = [string]$ev['account_note']
    if ($evNote) { Write-Hint $evNote }
  }
  $choice = Read-AgentAccount $ev $evText
  if (-not $choice.Go) {
    Write-Tag 'WARN' 'nothing was sent to the licence server - the licence was not changed.'
    return
  }
  $call = @('activate', '--yes')
  if ($choice.Login) { $call += @('--login', $choice.Login) }
  if ($choice.Broker) { $call += @('--broker', $choice.Broker) }
  if ($choice.Terminal) { $call += @('--terminal', $choice.Terminal) }
  # --yes is not a shortcut around the agreement: the question was just asked in this window,
  # in the customer's own language, and the Agent skips its console prompt for a piped stdin
  # anyway. Passing it records that a person was asked on the command that carries the
  # consequence.
  #
  # The account number travels as an argument while the serial travels as a pipe, and the
  # difference is deliberate: the serial is the credential every other process on this
  # machine can read out of a command line, whereas this number was just printed on the
  # screen, is stored in the clear inside the lease, and is what he types into the portal.
  $code = Invoke-Agent $call -Stdin $serial -Capture
  $serial = $null
  switch ($code) {
    0  { Write-Tag 'OK' 'the serial was accepted by the licence server.' }
    10 { Write-Tag 'FAIL' 'that serial is not valid - check for a typo in what you pasted.' }
    11 { Write-Tag 'FAIL' 'this serial was already used - ask support to move it to this machine.' }
    12 { Write-Tag 'FAIL' 'this machine could not be identified - send the device identity (item 6) to support.' }
    13 { Write-Tag 'FAIL' 'the licence server could not be reached - check the internet and try again.' }
    14 { $null = Write-AccountGateNote 14 }
    15 { Write-Tag 'FAIL' 'this licence is revoked or suspended - contact support.' }
    16 { Write-Tag 'FAIL' 'this licence belongs to another machine - ask support to move it.' }
    17 { $null = Write-AccountGateNote 17 }
    18 { $null = Write-AccountGateNote 18 }
    19 { $null = Write-AccountGateNote 19 }
    default { Write-Tag 'FAIL' "activation failed (code $code)." }
  }
  if ($code -eq 0) {
    # Zero only says the Agent finished. Whether this machine now holds a licence,
    # and whether the Expert can see it, is read back from the Agent's own answer -
    # the same `status` the licence screen shows - instead of being assumed from an
    # exit code. This is the difference between "the serial worked" and a claim
    # about the state of the installation, and only the second one is worth
    # printing after a purchase.
    $fields = Get-AgentFields
    $state = [string]$fields['status']
    $folders = 0
    [void][int]::TryParse([string]$fields['terminals'], [ref]$folders)
    if (($state -eq 'ACTIVE' -or $state -eq 'GRACE') -and $folders -gt 0) {
      Write-Tag 'OK' "the licence is verified on this machine and $folders MetaTrader folder(s) receive it."
    }
    elseif ($state -eq 'ACTIVE' -or $state -eq 'GRACE') {
      Write-Tag 'WARN' 'the licence is active but no MetaTrader folder receives it yet - register the folder (item 3).'
    }
    elseif ($state) {
      Write-Tag 'WARN' "the serial was accepted but the licence reads $state - refresh it (item 4)."
    }
    else {
      Write-Tag 'WARN' 'the licence could not be read back - open the licence detail (item 2).'
    }
    Write-Host ''
    Write-Hint 'next, in MetaTrader 5:'
    Write-Hint '  1  open the chart you trade on'
    Write-Hint '  2  attach Mapsim_Assistance_Bot and allow DLL imports'
    # The same serial now covers the dashboard: it reads the same lease.
    Write-Hint 'the same serial opens the dashboard - start it from the main menu (2).'
  }
  # S7.4: the hourly check is installed whatever the activation did, because the refusal this
  # release produces on purpose - ACCOUNT_REQUIRED - is exactly the state that has to retry
  # by itself. The serial is kept (B-124), the account may be registered an hour from now,
  # and the next run binds the licence without anyone touching this machine. Installing the
  # task only after a success would leave the one machine that has to wait with nothing
  # waiting for it, and the sentence below says "checks", never "activated".
  if (Sync-AgentTask -Quiet) {
    Write-Hint 'this machine now checks the licence every hour by itself.'
  }
  else {
    Write-Hint 'automatic refresh is not installed on this machine - item 7 turns it on.'
  }
}

function Update-AgentLease {
  if (-not (Install-Agent)) { return }
  $code = Invoke-Agent @('refresh', '--force') -Capture
  switch ($code) {
    0  {
      Write-Tag 'OK' 'the licence was refreshed.'
      $fields = Get-AgentFields
      $licUtc = [string]$fields['license_expiry_utc']
      if ($licUtc -and $licUtc -ne '-') { Write-Hint "valid until $licUtc UTC." }
      # Renewal reaches the dashboard by itself: it reads the same lease.
      Write-Hint 'the dashboard reads the same licence - nothing else to renew.'
    }
    13 { Write-Tag 'FAIL' 'the licence server could not be reached - check the internet.'
         Write-Hint 'the Expert keeps working while the current lease lasts.' }
    14 { $null = Write-AccountGateNote 14 }
    15 { Write-Tag 'FAIL' 'this licence is revoked or suspended - contact support.' }
    16 { Write-Tag 'FAIL' 'this licence belongs to another machine - ask support to move it.' }
    17 { $null = Write-AccountGateNote 17 }
    18 { $null = Write-AccountGateNote 18 }
    19 { $null = Write-AccountGateNote 19 }
    10 { Write-Tag 'FAIL' 'no serial is stored here - the licence was removed on this machine.'
         Write-Hint 'activate it again (item 1) with the serial you bought; the device is already registered, so it reuses it.' }
    11 { Write-Tag 'FAIL' 'this serial has already been consumed - use the licence you own, or contact support.' }
    12 { Write-Tag 'FAIL' 'this machine was refused by the licence server - send the device identity (item 6) to support.' }
    default { Write-Tag 'FAIL' "refresh failed (code $code)." }
  }
  # 1.9.0 (B-124): a refused refresh is the retry, not the end of it. Agent 2.4.0 keeps the
  # serial when the server refuses an activation, and a refresh with a serial and no lease
  # runs the activation again - so registering the account on the portal and pressing this
  # item once is the whole repair. Nothing here asks him for the purchase mail.
  if (($code -eq 17 -or $code -eq 18 -or $code -eq 19 -or $code -eq 14) -and (Test-Path $AgentLeaseFile)) {
    Write-Hint 'nothing was lost: fix the account and refresh again (item 4) - the serial is not asked for a second time.'
  }
  if ($code -eq 17 -or $code -eq 18 -or $code -eq 19 -or $code -eq 14) { $null = Sync-AgentTask -Quiet }
}

function Test-AgentLease {
  if (-not (Install-Agent)) { return }
  $code = Invoke-Agent @('verify')
  if ($code -eq 0) { Write-Tag 'OK' 'the licence on this machine is valid - no internet needed.' }
  else {
    Write-Tag 'FAIL' 'the licence on this machine is not valid - the reason is printed above.'
    Write-Hint 'refresh it (item 4); if it stays red, send item 6 to support.'
  }
}

function Show-AgentDevice {
  if (-not (Install-Agent)) { return }
  Write-Host ''
  $null = Invoke-Agent @('device-info')
  Write-Host ''
}

# What the hourly refresh must run. The standalone binary is the first choice: a
# scheduled task starts in a non-interactive session whose PATH is not what this
# window saw, where the Microsoft Store alias can be a reparse stub that stops
# existing, and where a failure has no console to show it in. A task pointed at
# python.exe is how a licence quietly stops being renewed.
function Get-AgentAction {
  if (Test-Path $AgentExe) { return @{ File = $AgentExe; Args = 'refresh' } }
  $launcher = Get-AgentLauncher -Quiet
  if (-not $launcher) { return $null }
  $lead = ($launcher.Args | ForEach-Object { '"{0}" ' -f $_ }) -join ''
  return @{ File = $launcher.File; Args = ($lead + 'refresh') }
}

# The command the installed task really runs, read back from its own definition.
# `schtasks /Query /FO LIST` omits the action; XML includes it. Namespace-independent
# XPath selects exactly one Exec action and InnerText decodes entities in its paths.
function Get-AgentTaskPaths {
  $answer = Invoke-AgentQuiet 'schtasks.exe' @('/Query', '/TN', $AgentTaskName, '/XML')
  if ($answer.Code -ne 0) { return $null }
  $command = ''
  $arguments = ''
  try {
    $xml = New-Object System.Xml.XmlDocument
    $xml.XmlResolver = $null
    $xml.LoadXml($answer.Text)
    $exec = $xml.SelectSingleNode('/*[local-name()="Task"]/*[local-name()="Actions"]/*[local-name()="Exec"]')
    if (-not $exec -or $exec.ParentNode.ChildNodes.Count -ne 1) { return $null }
    $command = $exec.SelectSingleNode('*[local-name()="Command"]').InnerText.Trim().Trim('"')
    $argsNode = $exec.SelectSingleNode('*[local-name()="Arguments"]')
    if ($argsNode) { $arguments = $argsNode.InnerText.Trim() }
  } catch { return $null }
  if (-not $command) { return $null }
  return @{ File = $command; Args = $arguments }
}

function New-AgentTask {
  $action = Get-AgentAction
  if (-not $action) {
    Write-MapsimError 'the licence Agent is not available - automatic refresh was not installed.' 'WARN'
    return $false
  }
  $target = '"{0}" {1}' -f $action.File, $action.Args
  $answer = Invoke-AgentQuiet 'schtasks.exe' @('/Create', '/SC', 'HOURLY', '/TN', $AgentTaskName, '/TR', $target, '/F')
  if ($answer.Code -ne 0) {
    Write-MapsimError 'the scheduled refresh could not be created.' 'WARN'
    return $false
  }
  $null = Clear-AgentTaskBatteryFlags $AgentTaskName
  return $true
}

# Create the refresh task, repair it, or leave it alone when it already starts the
# right file. Idempotent, because both the installer and the switch call it: an
# upgrade that moves the Agent from a script to a binary has to move the task with
# it, or the machine looks installed while nothing renews the licence.
function Sync-AgentTask([switch]$Quiet, [switch]$ExistingOnly) {
  $task = Get-ScheduledTask -TaskName $AgentTaskName -ErrorAction SilentlyContinue
  if ($ExistingOnly -and -not $task) { return $true }
  $action = Get-AgentAction
  if (-not $action) { return $false }
  $have = Get-AgentTaskPaths
  if ($have -and ($have.File -ieq [string]$action.File) -and ([string]$have.Args).Trim() -ceq ([string]$action.Args).Trim()) {
    if (-not $Quiet) { Write-Host 'Agent renewal action is configured; the schedule state is unchanged.' }
    return $true
  }
  if ($have -and -not $Quiet) {
    Write-Host "the refresh task starts a file that is no longer the Agent ($($have.File)) - fixing it."
  }
  if ($task) {
    try {
      $replacement = New-ScheduledTaskAction -Execute $action.File -Argument $action.Args
      $null = Set-ScheduledTask -TaskName $AgentTaskName -Action $replacement -ErrorAction Stop
    } catch { return $false }
  } elseif (-not (New-AgentTask)) { return $false }
  $readBack = Get-AgentTaskPaths
  if (-not $readBack -or $readBack.File -ine $action.File -or ([string]$readBack.Args).Trim() -cne ([string]$action.Args).Trim()) { return $false }
  if (-not $Quiet) { Write-Host 'Agent renewal action is configured; the schedule state is unchanged.' }
  return $true
}

function Toggle-AgentSchedule {
  # The same reason as Test-AgentSchedule: on a machine without the task,
  # schtasks answers with "ERROR: The system cannot find the file specified" on
  # stderr, and 2>&1 put that banner in the middle of the screen. Both streams
  # are dropped; the exit code alone decides which way the toggle goes.
  if (Test-AgentSchedule) {
    & schtasks.exe /Delete /TN $AgentTaskName /F | Out-Null
    Write-Host 'automatic licence refresh removed.'
    return
  }
  $null = Sync-AgentTask
}

# `schtasks /Create` writes DisallowStartIfOnBatteries and StopIfGoingOnBatteries
# as true, which is the documented reason a task records 0x800710E0 ("the task
# has not run because the computer is running on battery power") on a desktop
# that has no battery at all, while starting the same task by hand returns 0 and
# looks healthy. The task is exported, those two flags are cleared, StartWhenAvailable
# is raised so a missed hour is caught up after sleep, and the task is registered
# again from the corrected XML. The export is UTF-16 and schtasks only reads UTF-16
# back, so the file is written with a BOM and the declaration it arrived with.
function Clear-AgentTaskBatteryFlags([string]$Name) {
  $xml = Join-Path $env:TEMP ('mapsim-agent-task-{0}.xml' -f $PID)
  try {
    & schtasks.exe /Query /TN $Name /XML > $xml 2>$null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $xml)) { return $false }
    $text = [System.IO.File]::ReadAllText($xml)
    $text = $text -replace '<DisallowStartIfOnBatteries>true</DisallowStartIfOnBatteries>', '<DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>'
    $text = $text -replace '<StopIfGoingOnBatteries>true</StopIfGoingOnBatteries>', '<StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>'
    $text = $text -replace '<StartWhenAvailable>false</StartWhenAvailable>', '<StartWhenAvailable>true</StartWhenAvailable>'
    [System.IO.File]::WriteAllText($xml, $text, (New-Object System.Text.UnicodeEncoding($false, $true)))
    & schtasks.exe /Create /TN $Name /XML $xml /F *> $null
    if ($LASTEXITCODE -ne 0) {
      Write-MapsimError 'note: the refresh task was created but still stops on battery power.' 'WARN'
      return $false
    }
    return $true
  } catch {
    Write-MapsimError 'note: the refresh task was created but its power flags were not cleared.' 'WARN'
    return $false
  } finally {
    Remove-Item -Path $xml -Force -ErrorAction SilentlyContinue
  }
}

# 1.7.7: the licence seat is bound on the server to device_id, which lives in
# ~/.mapsim\device.json. Agent 2.3.5 deleted that file on `uninstall`, so removing
# the licence and activating again on the SAME machine minted a fresh random id, the
# server read a different device and answered DEVICE_MISMATCH ("belongs to another
# machine"). Agent 2.3.6 keeps the id, but an installed machine may still run an
# older published binary, so the menu preserves the identity around every uninstall
# call. device_id is a stable installation id, not a credential - keeping it is what
# the licence screen already promises. The write is BOM-free so the Agent's own
# read_json (strict utf-8) still parses the file.
function Protect-DeviceIdentity([scriptblock]$Action) {
  $file = Join-Path $LicenseDir 'device.json'
  $kept = $null
  if (Test-Path -LiteralPath $file) {
    try {
      $json = Get-Content -LiteralPath $file -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
      if ($json.device_id) {
        $o = [ordered]@{}
        $o.device_id = [string]$json.device_id
        $o.created_at = if ($null -ne $json.created_at) { $json.created_at } else { 0 }
        $o.seat = if ($null -ne $json.seat) { $json.seat } else { 1 }
        if ($json.fingerprint) {
          $o.fingerprint = [string]$json.fingerprint
          if ($null -ne $json.fingerprint_at) { $o.fingerprint_at = $json.fingerprint_at }
        }
        $kept = $o
      }
    } catch { $kept = $null }
  }
  & $Action
  # Only restore when the Agent actually removed the file. A 2.3.6 Agent keeps it
  # (rewritten without the licence material), so nothing is overwritten there.
  if ($kept -and -not (Test-Path -LiteralPath $file)) {
    New-Item -ItemType Directory -Force -Path $LicenseDir | Out-Null
    [IO.File]::WriteAllText($file, ($kept | ConvertTo-Json -Compress))
  }
}

function Remove-AgentLease {
  if (-not (Test-Path $AgentLeaseFile)) { Write-Tag 'WARN' 'this machine has no licence to remove.'; return }
  # S7.5: one machine can now hold more than one licence serial, and removal destroys the
  # sealed state of all of them. The count is printed, never a serial - an operator about to
  # wipe a box has to know a second licence is in there before he does it.
  $held = [string](Get-AgentFields)['licences']
  if ($held -match '^\d+$' -and [int]$held -gt 1) {
    Write-Tag 'WARN' "$held licences are stored on this machine - removing the licence clears all of them."
    Write-Hint 'the serials are not lost: they are the ones the shop sent you.'
  }
  $a = Read-Default 'remove the licence from this machine? the Expert stops trading and the dashboard closes with it (y/n)' 'n'
  if ($a -ne 'y') { Write-Tag 'WARN' 'cancelled - the licence was not touched.'; return }
  Protect-DeviceIdentity { $null = Invoke-Agent @('uninstall') }
  Write-Tag 'OK' 'the licence was removed from this machine.'
  # One licence, one product: the dashboard verifies this same lease on every
  # request, so it stops opening by itself - there is no second door to close.
  Write-Hint 'the serial is not lost: item 1 activates it again on this machine.'
  Write-Hint 'this computer keeps its identity, so no rebind is spent.'
}

# Uninstall-Everything calls this: a removed dashboard must not leave a licence
# agent and its hourly task behind.
function Remove-AgentInstall {
  $null = & schtasks.exe /Query /TN $AgentTaskName 2>&1
  if ($LASTEXITCODE -eq 0) { & schtasks.exe /Delete /TN $AgentTaskName /F | Out-Null }
  if (Test-Path $AgentDir) { Remove-Item -Recurse -Force $AgentDir -ErrorAction SilentlyContinue }
}

function Get-DashboardPids {
  $ids = @()
  if (Test-Path $PidFile) {
    $pidValue = (Get-Content $PidFile -ErrorAction SilentlyContinue | Select-Object -First 1)
    if ($pidValue -and (Get-Process -Id $pidValue -ErrorAction SilentlyContinue)) { $ids += [int]$pidValue }
  }
  # PyInstaller --onefile runs a bootloader parent and a child; take both.
  foreach ($proc in (Get-Process -ErrorAction SilentlyContinue)) {
    if ($proc.Id -eq $PID) { continue }
    $procPath = $null
    try { $procPath = $proc.Path } catch { continue }
    if ($procPath -eq $Binary) { $ids += $proc.Id }
  }
  return @($ids | Select-Object -Unique)
}

function Get-DashboardPid {
  $ids = @(Get-DashboardPids)
  if ($ids.Count -gt 0) { return $ids[0] }
  return $null
}

# 1.5.0 upgrade path: older menus ran a python "no-login bridge" and kept a
# derived dashboard login (dashboard.license / dashboard.auth). Both are gone.
# This stops a bridge left behind by an older install - it would hold the port
# and answer 502 forever - and removes the dead files once. Safe to run on every
# start: on a clean machine it finds nothing and touches nothing.
function Remove-LegacyPieces {
  foreach ($proc in (Get-CimInstance Win32_Process -Filter "Name='python.exe' OR Name='pythonw.exe' OR Name='py.exe'" -ErrorAction SilentlyContinue)) {
    if ($proc.ProcessId -eq $PID) { continue }
    if ($proc.CommandLine -and $proc.CommandLine -like '*dashboard-bridge.py*') {
      Stop-Process -Id $proc.ProcessId -Force -ErrorAction SilentlyContinue
    }
  }
  Remove-Item (Join-Path $MenuDir 'dashboard-bridge.py') -Force -ErrorAction SilentlyContinue
  Remove-Item (Join-Path $ConfigDir 'dashboard-bridge.pid') -Force -ErrorAction SilentlyContinue
  Remove-Item (Join-Path $ConfigDir 'dashboard-launch.ps1') -Force -ErrorAction SilentlyContinue
  Remove-Item (Join-Path $LicenseDir 'dashboard.license') -Force -ErrorAction SilentlyContinue
  Remove-Item (Join-Path $LicenseDir 'dashboard.auth') -Force -ErrorAction SilentlyContinue
}

function Trim-Log([string]$Path) {
  if (-not (Test-Path $Path)) { return }
  $item = Get-Item $Path -ErrorAction SilentlyContinue
  if (-not $item -or $item.Length -le $LogMaxBytes) { return }
  try { Get-Content $Path -Tail $LogKeepLines | Set-Content $Path -Encoding UTF8 } catch { }
}

function Trim-Logs {
  Trim-Log $LogFile
  Trim-Log "$LogFile.err"
}

function Wait-Dashboard([int]$Port, [int]$Seconds) {
  for ($i = 0; $i -lt $Seconds; $i++) {
    if (Test-DashboardUp $Port) { return $true }
    Start-Sleep -Seconds 1
  }
  return $false
}

function Test-PortListening([int]$Port) {
  $conn = Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue
  return [bool]$conn
}

function Get-HttpCode([int]$Port) {
  try {
    $resp = Invoke-WebRequest -Uri "http://127.0.0.1:$Port/healthz" -TimeoutSec 2 -UseBasicParsing
    return [int]$resp.StatusCode
  } catch {
    if ($_.Exception.Response) { return [int]$_.Exception.Response.StatusCode.value__ }
    return 000
  }
}

function Test-DashboardUp([int]$Port) {
  $code = Get-HttpCode $Port
  # 2.1.0 answers 503 with the bilingual notice page when the licence is
  # unhealthy and 403 when a public bind is missing its key: the process is up
  # and serving in every one of these cases.
  return ($code -eq 200 -or $code -eq 401 -or $code -eq 403 -or $code -eq 503)
}

function Write-Shim {
  # MAPSIM_MENU_SHIM tells the menu the console window belongs to this shim, so
  # the Persian window may hide it once it is on screen.
  $cmd = "@echo off`r`nset MAPSIM_MENU_SHIM=1`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"$MenuPath`" %*"
  Set-Content -Path $ShimPath -Value $cmd -Encoding ASCII
  $desktop = [Environment]::GetFolderPath('Desktop')
  $shortcut = Join-Path $desktop 'Mapsim BOT.lnk'
  $wsh = New-Object -ComObject WScript.Shell
  $lnk = $wsh.CreateShortcut($shortcut)
  $lnk.TargetPath = $ShimPath
  $lnk.IconLocation = "$Binary,0"
  $lnk.Save()
}

function Install-Dashboard {
  if (-not [Environment]::Is64BitOperatingSystem) { throw 'Windows x64 is required.' }
  $installed = Get-InstalledVersion
  $ver = $Version
  if (-not $ver) {
    # Ask GitHub directly instead of reading the cache: an install the user asked
    # for must never act on a tag cached hours ago.
    try { $tags = @(Get-ReleaseTagList); if ($tags.Count -gt 0) { $ver = [string]$tags[0] } } catch { }
  }
  if (-not $ver) { $ver = $FallbackVersion }
  $plain = $ver -replace '^dashboard-v', ''
  # An update that replaces a newer build with an older one is the worst silent
  # outcome of a failed lookup, so it is never done without an explicit yes.
  if ($installed -and -not (Test-NewerDashboardVersion $plain $installed)) {
    $a = Read-Default "version $installed is already installed - reinstall $plain anyway? (y/n)" 'n'
    if ($a -ne 'y') { Write-Host 'nothing was changed.'; return }
  }
  $asset = 'MapsimDashboard-windows-x64.zip'
  $base = "https://github.com/$Repo/releases/download/$ver"
  Write-Host "installing $ver ($asset) ..."
  $tmp = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
  New-Item -ItemType Directory -Force $tmp | Out-Null
  try {
    Invoke-WebRequest -Uri "$base/$asset" -OutFile (Join-Path $tmp $asset) -TimeoutSec 600 -UseBasicParsing
    Invoke-WebRequest -Uri "$base/$asset.sha256" -OutFile (Join-Path $tmp "$asset.sha256") -TimeoutSec 60 -UseBasicParsing
    $expected = ((Get-Content (Join-Path $tmp "$asset.sha256")) -split '\s+')[0].ToLower()
    $actual = (Get-FileHash (Join-Path $tmp $asset) -Algorithm SHA256).Hash.ToLower()
    if ($expected -ne $actual) { throw "checksum mismatch for $asset" }
    # Copy the menu out before AppDir is replaced: on older installs the running
    # script lived inside it and would be gone by the time Install-Self reads it.
    Install-Self
    $hadService = Test-ServiceRunning
    $wasRunning = [bool](Get-DashboardPid)
    Stop-Dashboard | Out-Null
    if (Test-Path $AppDir) { Remove-Item -Recurse -Force $AppDir }
    New-Item -ItemType Directory -Force $AppDir | Out-Null
    Expand-Archive -Path (Join-Path $tmp $asset) -DestinationPath $AppDir -Force
    Unblock-File -Path $Binary -ErrorAction SilentlyContinue
  } finally {
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
  }
  Write-Shim
  New-Item -ItemType Directory -Force $ConfigDir | Out-Null
  Set-Content -Path $VersionFile -Value $plain -Encoding ASCII
  # The tag that was just installed is the newest one, so the cached answer is
  # stale by definition; drop it and let the next check read GitHub.
  Remove-Item $UpdateCacheFile -Force -ErrorAction SilentlyContinue
  $now = Get-InstalledVersion
  if (-not $now) {
    Write-MapsimError "warning: $AppDir was written but reports no version - check the dashboard log." 'WARN'
  } elseif ($now -ne $plain) {
    Write-MapsimError "warning: the installed build reports $now, expected $plain." 'WARN'
  } else {
    Write-Host "installed: $AppDir ($plain)"
  }
  # The update is only real once the new build runs: the task if it was the task,
  # otherwise the instance the user had started by hand.
  if ($hadService) {
    Start-ServiceTask
    Write-Host 'auto-start task started again with the new version.'
  } elseif ($wasRunning) {
    Write-Host 'starting the updated dashboard again ...'
    Start-Dashboard (Get-CurrentBind) (Get-CurrentPort)
  }
}

function Install-Self {
  New-Item -ItemType Directory -Force $MenuDir | Out-Null
  # The copy is a convenience, never a precondition: failing it must not abort a
  # dashboard update that has already been downloaded and verified.
  if ($PSCommandPath) {
    $sourcePath = [IO.Path]::GetFullPath($PSCommandPath)
    $menuPath = [IO.Path]::GetFullPath($MenuPath)
    if (-not [string]::Equals($sourcePath, $menuPath, [StringComparison]::OrdinalIgnoreCase)) {
      try {
        Copy-Item -Force $sourcePath $menuPath -ErrorAction Stop
      } catch {
        # The same file under two spellings (short 8.3 path, a mapped drive) makes
        # Copy-Item fail with "with itself"; the running script is already the
        # installed control center, so there is nothing to copy.
        if ($_.Exception.Message -notmatch 'with itself') {
          Write-MapsimError "note: the control center could not copy itself to $MenuPath - $($_.Exception.Message)" 'WARN'
          Write-Host '      the dashboard update continues; run install.ps1 once to refresh the menu.' -ForegroundColor Yellow
        }
      }
    }
  }
  $legacy = Join-Path $AppDir 'mapsim-menu.ps1'
  if ((Test-Path $legacy) -and ($legacy -ne $MenuPath) -and ($legacy -ne $PSCommandPath)) {
    Remove-Item $legacy -Force -ErrorAction SilentlyContinue
  }
}

function Install-Service {
  # One dashboard only: the task starts immediately, so a manually started
  # instance would fight for the port.
  if ((Get-DashboardPid) -and -not (Test-ServiceRunning)) {
    Write-Host 'stopping the manually started dashboard - the task will run it.'
    Stop-Dashboard | Out-Null
  }
  $servicePort = Get-CurrentPort
  # 1.5.0: the task starts the same build with the same bind a manual start
  # uses. A public bind needs the access key file (the build reads it itself)
  # and the firewall opening, exactly like Start-Dashboard.
  $serviceBind = Get-CurrentBind
  if ($serviceBind -ne '127.0.0.1') {
    $null = New-AccessKey
    Open-FirewallPort $servicePort
  }
  # The task runs the binary directly (no wrapper to source the env file), so the
  # stored data source is passed with --file, exactly like Start-Dashboard, so an
  # auto-started dashboard reads the same snapshot the customer pinned in menu S.
  $serviceArgs = "--no-browser --port $servicePort --bind $serviceBind"
  $serviceSnap = Get-CurrentSnapshot
  if ($serviceSnap -and (Test-Path -LiteralPath $serviceSnap)) {
    $serviceArgs += ' --file "' + $serviceSnap + '"'
  }
  $action = New-ScheduledTaskAction -Execute $Binary -Argument $serviceArgs -WorkingDirectory $AppDir
  $trigger = New-ScheduledTaskTrigger -AtLogOn
  # 1.3.7: 'LeastPrivilege' is the .NET name; Windows PowerShell 5.1 generates
  # its own enum for this parameter and only accepts Limited/Highest, so the old
  # value made Install-Service fail before the task was ever registered.
  $principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Limited
  # Restarts are capped (3 tries, one minute apart); no 72-hour execution limit.
  $settings = New-ScheduledTaskSettingsSet -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
  Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
  Enable-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue | Out-Null
  Start-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
  New-Item -ItemType Directory -Force $ConfigDir | Out-Null
  Set-Content $PortFile $servicePort -Encoding ASCII
}

function Remove-Service {
  Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
}

function Test-ServiceInstalled {
  return [bool](Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue)
}

function Test-ServiceRunning {
  $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
  if (-not $task) { return $false }
  return $task.State -eq 'Running'
}

function Test-ServiceEnabled {
  $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
  if (-not $task) { return $false }
  return $task.State -ne 'Disabled'
}

function Start-ServiceTask {
  if (Test-ServiceInstalled) { Start-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue }
}

function Stop-ServiceTask {
  if (Test-ServiceInstalled) { Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue }
}

function Restart-ServiceTask {
  Stop-ServiceTask
  Start-Sleep -Seconds 1
  Start-ServiceTask
}

function Enable-ServiceTask {
  if (Test-ServiceInstalled) { Enable-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue | Out-Null }
}

function Disable-ServiceTask {
  if (Test-ServiceInstalled) { Disable-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue | Out-Null }
}

# ---------------------------------------------------------------- remote access
# 1.5.0: internet mode is protected by a random access key, never by the licence
# identity - a key that leaks in a browser history or a chat message must not
# carry the licence with it. The menu writes it to ~/.mapsim/dashboard.access
# (the dashboard build reads that file itself) and prints one ready link:
# opening it signs the device in for 12 hours. On this computer nothing is ever
# asked, because the client is loopback and the licence is checked backstage.

function Get-AccessKey {
  if (Test-Path $AccessKeyFile) {
    $raw = Get-Content $AccessKeyFile -Raw -ErrorAction SilentlyContinue
    $k = ([string]$raw -split "`r?`n")[0].Trim()
    if ($k.Length -ge 12) { return $k }
  }
  return ''
}

function New-AccessKey {
  $k = Get-AccessKey
  if ($k) { return $k }
  # 18 random bytes -> 24 url-safe characters, above the build's 12-char minimum.
  $bytes = New-Object 'byte[]' 18
  $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
  try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
  $k = [Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')
  New-Item -ItemType Directory -Force $LicenseDir | Out-Null
  Set-Content -Path $AccessKeyFile -Value $k -Encoding ASCII
  # The key file must stay private to this Windows account.
  $me = [Security.Principal.WindowsIdentity]::GetCurrent().Name
  & icacls $AccessKeyFile '/inheritance:r' '/grant:r' "${me}:(R,W)" | Out-Null
  return $k
}

function Get-LocalIPv4 {
  $ip = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
        Sort-Object InterfaceMetric | Select-Object -First 1
  if ($ip) { return $ip.IPAddress }
  return ''
}

function Get-AccessUrl([string]$Bind, [int]$Port) {
  if ($Bind -eq '127.0.0.1') { return "http://127.0.0.1:$Port/" }
  $ip = Get-LocalIPv4
  if (-not $ip) { $ip = '<this-pc-ip>' }
  $k = Get-AccessKey
  if ($k) { return "http://${ip}:$Port/?k=$k" }
  return "http://${ip}:$Port/"
}

function Show-AccessLink([string]$Bind, [int]$Port) {
  Write-Host 'dashboard is up:'
  Write-Host "  local   : http://127.0.0.1:$Port/"
  if ($Bind -ne '127.0.0.1') {
    Write-Host ('  remote  : ' + (Get-AccessUrl $Bind $Port))
    Write-Host '  open this link on any device - no username, no password (valid 12 hours).'
    Write-Host '  on a VPS use the public IP of the server if it differs from the address above.'
  } else {
    Write-Host '  sign-in : not needed on this computer (the licence is checked backstage).'
  }
}

# The chosen port, not a hardcoded one: an internet-mode dashboard on 8766 with
# a firewall rule for 8765 is unreachable, which is what the old bootstrap did.
function Open-FirewallPort([int]$Port) {
  try {
    Get-NetFirewallRule -DisplayName 'Mapsim Dashboard' -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction SilentlyContinue
    New-NetFirewallRule -DisplayName 'Mapsim Dashboard' -Direction Inbound -Protocol TCP -LocalPort $Port -Action Allow -ErrorAction Stop | Out-Null
    Write-Host "firewall  : inbound rule for port $Port added"
  } catch {
    Write-Host "firewall  : could not add a rule automatically - allow port $Port manually if needed"
  }
}

function Stop-Dashboard {
  $wasService = Test-ServiceRunning
  if ($wasService) {
    Stop-ServiceTask
    Write-Host 'auto-start task stopped (it starts again at the next logon; menu 6 removes it).'
  }
  $ids = @(Get-DashboardPids)
  if ($ids.Count -eq 0) {
    if (-not $wasService) { Write-Host 'the dashboard is not running.' }
    if (Test-Path $PidFile) { Remove-Item $PidFile -ErrorAction SilentlyContinue }
    Trim-Logs
    return
  }
  foreach ($procId in $ids) { Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue }
  if (Test-Path $PidFile) { Remove-Item $PidFile -ErrorAction SilentlyContinue }
  Write-Host ("dashboard stopped (pids: {0})." -f ($ids -join ' '))
  Trim-Logs
}

function Start-Dashboard([string]$Bind, [int]$Port) {
  # 1.5.0: the licence check is the Agent's lease, verified by the installed
  # build itself (--license-check). Nothing is derived, saved or compared any
  # more, and a running dashboard re-reads the lease on every request, so a
  # renewal never needs a restart.
  if (-not (Test-LicenseReady)) {
    Write-MapsimError 'error: the dashboard needs an active Expert licence - it was not started.'
    Write-Host 'activate your serial in menu 12 (item 1), then start the dashboard again.'
    return
  }
  $dashPid = Get-DashboardPid
  if ($dashPid) {
    if (($Bind -eq (Get-CurrentBind)) -and ($Port -eq (Get-CurrentPort))) {
      Write-Host "the dashboard is already running (pid $dashPid)."
      Show-AccessLink $Bind $Port
      return
    }
    # A different bind or port only takes effect in a fresh process.
    Write-Host 'the dashboard is restarting ...'
    foreach ($procId in @(Get-DashboardPids)) { Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue }
    if (Test-Path $PidFile) { Remove-Item $PidFile -ErrorAction SilentlyContinue }
    Start-Sleep -Seconds 1
  }
  if (Test-ServiceInstalled) {
    if (Test-ServiceRunning) {
      Stop-ServiceTask
      Write-Host 'note: the auto-start task was stopped for this manual start (it starts again at the next logon).'
    } else {
      Write-Host 'note: the auto-start task is installed and will start the dashboard again at the next logon (menu 6 removes it).'
    }
  }
  if (Test-PortListening $Port) {
    Write-MapsimError "error: port $Port is already used by another program."
    return
  }
  Write-EnvFile $Bind
  $env:MAPSIM_DASHBOARD_BIND = $Bind
  # Apply the stored data source, if any: set the environment (the app reads
  # MAPSIM_SNAPSHOT) and pass --file so the override holds even for the frozen
  # build, whose entry wrapper only auto-detects when launched with no arguments.
  $snapEff = Get-CurrentSnapshot
  $dashArgs = @('--no-browser', "--port", "$Port", '--bind', $Bind)
  if ($snapEff -and (Test-Path -LiteralPath $snapEff)) {
    $env:MAPSIM_SNAPSHOT = $snapEff
    $dashArgs += @('--file', ('"' + $snapEff + '"'))
  } else {
    Remove-Item Env:MAPSIM_SNAPSHOT -ErrorAction SilentlyContinue
  }
  if ($Bind -ne '127.0.0.1') {
    # Fail-closed on the server side: a public bind without a key of at least
    # 12 characters refuses to start, so the key is created before the process.
    $null = New-AccessKey
    Open-FirewallPort $Port
  }
  New-Item -ItemType Directory -Force $ConfigDir | Out-Null
  Trim-Logs
  # --bind is passed for real since 1.5.0: the env file alone never moved the
  # listener, which is why internet mode printed a remote URL nobody could open.
  $proc = Start-Process -FilePath $Binary -ArgumentList $dashArgs -WorkingDirectory $AppDir -WindowStyle Hidden -RedirectStandardOutput $LogFile -RedirectStandardError "$LogFile.err" -PassThru
  Set-Content $PidFile $proc.Id
  for ($i = 0; $i -lt 20; $i++) {
    if ((Get-DashboardPid) -and (Test-DashboardUp $Port)) {
      Set-Content $PortFile $Port -Encoding ASCII
      Show-AccessLink $Bind $Port
      return
    }
    Start-Sleep -Seconds 1
  }
  Write-MapsimError "error: the dashboard did not answer on port $Port."
  if (Test-Path $LogFile) { Get-Content $LogFile -Tail 5 -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "  $_" } }
}

function Show-Disk {
  Write-Host 'disk space:'
  Get-PSDrive -PSProvider FileSystem | ForEach-Object {
    if ($null -ne $_.Used -and ($_.Used + $_.Free) -gt 0) {
      $total = [math]::Round(($_.Used + $_.Free) / 1GB, 1)
      $free = [math]::Round($_.Free / 1GB, 1)
      $pct = [math]::Round($_.Used / ($_.Used + $_.Free) * 100)
      Write-Host ("  {0,-3} {1,8} GB free of {2,8} GB  ({3}% used)  {4}" -f $_.Name, $free, $total, $pct, $_.Root)
    }
  }
  Write-Host ''
  Write-Host 'dashboard folders:'
  foreach ($d in @($AppDir, $ConfigDir)) {
    if (Test-Path $d) {
      $size = (Get-ChildItem $d -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
      $mb = [math]::Round([double]$size / 1MB, 1)
      Write-Host ("  {0} MB  {1}" -f $mb, $d)
    }
  }
  Write-Host ''
  foreach ($f in @($LogFile, "$LogFile.err")) {
    if (Test-Path $f) {
      $mb = [math]::Round((Get-Item $f).Length / 1MB, 2)
      Write-Host ("  log {0} MB  {1}" -f $mb, $f)
    }
  }
  Write-Host 'logs are trimmed automatically above 256 KB (the newest lines are kept).'
  Write-Host 'hint: free up space by removing old dashboard logs or an unused MT5 copy.'
}

function Show-Status {
  Write-Host "system    : Windows x64"
  if (Test-Installed) { Write-Host "app       : installed ($AppDir)" } else { Write-Host 'app       : not installed' }
  $ver = Get-InstalledVersion
  # One block for the three parts of the product: installed -> published, plus the
  # policy that decides who installs it. A customer reading -Status (or the
  # dashboard's own system page) used to get the dashboard version alone.
  if (-not $ver) { $ver = 'not installed' }
  $latestTag = Get-LatestDashboardTag
  $latestPlain = ''
  if ($latestTag) { $latestPlain = $latestTag -replace '^dashboard-v', '' }
  $rDash = Get-VersionRow $ver $latestPlain
  $rMenu = Get-VersionRow $MapsimMenuVersion $script:MenuRemoteVersion
  $rEa = Get-VersionRow (Get-EaInstalledVersion) (Get-EaLatestVersion)
  Write-Host "versions  : dashboard  $($rDash.text)"
  Write-Host "            menu       $($rMenu.text)"
  Write-Host "            expert     $($rEa.text)"
  $rAgent = Get-AgentVersionRow
  Write-Host "            agent      $($rAgent.text)"
  if ($rDash.kind -eq 'update' -or $rMenu.kind -eq 'update' -or $rEa.kind -eq 'update') {
    Write-Host "            update available - open the menu and press U"
  }
  Write-Host "policy    : $(Get-UpdatePolicy) (hourly task: $(if (Test-UpdateTaskInstalled) { 'installed' } else { 'not installed' }))"
  $id = Get-DashboardPid
  if ($id) { Write-Host "dashboard : RUNNING (pid $id)" } else { Write-Host 'dashboard : stopped' }
  $port = Get-CurrentPort
  if (Test-DashboardUp $port) { Write-Host "port $port : dashboard answering (HTTP $(Get-HttpCode $port))" }
  elseif (Test-PortListening $port) { Write-Host "port $port : busy (another program)" }
  else { Write-Host "port $port : free" }
  Write-Host "bind      : $(Get-CurrentBind)"
  if (-not (Test-LicenseSupported)) {
    Write-Host 'license   : the installed build is too old - menu 4'
  } else {
    $lic = Invoke-LicenseCheck
    $lstatus = Get-LicenseField $lic 'status'
    $lok = Get-LicenseField $lic 'ok'
    $lexp = Get-LicenseField $lic 'expiry_utc'
    if ($lok -eq 'yes') { Write-Host "license   : $lstatus - expires $lexp UTC" }
    else { Write-Host "license   : $lstatus ($(Get-LicenseField $lic 'message')) - dashboard will not start" }
  }
  if ((Get-CurrentBind) -eq '127.0.0.1') { Write-Host 'access    : local only - no sign-in on this computer' }
  else { Write-Host 'access    : internet - one ready link (menu 2 prints it)' }
  Write-Host "expert    : $(Get-AgentSummary)"
  $sysDrive = Get-PSDrive -Name ($env:SystemDrive.TrimEnd(':'))
  if ($null -ne $sysDrive.Used -and ($sysDrive.Used + $sysDrive.Free) -gt 0) {
    Write-Host ("disk      : {0} GB free of {1} GB ({2}% used)" -f [math]::Round($sysDrive.Free / 1GB, 1), [math]::Round(($sysDrive.Used + $sysDrive.Free) / 1GB, 1), [math]::Round($sysDrive.Used / ($sysDrive.Used + $sysDrive.Free) * 100))
  }
  $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
  if ($task) {
    $stateText = 'enabled'
    if ($task.State -eq 'Disabled') { $stateText = 'disabled' }
    $runText = 'stopped'
    if ($task.State -eq 'Running') { $runText = 'running' }
    Write-Host "service   : installed, $stateText, $runText"
  } else {
    Write-Host 'service   : not installed'
  }
}

# ---------------------------------------------------------------- dashboard version / updates

function Get-InstalledVersion {
  if (Test-Path $VersionFile) {
    $v = (Get-Content $VersionFile -Raw).Trim()
    if ($v) { return $v }
  }
  # Builds installed before the version file existed report it themselves.
  if (Test-Path $Binary) {
    try {
      $out = & $Binary --version 2>$null
      if ($out -match '(\d+(?:\.\d+)+)') {
        $v = $Matches[1]
        New-Item -ItemType Directory -Force $ConfigDir | Out-Null
        Set-Content -Path $VersionFile -Value $v -Encoding ASCII
        return $v
      }
    } catch { }
  }
  return ''
}

# "dashboard-v1.0.9" -> [version]1.0.9, or $null for a tag that is not a version.
function ConvertTo-ReleaseVersion([string]$Tag) {
  if (-not $Tag) { return $null }
  try { return [version]($Tag -replace '^dashboard-v', '') } catch { return $null }
}

# Every release lookup goes through here. A draft or a prerelease is never
# offered (the held-back license-free builds are drafts), and the newest tag is
# chosen by version number instead of by the order the API happened to return
# it in.
function Get-ReleaseTagList {
  $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases?per_page=50" -TimeoutSec 12
  $rows = @()
  foreach ($r in @($rel)) {
    if ($r.draft -or $r.prerelease) { continue }
    if ($r.tag_name -notmatch '^dashboard-v\d') { continue }
    $v = ConvertTo-ReleaseVersion $r.tag_name
    if (-not $v) { continue }
    $rows += [pscustomobject]@{ tag = [string]$r.tag_name; ver = $v }
  }
  return @($rows | Sort-Object -Property ver -Descending | ForEach-Object { $_.tag })
}

# Newest licensed release tag, cached so the menu starts fast. -Force skips the
# cache: anything the user asked for explicitly must see today's release.
function Get-LatestDashboardTag([switch]$Force) {
  if (-not $Force -and (Test-Path $UpdateCacheFile)) {
    try {
      $cache = Get-Content $UpdateCacheFile -Raw | ConvertFrom-Json
      $age = [DateTimeOffset]::Now.ToUnixTimeSeconds() - [int64]$cache.checked
      if ($age -ge 0 -and $age -lt $UpdateCacheTtl -and $cache.tag) { return [string]$cache.tag }
    } catch { }
  }
  try {
    $tags = @(Get-ReleaseTagList)
    if ($tags.Count -gt 0) {
      $tag = [string]$tags[0]
      New-Item -ItemType Directory -Force $ConfigDir | Out-Null
      @{ checked = [DateTimeOffset]::Now.ToUnixTimeSeconds(); tag = $tag } | ConvertTo-Json | Set-Content -Path $UpdateCacheFile -Encoding ASCII
      return $tag
    }
  } catch { }
  if ($Force) { return '' }
  # The network failed: a stale tag is still a better answer than none.
  if (Test-Path $UpdateCacheFile) {
    try {
      $cache = Get-Content $UpdateCacheFile -Raw | ConvertFrom-Json
      if ($cache.tag) { return [string]$cache.tag }
    } catch { }
  }
  return ''
}

function Test-NewerDashboardVersion([string]$Latest, [string]$Installed) {
  if (-not $Latest -or -not $Installed) { return $false }
  try {
    return ([version]$Latest) -gt ([version]$Installed)
  } catch {
    return $false
  }
}

function Get-UpdatePolicy {
  if (Test-Path $UpdatePolicyFile) {
    $p = (Get-Content $UpdatePolicyFile -Raw).Trim()
    if ($p -in @('auto', 'notify', 'off')) { return $p }
  }
  return 'notify'
}

function Set-UpdatePolicy([string]$Policy) {
  New-Item -ItemType Directory -Force $ConfigDir | Out-Null
  Set-Content -Path $UpdatePolicyFile -Value $Policy -Encoding ASCII
}

# An unattended pass has to leave a trace or a customer can never say what it did.
# The file is kept small the same way the dashboard log is.
function Write-UpdateLog([string]$Text) {
  try {
    New-Item -ItemType Directory -Force $ConfigDir | Out-Null
    Add-Content -Path $UpdateLogFile -Value ('{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Text) -Encoding ASCII
    $item = Get-Item $UpdateLogFile -ErrorAction SilentlyContinue
    if ($item -and $item.Length -gt 65536) {
      Get-Content $UpdateLogFile -Tail 200 | Set-Content $UpdateLogFile -Encoding ASCII
    }
  } catch { }
}

# ---------------------------------------------------------------- hourly update task
# macOS and Linux already had an hourly timer. Windows had nothing between menu
# starts, so "auto" only ever meant "when I happen to open the menu". This task
# runs the same file with -AutoUpdate once an hour and never shows a window.
function Test-UpdateTaskInstalled {
  return [bool](Get-ScheduledTask -TaskName $UpdateTaskName -ErrorAction SilentlyContinue)
}

function Install-UpdateTask {
  # Only an installed control centre can be scheduled: a menu started from a
  # downloaded copy has no stable path to run later.
  if (-not (Test-Path $MenuPath)) { return $false }
  $target = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -AutoUpdate' -f $MenuPath
  $null = & schtasks.exe /Create /SC HOURLY /TN $UpdateTaskName /TR $target /F 2>&1
  if ($LASTEXITCODE -ne 0) { return $false }
  # schtasks writes the two battery flags as true, which is the documented reason
  # a task never runs on a laptop; the existing helper clears them for any task.
  $null = Clear-AgentTaskBatteryFlags $UpdateTaskName
  return $true
}

function Remove-UpdateTask {
  $null = & schtasks.exe /Query /TN $UpdateTaskName 2>&1
  if ($LASTEXITCODE -eq 0) { & schtasks.exe /Delete /TN $UpdateTaskName /F | Out-Null }
}

# Called on every menu start and after every policy change: auto keeps the task,
# anything else removes it, so the background behaviour always matches the choice
# printed in the Versions block.
function Sync-UpdateTask([switch]$Quiet) {
  if ((Get-UpdatePolicy) -ne 'auto') {
    if (Test-UpdateTaskInstalled) {
      Remove-UpdateTask
      if (-not $Quiet) { Write-Host 'hourly update task removed.' }
    }
    return
  }
  if (Test-UpdateTaskInstalled) { return }
  if (Install-UpdateTask) {
    if (-not $Quiet) { Write-Host 'hourly update task installed (checks GitHub every hour).' }
    Write-UpdateLog "hourly update task installed: $MenuPath -AutoUpdate"
  } else {
    Write-UpdateLog 'the hourly update task could not be created - automatic updates run only when the menu starts.'
    if (-not $Quiet) { Write-MapsimError 'the hourly update task could not be created - automatic updates run only when the menu starts.' 'WARN' }
  }
}

# The whole unattended pass: the same components the menu updates at start when
# the policy is auto, except that nothing here ever waits for a person.
function Invoke-AutoUpdatePass {
  $policy = Get-UpdatePolicy
  if ($policy -ne 'auto') {
    Write-UpdateLog "policy=$policy - no automatic update."
    return
  }
  # The 15 minute caches would hide a release published since the last check.
  Remove-Item $UpdateCacheFile -Force -ErrorAction SilentlyContinue
  Remove-Item $EaCacheFile -Force -ErrorAction SilentlyContinue
  Update-MenuSelf
  Update-AgentComponent
  if (Test-Installed) {
    Update-Refresh
    if (-not $script:UpdateLatest) {
      Write-UpdateLog 'dashboard check failed (GitHub unreachable or rate limited).'
    } elseif ($script:UpdateAvailable) {
      Write-UpdateLog "dashboard update available: $($script:UpdateInstalled) -> $($script:UpdateLatest); installing."
      $previousVersion = $Version
      $script:Version = "dashboard-v$($script:UpdateLatest)"
      try { Install-Dashboard } catch { Write-UpdateLog "dashboard install failed: $($_.Exception.Message)" }
      $script:Version = $previousVersion
      Write-UpdateLog "dashboard now $(Get-InstalledVersion)."
    } else {
      Write-UpdateLog "dashboard is up to date ($($script:UpdateInstalled))."
    }
  } else {
    Write-UpdateLog 'dashboard is not installed - nothing to update.'
  }
  Invoke-EaAutoUpdate
}

# One press for everything that can be updated: the menu replaces itself, the
# Agent, dashboard and Expert install from their newest published tags.
function Update-EverythingNow {
  Write-Host 'the update pass is running, please wait ...'
  Update-MenuSelf
  Update-AgentComponent
  Remove-Item $UpdateCacheFile -Force -ErrorAction SilentlyContinue
  Remove-Item $EaCacheFile -Force -ErrorAction SilentlyContinue
  Update-Refresh -Force
  if (-not $script:UpdateLatest) {
    Write-MapsimError 'GitHub could not be checked - the versions above may be old.' 'WARN'
  } elseif ($script:UpdateAvailable) {
    Write-Host "automatic update: $($script:UpdateInstalled) -> $($script:UpdateLatest)" -ForegroundColor Yellow
    $previousVersion = $Version
    $script:Version = "dashboard-v$($script:UpdateLatest)"
    try { Install-Dashboard } catch { Write-MapsimError "update failed: $($_.Exception.Message)" }
    $script:Version = $previousVersion
  } else {
    Write-Host "dashboard is up to date ($($script:UpdateInstalled))." -ForegroundColor Green
  }
  Invoke-EaAutoUpdate
  Update-Refresh -Force
  Sync-UpdateTask
  Write-Host 'update pass finished - check each component result above.'
  Write-UpdateLog "update requested from the menu (dashboard $(Get-InstalledVersion), expert $(Get-EaInstalledVersion))."
}

function Update-Refresh([switch]$Force) {
  $script:UpdateInstalled = Get-InstalledVersion
  $latestTag = Get-LatestDashboardTag -Force:$Force
  $script:UpdateLatest = ''
  if ($latestTag) { $script:UpdateLatest = $latestTag -replace '^dashboard-v', '' }
  $script:UpdateAvailable = $false
  if ($script:UpdateLatest -and $script:UpdateInstalled -and (Test-NewerDashboardVersion $script:UpdateLatest $script:UpdateInstalled)) {
    $script:UpdateAvailable = $true
    return
  }
  # "Nothing new" is the one answer the cache cannot be trusted for: it may have
  # been written before the release that is now on GitHub. Ask once more before
  # telling the user the build is up to date.
  if (-not $Force -and $script:UpdateInstalled) {
    $freshTag = Get-LatestDashboardTag -Force
    $script:UpdateLatest = ''
    if ($freshTag) {
      $script:UpdateLatest = $freshTag -replace '^dashboard-v', ''
      $script:UpdateAvailable = Test-NewerDashboardVersion $script:UpdateLatest $script:UpdateInstalled
    }
  }
}

# The control center replaces its own installed copy when main publishes a newer
# one. Without this a fix can never reach a user who only opens the shortcut:
# the dashboard archive does not carry this file.
function Update-MenuSelf {
  # The published bytes are landed as bytes. Writing .Content with Set-Content
  # re-encoded the file: .Content is a decoded string that still opens with the
  # file's own byte-order mark, Set-Content wrote a second one in front of it,
  # and PowerShell then read line 1 as a command. The installed control center
  # started with "The term '?# Mapsim BOT...' is not recognized", and because the
  # param() block is no longer the first statement its switches were dead, so
  # -Status, -Bootstrap, -Uninstall and -RemoveService silently fell through to
  # the interactive menu. -OutFile keeps the encoding, the BOM and the endings.
  $tmp = "$MenuPath.new"
  try {
    New-Item -ItemType Directory -Force $MenuDir | Out-Null
    Invoke-WebRequest -Uri (Get-PinnedUrl $MenuPathInRepo) -OutFile $tmp -TimeoutSec 15 -UseBasicParsing
    $text = ''
    try { $text = [IO.File]::ReadAllText($tmp, [Text.Encoding]::UTF8) } catch { }
    if (-not $text) { return }
    if ($text -notmatch '(?m)^\$MapsimMenuVersion = ''([0-9][0-9.]*)''') { return }
    $remote = $Matches[1]
    # Published so the Versions block can tell the customer that a newer control
    # centre exists even in the session that has not started using it yet.
    $script:MenuRemoteVersion = $remote
    if (-not (Test-NewerDashboardVersion $remote $MapsimMenuVersion)) { return }
    if ($text -notmatch 'function Show-Menu') { return }
    Move-Item -Force $tmp $MenuPath
    $script:MenuRestartRequired = $true
    Write-Host "control center updated to $remote - it is used from the next start." -ForegroundColor Yellow
  } catch { } finally { if (Test-Path $tmp) { Remove-Item $tmp -Force -ErrorAction SilentlyContinue } }
}

function Invoke-StartupUpdateCheck {
  Update-MenuSelf
  $policy = Get-UpdatePolicy
  # auto also means background: the hourly task is created here, so a machine on
  # which the menu is opened once still receives every release after it.
  Sync-UpdateTask -Quiet
  if ($policy -eq 'off') { return }
  # Forced: acting on a cached tag is how a release published minutes ago stays
  # invisible for hours, which is exactly the "auto update does nothing" bug.
  Update-Refresh -Force
  $dashUp = [bool]$script:UpdateAvailable
  $didInstall = $false
  if ($dashUp -and $policy -eq 'auto') {
    Write-Host ''
    Write-Host "automatic update: $($script:UpdateInstalled) -> $($script:UpdateLatest)" -ForegroundColor Yellow
    $previousVersion = $Version
    $script:Version = "dashboard-v$($script:UpdateLatest)"
    try { Install-Dashboard } catch { Write-MapsimError "automatic update failed: $($_.Exception.Message)" }
    $script:Version = $previousVersion
    Update-Refresh -Force
    $didInstall = $true
  }
  if ($policy -eq 'auto') {
    Update-AgentComponent
    # The Expert has its own release channel on the same repository: a build
    # published today must reach the chart without anyone pressing anything.
    $eaBefore = Get-EaInstalledVersion
    Invoke-EaAutoUpdate
    if ((Get-EaInstalledVersion) -ne $eaBefore) { $didInstall = $true }
    if ($didInstall) { $null = Read-Host 'Press Enter to open the menu' }
    return
  }
  if ($dashUp) {
    Write-Host ''
    Write-Host "dashboard update available: $($script:UpdateInstalled) -> $($script:UpdateLatest) (menu 4 installs it)" -ForegroundColor Yellow
  }
  $eaLatest = Get-EaLatestVersion
  $eaCur = Get-EaInstalledVersion
  if ($eaLatest -and ((-not $eaCur) -or ($eaCur -ne $eaLatest))) {
    Write-Host ''
    Write-Host "Expert update available: $(if ($eaCur) { $eaCur } else { 'none' }) -> $eaLatest (menu 9 installs it)" -ForegroundColor Yellow
  }
}

function Show-UpdatePolicyMenu {
  while ($true) {
    Clear-Host
    $cur = Get-UpdatePolicy
    Write-Host ''
    Write-Host 'Mapsim updates'
    Write-Host "  current policy: $cur"
    Write-Host '  applies to: the dashboard, the Agent, the Expert Advisor and the menu itself'
    if ($cur -eq 'auto') {
      $taskPlain = 'not installed'
      if (Test-UpdateTaskInstalled) { $taskPlain = 'installed' }
      Write-Host "  hourly background check: $taskPlain"
    }
    Write-Host ''
    Write-Host '  1) notify - check when the menu starts and tell me (default)'
    Write-Host '  2) auto   - install a new version automatically, at menu start and every hour'
    Write-Host '  3) off    - never check for a new dashboard (the menu still fixes itself)'
    Write-Host '  4) check now'
    $a = Read-Host 'choose 1-4 (0 = back)'
    if ($a -eq '0') { return }
    switch ($a) {
      '1' { Set-UpdatePolicy 'notify'; Sync-UpdateTask; Write-Host 'policy: notify.' }
      '2' {
        Set-UpdatePolicy 'auto'; Write-Host 'policy: auto - a new release installs at menu start.'
        Sync-UpdateTask
      }
      '3' { Set-UpdatePolicy 'off'; Sync-UpdateTask; Write-Host 'policy: off.' }
      '4' {
        Write-Host 'checking GitHub ...'
        Update-Refresh -Force
        if (-not $script:UpdateLatest) { Write-MapsimError 'could not reach GitHub (offline or rate limited).' 'WARN' }
        elseif ($script:UpdateAvailable) { Write-Host "update available: $($script:UpdateInstalled) -> $($script:UpdateLatest) (menu 4 installs it)" -ForegroundColor Yellow }
        elseif ($script:UpdateInstalled) { Write-Host "dashboard is up to date ($($script:UpdateInstalled))." -ForegroundColor Green }
        else { Write-Host "latest release: $($script:UpdateLatest)" }
      }
      default { Write-Host 'please choose 1-4.' }
    }
    $null = Read-Host 'Press Enter to continue'
  }
}

function Read-Default([string]$Prompt, [string]$Default) {
  $a = Read-Host "$(Find-FaText $Prompt) [$Default]"
  if ([string]::IsNullOrWhiteSpace($a)) { return $Default }
  return $a
}

# ---------------------------------------------------------------- ui (colors, boxes, title)

$ESC = [char]27
$Red     = $ESC + '[0;31m'
$Green   = $ESC + '[0;32m'
$Yellow  = $ESC + '[1;33m'
$Blue    = $ESC + '[0;34m'
$Cyan    = $ESC + '[0;36m'
$Magenta = $ESC + '[0;35m'
$White   = $ESC + '[1;37m'
$NoColor = $ESC + '[0m'

$BlockCh = [string][char]0x2588
$BoxH    = [string][char]0x2500
$BoxV    = [string][char]0x2502
$BoxTL   = [string][char]0x250C
$BoxTR   = [string][char]0x2510
$BoxBL   = [string][char]0x2514
$BoxBR   = [string][char]0x2518
$BoxL    = [string][char]0x251C
$BoxR    = [string][char]0x2524

# Brand accent, sampled from the owner's mapsim-logo.jpeg: magenta #F213EF into
# purple #8311EC. The console speaks 24-bit ANSI and the window maps the same
# escape to a real colour, so an error carries the logo's own two colours instead
# of the nearest of the eight console ones.
$BrandA   = $ESC + '[38;2;242;19;239m'
$BrandB   = $ESC + '[38;2;131;17;236m'
$BrandDim = $ESC + '[38;2;96;44;150m'
$NodeCh   = [string][char]0x25CF
$LinkCh   = [string][char]0x2500

function Show-Title {
  # The console logo is block art: a window with a shaped, proportional font
  # paints it as a smear wider than the page, so the window gets a wordmark
  # built from real text and the console keeps the art it can draw.
  if ($script:GuiHost) {
    Write-Host ''
    Write-GuiWordmark
    Write-MenuVersionLine
    return
  }
  Write-Host ''
  Write-Host ($Magenta + '    ##   ##  #####  ######   ###### ####### ##   ##   #####   #####  #######'.Replace('#', $BlockCh) + $NoColor)
  Write-Host ($Magenta + '    ### ### ##   ## ##   ## ##      ##      ### ###  ##   ## ##   ##   ###  '.Replace('#', $BlockCh) + $NoColor)
  Write-Host ($Magenta + '    ## # ## ####### ######   #####  ####### ## # ##  ######  ##   ##   ###  '.Replace('#', $BlockCh) + $NoColor)
  Write-Host ($Magenta + '    ##   ## ##   ## ##           ## ##      ##   ##  ##   ## ##   ##   ###  '.Replace('#', $BlockCh) + $NoColor)
  Write-Host ($Magenta + '    ##   ## ##   ## ##      ######  ####### ##   ##  ######   #####    ###  '.Replace('#', $BlockCh) + $NoColor)
  Write-MenuVersionLine
}

# The one place a customer can read which menu he is running. The self-update
# gate compares numbers and replaces the file silently, so without this line
# "is my menu current?" can only be answered by opening the script - and every
# support call about a missing fix starts with that question.
function Get-MenuPlatformLabel {
  if ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) { return 'Windows' }
  if ([System.Environment]::OSVersion.VersionString -match 'Darwin') { return 'macOS' }
  if ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Unix) { return 'Linux' }
  return [string][System.Environment]::OSVersion.Platform
}

function Write-MenuVersionLine {
  $agentVersion = Get-AgentVersionLabel
  Write-Host ''
  Write-Host '  MAPSIM control center' -NoNewline -ForegroundColor Magenta
  Write-Host ('  menu ' + $MapsimMenuVersion) -NoNewline -ForegroundColor White
  Write-Host '  ·  ' -NoNewline -ForegroundColor DarkMagenta
  Write-Host (Get-MenuPlatformLabel) -NoNewline -ForegroundColor Cyan
  if ($agentVersion) {
    Write-Host '  ·  ' -NoNewline -ForegroundColor DarkMagenta
    Write-Host ('licence agent ' + $agentVersion) -NoNewline -ForegroundColor Green
  }
  Write-Host ''
}

# A padded cell of a fixed width can never line up in Persian: the script joins
# letters, so the width of a word is not the sum of its characters. Whenever the
# text is drawn without a console able to pad it - the window, and the console
# when it is showing Persian - the frame drops the vertical bars and the padding
# and keeps only a horizontal rule. English in the console keeps the full box.
function Test-PlainUi {
  return [bool]($script:GuiHost -or $script:MapsimLang -eq 'fa')
}

function Ui-Top {
  if (Test-PlainUi) {
    if ($script:GuiHost) { Write-GuiRule; return }
    Write-Host ($Cyan + ($BoxH * 79) + $NoColor); return
  }
  Write-Host ($Cyan + $BoxTL + ($BoxH * 79) + $BoxTR + $NoColor)
}
function Ui-Sep {
  if (Test-PlainUi) {
    if ($script:GuiHost) { Write-GuiRule; return }
    Write-Host ($Cyan + ($BoxH * 79) + $NoColor); return
  }
  Write-Host ($Cyan + $BoxL + ($BoxH * 79) + $BoxR + $NoColor)
}
function Ui-Bottom {
  if (Test-PlainUi) {
    if ($script:GuiHost) { Write-GuiRule; return }
    Write-Host ($Cyan + ($BoxH * 79) + $NoColor); return
  }
  Write-Host ($Cyan + $BoxBL + ($BoxH * 79) + $BoxBR + $NoColor)
}

function Ui-Row([string]$Label, [string]$Plain, [string]$Colored) {
  if (-not $Colored) { $Colored = $Plain }
  if (Test-PlainUi) {
    # 'label: value' with the label tinted, so a status reads as one sentence
    # instead of a padded table cell. The window aligns the line by language.
    $faLabel = Find-FaText $Label
    $faValue = Find-FaText $Plain
    $valueText = $faValue
    if ($Colored -ne $Plain) { $valueText = $Colored.Replace($Plain, $faValue) }
    Write-Host ('  ' + $Cyan + $faLabel + $NoColor + ': ' + $valueText)
    return
  }
  # The frame is fixed at 79 columns. A value wider than the cell (a long task
  # state, a timestamp rendered in another locale, a future field) used to push
  # the right border off the line and break the box. This is the only place that
  # knows the real width, so it clamps the plain text here; the colour codes are
  # dropped (plain is shown instead) only when a truncation actually happens.
  $lab = [Math]::Max(10, $Label.Length)
  $max = 77 - $lab - 2
  if ($Plain.Length -gt $max) {
    if ($max -gt 3) { $Plain = $Plain.Substring(0, $max - 3) + '...' }
    elseif ($max -gt 0) { $Plain = $Plain.Substring(0, $max) }
    else { $Plain = '' }
    $Colored = $Plain
  }
  $body = '{0,-10}: {1}' -f $Label, $Colored
  $plainBody = '{0,-10}: {1}' -f $Label, $Plain
  $pad = 79 - 2 - $plainBody.Length
  if ($pad -lt 0) { $pad = 0 }
  Write-Host ($Cyan + $BoxV + $NoColor + '  ' + $body + (' ' * $pad) + $Cyan + $BoxV + $NoColor)
}

function Ui-Item([string]$Num, [string]$Text) {
  $faText = Find-FaText $Text
  if (Test-PlainUi) {
    $shown = '{0,2}' -f $Num
    if ($script:MapsimLang -eq 'fa') { $shown = ConvertTo-FaDigits $shown }
    # A number written in front of a Persian sentence is laid out at the far left
    # of a line that is otherwise right aligned, so the row starts visually with
    # its number and ends with its text - the wrong end for a Persian reader.
    # Last in the line puts it back on the right, which is where a Persian list
    # keeps the number it is asking you to type.
    if ($script:GuiHost -and $script:MapsimLang -eq 'fa') {
      Write-Host ('   ' + $White + $faText + $NoColor + '   ' + $Magenta + '(' + $shown.Trim() + ')' + $NoColor)
      return
    }
    Write-Host ('   ' + $Magenta + $shown + $NoColor + ' - ' + $White + $faText + $NoColor)
    return
  }
  Write-Host ($Cyan + $BoxV + $NoColor + '   ' + $Magenta + ('{0,2}' -f $Num) + $NoColor + ' - ' + $White + ('{0,-71}' -f $Text) + $NoColor + $Cyan + $BoxV + $NoColor)
}

# A group title inside the frame. Without it a flat list of twelve numbered
# lines is a wall: the licence screen prints three of these so the customer can
# see which block answers which question.
function Ui-Head([string]$Text) {
  $faText = Find-FaText $Text
  if (Test-PlainUi) { Write-Host ('  ' + $Yellow + $faText + $NoColor); return }
  # Two leading spaces, then the title, then the pad to the 79-column right
  # border. It was "79 - 3", which left the title line one column short of the
  # separators above and below it - the "Versions & updates" bar visibly did not
  # meet its own frame.
  $pad = 79 - 2 - $Text.Length
  if ($pad -lt 0) { $pad = 0 }
  Write-Host ($Cyan + $BoxV + $NoColor + '  ' + $Yellow + $Text + $NoColor + (' ' * $pad) + $Cyan + $BoxV + $NoColor)
}

# ---------------------------------------------------------------- status tags
# A customer must see at a glance whether something is fine, needs attention or
# is broken, so every verdict is printed through these three tags and never as
# plain prose in a grey wall of text. The tag is coloured and the rest of the
# line carries the same tint, which is also what the window host can paint (it
# maps 31/32/33 to red/amber/green and ignores nothing).
function Get-TagText([string]$Kind) {
  switch ($Kind) {
    'OK'   { return '[ OK ]' }
    'WARN' { return '[WARN]' }
    'FAIL' { return '[FAIL]' }
  }
  return '[INFO]'
}

function Get-TagColor([string]$Kind) {
  switch ($Kind) {
    'OK'   { return $Green }
    'WARN' { return $Yellow }
    'FAIL' { return $Red }
  }
  return $Cyan
}

# A frame row whose value is a verdict: "Expert licence  [ OK ] active ...".
function Ui-Status([string]$Label, [string]$Kind, [string]$Text) {
  $plain = (Get-TagText $Kind) + ' ' + $Text
  Ui-Row $Label $plain ((Get-TagColor $Kind) + $plain + $NoColor)
}

# The same tag for a line outside the frame: the text is translated first and
# coloured afterwards, so the dictionary still matches the bare sentence.
function Write-Tag([string]$Kind, [string]$Text) {
  $tag = Find-FaText (Get-TagText $Kind)
  $line = '  ' + (Get-TagColor $Kind) + $tag + $NoColor + ' ' + (Find-FaText $Text)
  if ($Kind -eq 'FAIL' -or $Kind -eq 'WARN') { Write-MapsimError $line $Kind -Composed; return }
  Write-Host $line
}

# A quiet line under a result: what to do next, or why nothing was changed.
function Write-Hint([string]$Text) {
  Write-Host ('  ' + (Find-FaText $Text)) -ForegroundColor DarkGray
}

# ---------------------------------------------------------------- branded errors
# The owner's rule: no problem is ever shown as bare text. Every failure verdict
# and every error line goes through this one chokepoint, which puts the Mapsim
# network emblem and a brand rule above the message. The message itself is not
# rewritten - same sentence, same dictionary entry, same wording in both
# languages - so this stays a presentation layer.
#
# A console cannot animate, so it gets the static banner. The window shows the
# same error in a branded strip with the real logo and one slow sheen across it
# (Show-GuiError, near the window host).
#
# -Composed is for a caller that already translated and coloured its own line
# (Write-Tag translates the tag and the sentence separately, and joining them
# first would lose the dictionary match). Without it the text is translated here
# exactly as the Write-Host it replaces did.
function Write-MapsimError([string]$Text, [string]$Kind = 'FAIL', [switch]$Composed) {
  if ([string]::IsNullOrWhiteSpace($Text)) { return }
  if ($Kind -ne 'WARN') { $Kind = 'FAIL' }
  $line = $Text
  if (-not $Composed) {
    $tint = $(if ($Kind -eq 'WARN') { $Yellow } else { $Red })
    $line = '  ' + $tint + (Find-FaText $Text) + $NoColor
  }
  if ($script:GuiHost) {
    Show-GuiError $line $Kind
    Write-Host $line
    return
  }
  # Three nodes of the logo's ring, joined the way the logo joins them, then the
  # wordmark in one run and a brand rule out to the frame width. The wordmark is
  # a single colour run on purpose: split runs are reordered on a Persian page.
  $nodes = $BrandA + $NodeCh + $BrandB + $LinkCh + $BrandA + $NodeCh + $BrandB + $LinkCh + $BrandA + $NodeCh + $NoColor
  $head = '  ' + $nodes + ' ' + $BrandA + 'MAPSIM' + $NoColor + ' '
  Write-Host ($head + $BrandDim + ($LinkCh * 64) + $NoColor)
  Write-Host $line
}

function Choose-Port {
  $p = [int](Read-Default 'port' '8765')
  while (Test-PortListening $p) {
    Write-Host "port $p is busy."
    $p = [int](Read-Default 'choose another port' "$($p + 1)")
  }
  return $p
}

function Show-ServiceStatus {
  Write-Host 'auto-start task:'
  $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
  if ($task) {
    Write-Host '  installed : yes'
    $stateText = 'enabled (starts at the next logon)'
    if ($task.State -eq 'Disabled') { $stateText = 'no (choose 6 to enable it)' }
    Write-Host "  enabled   : $stateText"
    $runText = 'no'
    if ($task.State -eq 'Running') { $runText = 'yes' }
    Write-Host "  running   : $runText"
  } else {
    Write-Host '  installed : no (choose 2 to install it)'
    Write-Host '  enabled   : -'
    Write-Host '  running   : -'
  }
  $id = Get-DashboardPid
  $port = Get-CurrentPort
  if ($id) {
    Write-Host "  dashboard : pid $id, port $port"
    Write-Host ('  url       : ' + (Get-AccessUrl (Get-CurrentBind) $port))
  } else {
    Write-Host '  dashboard : not running'
  }
  Write-Host '  logs      : trimmed automatically above 256 KB'
}

function Invoke-ServiceAction([string]$Action) {
  if (-not (Test-Installed)) { Write-Host 'the dashboard is not installed yet - use menu 4.'; return }
  if (-not (Test-ServiceInstalled)) { Write-Host 'the auto-start task is not installed - choose 2 first.'; return }
  $port = Get-CurrentPort
  if ($Action -in @('start', 'restart')) {
    if (-not (Confirm-License)) { Write-Host "the dashboard was not $Action-ed."; return }
  }
  switch ($Action) {
    'start' {
      Start-ServiceTask
      Write-Host 'start requested.'
      if (Wait-Dashboard $port 15) { Write-Host ('dashboard is up: ' + (Get-AccessUrl (Get-CurrentBind) $port)) }
      else { Write-Host "it did not answer on port $port - see status (1)." }
    }
    'stop' {
      Stop-ServiceTask
      Stop-Dashboard | Out-Null
      Write-Host 'task stopped. It starts again at the next logon while it is enabled.'
    }
    'restart' {
      Restart-ServiceTask
      Write-Host 'restart requested.'
      if (Wait-Dashboard $port 15) { Write-Host ('dashboard is up: ' + (Get-AccessUrl (Get-CurrentBind) $port)) }
      else { Write-Host "it did not answer on port $port - see status (1)." }
    }
    'enable' {
      Enable-ServiceTask
      Write-Host 'enabled: the dashboard starts automatically at the next logon.'
    }
    'disable' {
      Disable-ServiceTask
      Write-Host 'disabled: it will not start automatically any more. The running dashboard keeps running until you stop it (4).'
    }
  }
}

function Show-ServiceMenu {
  while ($true) {
    Clear-Host
    Write-Host ''
    Write-Host 'auto-start task'
    $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    if ($task) {
      $stateText = 'enabled'
      if ($task.State -eq 'Disabled') { $stateText = 'disabled' }
      $runText = 'stopped'
      if ($task.State -eq 'Running') { $runText = 'running' }
      Write-Host ("  installed, {0}, {1} (port {2})" -f $stateText, $runText, (Get-CurrentPort))
    } else {
      Write-Host '  not installed'
    }
    Write-Host ''
    Write-Host '  1) Status / details'
    Write-Host '  2) Install and enable (start now and at every logon)'
    Write-Host '  3) Start now'
    Write-Host '  4) Stop now'
    Write-Host '  5) Restart now'
    Write-Host '  6) Enable at logon'
    Write-Host '  7) Disable at logon'
    Write-Host '  0) Back to the main menu'
    $m = Read-Default 'choose 1-7' '1'
    if ($m -eq '0') { return }
    switch ($m) {
      '1' { Show-ServiceStatus }
      '2' {
        if (Test-Installed) {
          if (-not (Confirm-License)) { Write-Host 'the task was not installed.'; $null = Read-Host "`nPress Enter to continue"; continue }
          Install-Service
          Write-Host 'task installed and enabled: the dashboard starts now and at every logon.'
        } else { Write-Host 'not installed yet - use menu 4.' }
      }
      '3' { Invoke-ServiceAction 'start' }
      '4' { Invoke-ServiceAction 'stop' }
      '5' { Invoke-ServiceAction 'restart' }
      '6' { Invoke-ServiceAction 'enable' }
      '7' { Invoke-ServiceAction 'disable' }
      default { Write-Host 'please choose 1-7.' }
    }
    $null = Read-Host "`nPress Enter to continue"
  }
}

# One line of the Versions block: what is installed, what is published, and the
# verdict. A part whose published version could not be read is never called up to
# date, and a part that is not installed at all is always counted as pending.
function Get-VersionRow([string]$Installed, [string]$Latest) {
  if (-not $Installed) { $Installed = 'not installed' }
  if (-not $Latest) {
    return @{ text = $Installed; kind = 'unknown' }
  }
  if ($Installed -eq 'not installed') {
    return @{ text = "$Installed -> $Latest"; kind = 'update' }
  }
  $isNewer = $false
  try {
    $isNewer = ([version]($Latest -replace '^v', '')) -gt ([version]($Installed -replace '^v', ''))
  } catch { }
  if ($isNewer) { return @{ text = "$Installed -> $Latest"; kind = 'update' } }
  return @{ text = "$Installed -> $Latest"; kind = 'ok' }
}

function Get-VersionColor([string]$Kind) {
  switch ($Kind) {
    'update'  { return $Yellow }
    'unknown' { return $Cyan }
  }
  return $Green
}

function Show-Menu {
  Invoke-StartupUpdateCheck
  while ($true) {
    Clear-Host
    $id = Get-DashboardPid
    if ($id) { $stPlain = "running (pid $id)"; $stCol = $Green + $stPlain + $NoColor }
    else { $stPlain = 'stopped'; $stCol = $Red + $stPlain + $NoColor }
    if (Test-Installed) { $appPlain = 'installed'; $appCol = $Green + $appPlain + $NoColor }
    else { $appPlain = 'not installed'; $appCol = $Red + $appPlain + $NoColor }
    $ea = Get-EaInstalledVersion
    $bindNow = Get-CurrentBind
    $portNow = Get-CurrentPort
    if ($bindNow -eq '0.0.0.0') { $acc = "internet (0.0.0.0) - port $portNow" }
    else { $acc = "local only - port $portNow" }
    $sysDrive = Get-PSDrive -Name ($env:SystemDrive.TrimEnd(':'))
    if ($null -ne $sysDrive.Used -and ($sysDrive.Used + $sysDrive.Free) -gt 0) {
      $totalGB = ($sysDrive.Used + $sysDrive.Free)
      $usedPct = [math]::Round($sysDrive.Used / $totalGB * 100)
      $diskLine = '{0} GB free of {1} GB ({2}% used)' -f [math]::Round($sysDrive.Free / 1GB, 1), [math]::Round($totalGB / 1GB, 1), $usedPct
      if ($usedPct -ge 90) { $diskCol = $Red } elseif ($usedPct -ge 75) { $diskCol = $Yellow } else { $diskCol = $Green }
    } else {
      $diskLine = 'unknown'
      $diskCol = $Yellow
    }

    Show-Title
    if ($script:MenuRestartRequired) { Write-Hint 'Close and reopen the menu to run the installed update.' }
    Ui-Top
    Ui-Row 'Dashboard' $stPlain $stCol
    Ui-Row 'App' $appPlain $appCol
    if (Test-ServiceInstalled) {
      $svcState = 'enabled'; if (-not (Test-ServiceEnabled)) { $svcState = 'disabled' }
      $svcRun = 'stopped'; if (Test-ServiceRunning) { $svcRun = 'running' }
      $svcPlain = "installed, $svcState, $svcRun"
      if ($svcRun -eq 'running') { $svcCol = $Green + $svcPlain + $NoColor }
      else { $svcCol = $Yellow + $svcPlain + $NoColor }
    } else {
      $svcPlain = 'not installed'
      $svcCol = $Yellow + $svcPlain + $NoColor
    }
    Ui-Row 'Dashboard autostart' $svcPlain $svcCol
    $renewTask = Get-ScheduledTask -TaskName $AgentTaskName -ErrorAction SilentlyContinue
    $renewText = 'not installed'
    if ($renewTask) {
      $renewText = [string]$renewTask.State
      $renewInfo = Get-ScheduledTaskInfo -TaskName $AgentTaskName -ErrorAction SilentlyContinue
      if ($renewInfo) {
        # LastRunTime / NextRunTime are DateTime objects. Their default text
        # follows the machine's locale (12/09/2026 vs 2026-09-12 vs 12/09/26,
        # with or without AM/PM) and carries seconds, so the very same task
        # produced rows of different width on different computers - and the
        # longest form overflowed the fixed 79-column frame. A fixed,
        # locale-independent, year-less, minute-precision format keeps the row
        # identical and inside the box everywhere.
        $inv = [Globalization.CultureInfo]::InvariantCulture
        $last = if ($renewInfo.LastRunTime -and $renewInfo.LastRunTime.Year -gt 1601) { $renewInfo.LastRunTime.ToString('MM-dd HH:mm', $inv) } else { '-' }
        $next = if ($renewInfo.NextRunTime -and $renewInfo.NextRunTime.Year -gt 1601) { $renewInfo.NextRunTime.ToString('MM-dd HH:mm', $inv) } else { '-' }
        $renewText += " | res $($renewInfo.LastTaskResult) | last $last | next $next"
      }
    }
    Ui-Row 'Agent renewal task' $renewText ($Cyan + $renewText + $NoColor)
    # The Expert's own licence: taken from the Agent, which reads it locally.
    $agentPlain = Get-AgentSummary
    if ($agentPlain -like 'ACTIVE*') { $agentCol = $Green + $agentPlain + $NoColor }
    elseif ($agentPlain -eq 'not activated') { $agentCol = $Yellow + $agentPlain + $NoColor }
    else { $agentCol = $Red + $agentPlain + $NoColor }
    Ui-Row 'Expert licence' $agentPlain $agentCol
    Ui-Row 'Access' $acc ($Cyan + $acc + $NoColor)
    Ui-Row 'Disk' $diskLine ($diskCol + $diskLine + $NoColor)
    if ($script:MapsimLang -eq 'fa') { $langPlain = 'Persian' } else { $langPlain = 'English' }
    Ui-Row 'Language' $langPlain ($Cyan + $langPlain + $NoColor)
    # ---------------------------------------------------------------- versions
    # The three parts of the product answer one question, so they are printed in
    # one block: installed -> published for each of them and a single verdict.
    # They used to sit on three unrelated rows of the status list, each carrying
    # its own idea of an update note in a different wording.
    Ui-Sep
    Ui-Head 'Versions & updates'
    $polPlain = Get-UpdatePolicy
    $rDash = Get-VersionRow (Get-InstalledVersion) $script:UpdateLatest
    $rMenu = Get-VersionRow $MapsimMenuVersion $script:MenuRemoteVersion
    $rEa = Get-VersionRow (Get-EaInstalledVersion) (Get-EaLatestVersion)
    Ui-Row 'Dashboard version' $rDash.text ((Get-VersionColor $rDash.kind) + $rDash.text + $NoColor)
    Ui-Row 'Menu version' $rMenu.text ((Get-VersionColor $rMenu.kind) + $rMenu.text + $NoColor)
    Ui-Row 'Expert version' $rEa.text ((Get-VersionColor $rEa.kind) + $rEa.text + $NoColor)
    $rAgent = Get-AgentVersionRow
    Ui-Row 'Agent version' $rAgent.text ((Get-VersionColor $rAgent.kind) + $rAgent.text + $NoColor)
    Ui-Row 'Policy' $polPlain ($Cyan + $polPlain + $NoColor)
    $updCount = 0
    $kinds = @($rDash.kind, $rMenu.kind, $rEa.kind, $rAgent.kind)
    foreach ($kind in $kinds) { if ($kind -eq 'update') { $updCount++ } }
    if ($updCount -gt 0) {
      if ($updCount -eq 1) { $shown = '1 part can be updated - press U' } else { $shown = "$updCount parts can be updated - press U" }
      Ui-Row 'Update' $shown ($Yellow + $shown + $NoColor)
    } elseif ($kinds -contains 'unknown') {
      $shown = 'some versions could not be verified'
      Ui-Row 'Update' $shown ($Yellow + $shown + $NoColor)
    } else {
      $shown = 'everything is up to date'
      Ui-Row 'Update' $shown ($Green + $shown + $NoColor)
    }
    Ui-Sep
    Ui-Item '1' 'Status'
    Ui-Item '2' 'Start dashboard'
    Ui-Item '3' 'Stop dashboard'
    Ui-Item '4' 'Install / update dashboard'
    Ui-Item '5' 'Service management (start/stop/restart/enable/disable)'
    Ui-Item '6' 'Remove auto-start service'
    Ui-Item '7' 'Access mode (local / internet)'
    Ui-Item '8' 'Uninstall / remove (menu, dashboard, agent, Expert)'
    Ui-Item '9' 'Expert Advisor: install / update'
    Ui-Item '10' 'Expert Advisor: version check'
    Ui-Item '11' 'Disk space / server storage'
    Ui-Item '12' 'License (one serial: Expert + dashboard)'
    Ui-Item '13' 'Update policy (notify / auto / off)'
    Ui-Item '14' 'Exit'
    Ui-Item 'L' 'Language: FA'
    # A letter, not a fifteenth number: pressing it must never move any of the
    # items a customer has memorised, and old guides keep pointing at 1-14.
    Ui-Item 'U' 'Update everything now'
    # Snapshot / data source is the Linux option 12. It stays a letter here so the
    # Windows numbers (12 = License in every guide on this machine) never shift.
    Ui-Item 'S' 'Snapshot file / data source'
    Ui-Bottom
    $c = Read-Host "`nEnter Number Of List"
    switch ($c) {
      '1' { Show-Status }
      '2' {
        if (-not (Test-Installed)) { Write-Host 'not installed yet - use menu 4.'; continue }
        if (-not (Confirm-License)) { continue }
        Write-Host 'how should the dashboard be reachable?'
        Write-Host '  1) local only   (this computer, http://127.0.0.1)'
        Write-Host '  2) internet     (any device + this computer, one ready link)'
        $m = Read-Default 'choose 1 or 2' '1'
        if ($m -eq '2') { $bind = '0.0.0.0' } else { $bind = '127.0.0.1' }
        $port = Choose-Port
        $oldId = Get-DashboardPid
        if ($oldId) {
          Write-Host "the dashboard is already running (pid $oldId, port $(Get-CurrentPort), bind $(Get-CurrentBind))."
          $a = Read-Default 'stop it and restart with the new settings? (y/n)' 'y'
          if ($a -ne 'y') { Write-Host 'cancelled - the running dashboard was not changed.'; continue }
          Stop-Dashboard
        }
        Start-Dashboard $bind $port
      }
      '3' { Stop-Dashboard }
      '4' {
        try { Install-Dashboard; Update-Refresh -Force }
        catch { Write-MapsimError "update failed: $($_.Exception.Message)" }
      }
      '5' { Show-ServiceMenu }
      '6' {
        if (-not (Test-ServiceInstalled)) { Write-Host 'no service is installed.'; continue }
        $a = Read-Default 'remove the auto-start service? (y/n)' 'y'
        if ($a -eq 'y') { Remove-Service; Write-Host 'service removed (the app itself stays installed).' }
      }
      '7' {
        if (-not (Test-Installed)) { Write-Host 'not installed yet - use menu 4.'; continue }
        Write-Host "current bind: $(Get-CurrentBind)"
        Write-Host 'local only: the dashboard opens on this computer without a login (the licence is still checked).'
        Write-Host 'internet: one ready link opens the dashboard on any device (no username, no password).'
        Write-Host '  1) local only'
        Write-Host '  2) internet (any device on your network / the internet)'
        $m = Read-Default 'choose 1 or 2' '1'
        $wasRunning = [bool](Get-DashboardPid)
        if ($m -eq '2') { Write-EnvFile '0.0.0.0'; Write-Host 'saved: internet access on 0.0.0.0.' }
        else { Write-EnvFile '127.0.0.1'; Write-Host 'saved: local only.' }
        if ($wasRunning) {
          $a = Read-Default 'restart the dashboard now? (y/n)' 'y'
          if ($a -eq 'y') {
            $port = Choose-Port
            if (-not (Confirm-License)) { Write-Host 'the dashboard was not restarted.'; continue }
            Stop-Dashboard
            Start-Dashboard (Get-CurrentBind) $port
          }
        }
      }
      '8' { Show-UninstallMenu; if ($script:MenuRemoved) { return } }
      '9' {
        $latest = Get-EaLatestVersion
        if (-not $latest) { Write-Host 'error: could not reach GitHub to find the latest Expert version.'; continue }
        $cur = Get-EaInstalledVersion
        if ($cur -and $cur -eq $latest) {
          $a = Read-Default "version $cur is already installed - reinstall? (y/n)" 'y'
          if ($a -ne 'y') { continue }
        }
        Install-Ea $latest
      }
      '10' { Show-EaStatus }
      '11' { Show-Disk }
      '12' { Show-LicenseMenu }
      '13' { Show-UpdatePolicyMenu }
      '14' { Write-Host 'bye.'; return }
      'u' { Update-EverythingNow }
      's' { Show-SnapshotMenu }
      'l' {
        if ($script:MapsimLang -eq 'fa') { $script:MapsimLang = 'en' } else { $script:MapsimLang = 'fa' }
        New-Item -ItemType Directory -Force $ConfigDir | Out-Null
        Set-Content -Path $MenuLangFile -Value $script:MapsimLang -Encoding ASCII
        if ($script:MapsimLang -eq 'fa') {
          # Switching to Persian in a console session must open the window now:
          # a console cannot draw Persian, so it must never fall back to one.
          Initialize-MapsimHost
          Set-GuiLanguage
          Write-Host 'زبان فارسی فعال شد.'
        } else {
          # English belongs to the console: it gets its box frame and its padded
          # rows back. Leaving the window open painted an English page into a
          # right-to-left log, which is the broken English layout reported.
          Close-MapsimHost
          Write-Host 'English is active.'
        }
        continue
      }
      default { Write-Host 'please choose 1-14, U, S or L.' }
    }
    $null = Read-Host "`nPress Enter to continue"
  }
}

# ---------------------------------------------------------------- expert advisor

$EaState = Join-Path $ConfigDir 'ea-state.env'
# The Expert is installed in its own folder under Experts, exactly as the
# published package carries it (Expert\Meta_trader_5\Experts\Mapsim_Assistance_Bot).
# A flat file in Experts used to be dropped next to every other Expert a customer
# has, and MetaTrader's Navigator listed the product unnamed beside them.
$EaSubFolder = 'Mapsim_Assistance_Bot'

# The newest published Expert. Cached like the dashboard tag, because the menu
# now shows it on every repaint; -Force skips the cache for anything the user
# asked for explicitly and for the automatic pass.
function Get-EaLatestVersion([switch]$Force) {
  $script:EaReleaseRef = ''; $script:EaReleaseVersion = ''; $script:EaCatalogueSha = ''
  try {
    $cache = $null
    if (-not $Force -and (Test-Path $EaCacheFile)) {
      $candidate = Get-Content $EaCacheFile -Raw | ConvertFrom-Json
      $age = [DateTimeOffset]::Now.ToUnixTimeSeconds() - [int64]$candidate.checked
      if ($candidate.schema -eq 2 -and $age -ge 0 -and $age -lt $UpdateCacheTtl) { $cache = $candidate }
    }
    if (-not $cache) {
      $path = 'Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/targets.env'
      $url = Get-PinnedUrl $path
      if ($url -notmatch '/([a-f0-9]{40})/Expert/') { throw 'An immutable Expert revision could not be resolved.' }
      $ref = $Matches[1]
      $raw = (Invoke-WebRequest -Uri $url -TimeoutSec 15 -UseBasicParsing).Content
      if ($raw -is [byte[]]) { $raw = [Text.Encoding]::UTF8.GetString($raw) }
      $catalogue = Read-EaBuildText ([string]$raw -split "`r?`n")
      if (-not $catalogue -or $catalogue.version -notmatch '^\d+\.\d+\.\d+$' -or $catalogue.schema -ne 1) {
        throw 'The Expert catalogue does not declare its actual code version.'
      }
      $hasher = [Security.Cryptography.SHA256]::Create()
      try { $sha = ([BitConverter]::ToString($hasher.ComputeHash([Text.Encoding]::UTF8.GetBytes([string]$raw)))).Replace('-', '').ToLowerInvariant() }
      finally { $hasher.Dispose() }
      $cache = @{ schema = 2; checked = [DateTimeOffset]::Now.ToUnixTimeSeconds(); version = "v$($catalogue.version)"; ref = $ref; sha = $sha }
      New-Item -ItemType Directory -Force $ConfigDir | Out-Null
      $cache | ConvertTo-Json | Set-Content -Path $EaCacheFile -Encoding ASCII
    }
    if ($cache.ref -notmatch '^[a-f0-9]{40}$' -or $cache.sha -notmatch '^[a-f0-9]{64}$' -or $cache.version -notmatch '^v\d+\.\d+\.\d+$') { return '' }
    $script:EaReleaseRef = [string]$cache.ref
    $script:EaReleaseVersion = [string]$cache.version
    $script:EaCatalogueSha = [string]$cache.sha
    return $script:EaReleaseVersion
  } catch { return '' }
}

function Get-EaInstalledVersion {
  if (Test-Path $EaState) {
    $line = Get-Content $EaState | Where-Object { $_ -match '^EA_VERSION=' } | Select-Object -Last 1
    if ($line) { return $line -replace '^EA_VERSION=', '' }
  }
  return ''
}

function Find-Mql5Folders {
  $found = @()
  $termRoot = Join-Path $env:APPDATA 'MetaQuotes\Terminal'
  if (Test-Path $termRoot) {
    $found += Get-ChildItem $termRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
      $m = Join-Path $_.FullName 'MQL5'
      if (Test-Path $m) { $m }
    }
  }
  foreach ($pf in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
    if ($pf -and (Test-Path $pf)) {
      $found += Get-ChildItem $pf -Directory -Filter 'MetaTrader*' -ErrorAction SilentlyContinue | ForEach-Object {
        $m = Join-Path $_.FullName 'MQL5'
        if (Test-Path $m) { $m }
      }
    }
  }
  return $found
}

# Identity of the Expert that is installed here. "v24.0.47" is a tag, and a tag is
# a pointer, not a promise: when a binary is committed to main without a new tag,
# every install keeps downloading the older file while the repository looks fixed.
# The digest is what tells the two cases apart, so it is recorded and shown.
function Get-EaFileSha256([string]$Path) {
  if (-not $Path -or -not (Test-Path $Path)) { return '' }
  try { return (Get-FileHash -Algorithm SHA256 -Path $Path).Hash.ToLowerInvariant() } catch { return '' }
}

function Get-EaInstalledSha {
  if (Test-Path $EaState) {
    $line = Get-Content $EaState | Where-Object { $_ -match '^EA_SHA256=' } | Select-Object -Last 1
    if ($line) { return $line -replace '^EA_SHA256=', '' }
  }
  return ''
}

# When the last Expert was put on this machine, in local time, or $null when the
# state file predates this field. The refusal line in MetaTrader's log carries a
# clock time but no date, and without a moment to compare it with, an old refusal
# would be reported as a new one forever.
function Get-EaInstalledAt {
  if (-not (Test-Path $EaState)) { return $null }
  $line = Get-Content $EaState | Where-Object { $_ -match '^EA_INSTALLED_AT=' } | Select-Object -Last 1
  if (-not $line) { return $null }
  $seconds = [int64]0
  if (-not [int64]::TryParse(($line -replace '^EA_INSTALLED_AT=', ''), [ref]$seconds)) { return $null }
  try { return [DateTimeOffset]::FromUnixTimeSeconds($seconds).LocalDateTime } catch { return $null }
}

# MetaTrader does not answer the installer when it refuses to load an Expert - it
# writes a line in its own log and that is all anyone gets:
#   your CPU architecture does not allow to run the file 'X.ex5': AVX2 required,
#   you have X64 only
# The published .ex5 is compiled for one instruction set (MetaEditor offers X64
# Regular, AVX, AVX2+FMA3 and AVX512+FMA3; only X64 Regular runs everywhere), so
# this is the real test of whether the file on this machine can ever be attached.
# It reads evidence instead of guessing from a file name.
function Get-EaLoadFault([string[]]$Mql5List) {
  $since = Get-EaInstalledAt
  $stale = $null
  foreach ($offset in @(0, 1)) {
    $day = (Get-Date).AddDays(-$offset)
    $name = $day.ToString('yyyyMMdd') + '.log'
    foreach ($mql5 in @($Mql5List)) {
      $log = Join-Path (Join-Path $mql5 'Logs') $name
      if (-not (Test-Path $log)) { continue }
      try {
        $hit = @(Select-String -Path $log -Pattern 'CPU architecture does not allow' -ErrorAction SilentlyContinue |
                  Where-Object { $_.Line -match 'Mapsim_Assistance_Bot[^''"\s]*\.ex5' })
      } catch { continue }
      if ($hit.Count -eq 0) { continue }
      $line = [string]$hit[$hit.Count - 1].Line
      $fresh = $true
      if ($since -and $line -match '(\d{1,2}):(\d{2}):(\d{2})') {
        $hh = [int]$Matches[1]; $mm = [int]$Matches[2]; $ss = [int]$Matches[3]
        try {
          $when = Get-Date -Year $day.Year -Month $day.Month -Day $day.Day -Hour $hh -Minute $mm -Second $ss
          $fresh = $when -ge $since
        } catch { $fresh = $true }
      }
      if ($fresh) { return [pscustomobject]@{ fresh = $true; line = $line } }
      if (-not $stale) { $stale = [pscustomobject]@{ fresh = $false; line = $line } }
    }
  }
  return $stale
}

function Get-EaRequiredArch([string]$Line) {
  if ($Line -match '(?i)(AVX512|AVX2|AVX|SSE4\.?2?|X64)\s+required') { return $Matches[1].ToUpperInvariant() }
  return ''
}

# The tag is what an install downloads, main is what the maintainer pushed. Both
# blobs are asked for by name; the contents API answers with the object id, and two
# different ids mean the published tag no longer holds the newest build. Nothing
# here is fatal: a rate limit returns an empty string, exactly like no drift.
function Get-EaTagDrift([string]$Version) {
  if (-not $Version) { return '' }
  $path = "Expert/Meta_trader_5/Experts/$EaSubFolder/Mapsim_Assistance_Bot.ex5"
  try {
    $tag = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/contents/$path?ref=$Version" -TimeoutSec 15
    $head = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/contents/$path?ref=main" -TimeoutSec 15
    if ($tag.sha -and $head.sha -and [string]$tag.sha -ne [string]$head.sha) {
      return "the tag $Version is not the newest Expert build"
    }
  } catch { }
  return ''
}

# ---------------------------------------------------------------- build targets
#
# MetaEditor compiles an Expert for one instruction set at a time. A CPU that lacks
# those instructions does not run the file more slowly: the terminal refuses it. So
# the repository publishes a build per CPU target and lists them in
# Expert/Builds/targets.env, written by Tools/ea-builds.ps1 from the real files:
#
#   schema|1
#   default|x64-regular
#   packaged|Expert/Meta_trader_5/Experts/.../Mapsim_Assistance_Bot.ex5
#   id|present|rank|requires|sha256|bytes|install_as|path
#
# Reading the list instead of a file name is the point. rank orders the targets from
# most portable to most specific, requires names the CPU flags a build needs,
# sha256 lets this menu prove the file it downloaded is the file that was measured
# when it was published, and install_as says what the file must be called once it is
# on the customer's disk - MetaTrader lists an Expert by its file name, so every
# build arrives under the same name whatever the repository calls it.
function Read-EaBuildText([string[]]$Lines) {
  $rows = @(); $default = 'x64-regular'; $packaged = ''; $schema = 0; $codeVersion = ''
  foreach ($line in @($Lines)) {
    $t = ([string]$line).Trim()
    if (-not $t -or $t.StartsWith('#')) { continue }
    $f = $t.Split('|')
    if ($f.Count -lt 8) {
      if ($f.Count -ne 2) { continue }
      if ($f[0] -eq 'default') { $default = [string]$f[1] }
      elseif ($f[0] -eq 'packaged') { $packaged = [string]$f[1] }
      elseif ($f[0] -eq 'expert_version') { $codeVersion = [string]$f[1] }
      elseif ($f[0] -eq 'schema') { [void][int]::TryParse([string]$f[1], [ref]$schema) }
      continue
    }
    $rank = 0; [void][int]::TryParse([string]$f[2], [ref]$rank)
    $bytes = [int64]0; [void][int64]::TryParse([string]$f[5], [ref]$bytes)
    $rows += [pscustomobject]@{
      id = [string]$f[0]
      present = ([string]$f[1] -eq '1')
      rank = $rank
      requires = @([string]$f[3] -split '\+' | Where-Object { $_ })
      sha256 = [string]$f[4]
      bytes = $bytes
      install_as = [string]$f[6]
      path = [string]$f[7]
    }
  }
  if ($rows.Count -eq 0) { return $null }
  return [pscustomobject]@{ default = $default; packaged = $packaged; schema = $schema; version = $codeVersion; rows = $rows }
}

function Read-EaBuildCatalogue([string]$Dir) {
  $file = Join-Path $Dir 'targets.env'
  if (-not (Test-Path $file)) { return $null }
  try { return Read-EaBuildText @(Get-Content $file -ErrorAction SilentlyContinue) } catch { return $null }
}

# The same catalogue for a version that is not downloaded, read straight from the
# tag. A few hundred bytes, so the status screen can show what the product publishes
# without pulling a repository archive across the internet first. A tag is an
# immutable address, which is why this needs no commit pinning: only main can be
# served from a stale cache.
function Get-EaBuildCatalogue([string]$Version) {
  if (-not $Version) { return $null }
  try {
    $ref = $Version
    if ($script:EaReleaseVersion -eq $Version -and $script:EaReleaseRef) { $ref = $script:EaReleaseRef }
    $url = "https://raw.githubusercontent.com/$Repo/$ref/Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/targets.env"
    $raw = (Invoke-WebRequest -Uri $url -TimeoutSec 15 -UseBasicParsing).Content
    if ($raw -is [byte[]]) { $raw = [Text.Encoding]::UTF8.GetString($raw) }
    return Read-EaBuildText ([string]$raw -split "`r?`n")
  } catch { return $null }
}

# PF_AVX=39, PF_AVX2=40 and PF_AVX512F=41 are documented and supported since
# Windows 10 2004. They include OS support, unlike raw CPUID.
# https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-isprocessorfeaturepresent
# FMA has no PF constant: never infer it from AVX2 or a CPU model name.
function Get-EaWindowsCpuFlags {
  if (-not ('Mapsim.CpuCapabilities' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace Mapsim {
    public static class CpuCapabilities {
        [DllImport("kernel32.dll")]
        public static extern bool IsProcessorFeaturePresent(uint feature);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr VirtualAlloc(IntPtr address, UIntPtr size, uint type, uint protection);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool VirtualProtect(IntPtr address, UIntPtr size, uint protection, out uint old);
        [DllImport("kernel32.dll")]
        private static extern bool VirtualFree(IntPtr address, UIntPtr size, uint type);
        [DllImport("kernel32.dll")]
        private static extern bool FlushInstructionCache(IntPtr process, IntPtr address, UIntPtr size);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate void ReadEcx(out int ecx);
        public static bool HasFma() {
            if (IntPtr.Size != 8) return false;
            // Fixed x64 CPUID leaf 1 shim; no SIMD instructions are executed.
            // push rbx; mov r8,rcx; mov eax,1; xor ecx,ecx; cpuid;
            // mov [r8],ecx; pop rbx; ret. RBX is preserved per Windows x64 ABI.
            byte[] code = { 0x53, 0x49, 0x89, 0xc8, 0xb8, 1, 0, 0, 0,
                            0x31, 0xc9, 0x0f, 0xa2, 0x41, 0x89, 0x08, 0x5b, 0xc3 };
            UIntPtr size = new UIntPtr((uint)code.Length);
            IntPtr page = VirtualAlloc(IntPtr.Zero, size, 0x3000, 0x04);
            if (page == IntPtr.Zero) return false;
            try {
                Marshal.Copy(code, 0, page, code.Length);
                uint old;
                // Writable then executable, never writable and executable together.
                if (!VirtualProtect(page, size, 0x20, out old)) return false;
                if (!FlushInstructionCache(new IntPtr(-1), page, size)) return false;
                ReadEcx read = (ReadEcx)Marshal.GetDelegateForFunctionPointer(page, typeof(ReadEcx));
                int ecx;
                read(out ecx);
                return (ecx & (1 << 12)) != 0;
            } finally { VirtualFree(page, UIntPtr.Zero, 0x8000); }
        }
    }
}
'@ -ErrorAction Stop
  }
  $flags = @()
  if ([Mapsim.CpuCapabilities]::IsProcessorFeaturePresent(39)) {
    $flags += 'avx'
    if ([Mapsim.CpuCapabilities]::IsProcessorFeaturePresent(40)) { $flags += 'avx2' }
    if ([Mapsim.CpuCapabilities]::IsProcessorFeaturePresent(41)) { $flags += 'avx512f' }
    try { if ([Mapsim.CpuCapabilities]::HasFma()) { $flags += 'fma' } } catch { }
  }
  return $flags
}

function Get-EaCpuProfile {
  $arch = [string]$env:PROCESSOR_ARCHITECTURE
  if ($env:PROCESSOR_ARCHITEW6432) { $arch = [string]$env:PROCESSOR_ARCHITEW6432 }
  $name = ''
  try {
    $key = 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0'
    $name = [string](Get-ItemProperty -Path $key -ErrorAction SilentlyContinue).ProcessorNameString
  } catch { }
  $flags = @()
  $detectable = $false
  $why = 'CPU instruction-set detection unavailable; using the portable build'
  if ($arch -match 'ARM') {
    $detectable = $true
    $why = 'ARM64 emulation uses the portable build conservatively'
  } elseif ($arch -eq 'AMD64' -and [IntPtr]::Size -eq 8) {
    try {
      $flags = @(Get-EaWindowsCpuFlags)
      $detectable = $true
      $why = 'instruction sets verified by Windows; FMA checked separately with CPUID'
    } catch { }
  }
  return [pscustomobject]@{ arch = $arch; name = ($name -replace '\s+', ' ').Trim(); flags = $flags; detectable = $detectable; why = $why }
}

# portable | best | pin:<target>. -ExpertBuild wins over the environment, and the
# environment over the default, so an unattended run can be steered without editing
# anything and a typed command still beats both.
function Get-EaBuildPolicy([string]$Requested) {
  $r = [string]$Requested
  if (-not $r) { $r = [string]$env:MAPSIM_EA_BUILD }
  $r = $r.Trim().ToLowerInvariant()
  if (-not $r) { return [pscustomobject]@{ mode = 'best'; pin = '' } }
  if ($r -in @('portable', 'default', 'regular', 'safe')) { return [pscustomobject]@{ mode = 'portable'; pin = '' } }
  if ($r -in @('best', 'auto', 'fastest', 'maximum')) { return [pscustomobject]@{ mode = 'best'; pin = '' } }
  if ($r.StartsWith('pin:')) { $r = $r.Substring(4) }
  return [pscustomobject]@{ mode = 'pin'; pin = $r }
}

# The build to put on this machine, and one sentence saying why - because a customer
# who is told 'avx2' without a reason has no way to ask whether the menu was clever
# or lucky.
function Select-EaBuild($catalogue, $profile, $policy) {
  $present = @($catalogue.rows | Where-Object { $_.present -and $_.sha256 -and $_.path })
  if ($present.Count -eq 0) {
    return [pscustomobject]@{ row = $null; kind = $policy.mode; why = 'the catalogue lists no published build' }
  }
  $byId = @{}
  foreach ($r in $present) { $byId[[string]$r.id] = $r }
  $sorted = @($present | Sort-Object { -[int]$_.rank })
  if ($policy.mode -eq 'pin') {
    if ($byId.ContainsKey($policy.pin)) {
      $pinned = $byId[$policy.pin]
      if (@($pinned.requires).Count -gt 0 -and (-not $profile.detectable -or @($pinned.requires | Where-Object { $profile.flags -notcontains $_ }).Count -gt 0)) {
        return [pscustomobject]@{ row = $null; kind = 'pin'; why = "the $($policy.pin) requirements are not verified on this machine" }
      }
      return [pscustomobject]@{ row = $pinned; kind = 'pin'; why = "asked for the $($policy.pin) build" }
    }
    return [pscustomobject]@{ row = $null; kind = 'pin'; why = "no published build called '$($policy.pin)' (published: $(@($sorted | ForEach-Object { $_.id }) -join ', '))" }
  }
  if ($policy.mode -eq 'portable') {
    if ($byId.ContainsKey([string]$catalogue.default) -and @($byId[[string]$catalogue.default].requires).Count -eq 0) {
      return [pscustomobject]@{ row = $byId[[string]$catalogue.default]; kind = 'portable'; why = "the default build runs on every 64-bit CPU" }
    }
    return [pscustomobject]@{ row = $null; kind = 'portable'; why = 'the portable build is missing; no accelerated build can substitute for it' }
  }
  # best: use the CPU flags when the system publishes them.
  if ($profile.detectable) {
    $capable = @($present | Where-Object {
        $row = $_
        @($row.requires | Where-Object { $profile.flags -notcontains $_ }).Count -eq 0
      })
    if ($capable.Count -gt 0) {
      $picked = @($capable | Sort-Object { -[int]$_.rank })[0]
      return [pscustomobject]@{ row = $picked; kind = 'best'; why = "this CPU reports $(@($picked.requires) -join '+'), and no published build asks for more" }
    }
    $fallback = $byId[[string]$catalogue.default]
    if ($fallback -and @($fallback.requires).Count -eq 0) {
      return [pscustomobject]@{ row = $fallback; kind = 'best'; why = 'this CPU reports no accelerated instruction set, so the portable build is the only one it can run' }
    }
  }
  $fallback = $byId[[string]$catalogue.default]
  if ($fallback -and @($fallback.requires).Count -eq 0) {
    return [pscustomobject]@{ row = $fallback; kind = 'portable'; why = 'CPU instruction-set detection unavailable; using the portable build' }
  }
  return [pscustomobject]@{ row = $null; kind = 'best'; why = 'no published build has verified support on this machine' }
}

function Get-EaInstalledTarget {
  if (Test-Path $EaState) {
    $line = Get-Content $EaState | Where-Object { $_ -match '^EA_TARGET=' } | Select-Object -Last 1
    if ($line) { return $line -replace '^EA_TARGET=', '' }
  }
  return ''
}

# The usual order of events is: the menu installs an accelerated build, closes, and
# only then does the customer restart MetaTrader - which is when the terminal decides
# it cannot run the file. Nothing is printed at that moment, so the refusal is read
# on the next run of this menu and answered there, by installing the portable build
# from the same version. It is not done silently: the line above the install says what
# was refused and what replaces it.
function Get-EaSelectedFolders {
  if (-not (Test-Path $EaState)) { return @() }
  $line = Get-Content $EaState | Where-Object { $_ -match '^EA_MQL5=' } | Select-Object -Last 1
  if (-not $line) { return @() }
  return @(($line -replace '^EA_MQL5=', '') -split ';' | Where-Object { $_ -and (Test-Path -LiteralPath $_) })
}

function Repair-EaBuild {
  $version = Get-EaInstalledVersion
  if (-not $version) { return $false }
  $target = Get-EaInstalledTarget
  if (-not $target -or $target -eq 'unlabelled' -or $target -eq 'x64-regular') { return $false }
  $fault = Get-EaLoadFault @(Get-EaSelectedFolders)
  if (-not ($fault -and $fault.fresh)) { return $false }
  Write-Host "MetaTrader refused the $target Expert on this machine - installing the portable build of $version."
  Install-Ea $version -Auto -Build portable
  return $true
}

function Resolve-EaBuildFile([string]$Root, $Row) {
  if ($Row.id -notmatch '^[a-z0-9][a-z0-9-]*$' -or $Row.install_as -cne 'Mapsim_Assistance_Bot.ex5' -or
      $Row.path -cnotin @("Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/$($Row.id)/Mapsim_Assistance_Bot.ex5", "Expert/Builds/$($Row.id)/Mapsim_Assistance_Bot.ex5") -or
      $Row.sha256 -notmatch '^[a-f0-9]{64}$' -or [int64]$Row.bytes -le 0) {
    throw 'Invalid Expert build metadata.'
  }
  $file = Get-Item -LiteralPath (Join-Path $Root $Row.path) -ErrorAction Stop
  if ($file.Length -ne [int64]$Row.bytes -or (Get-EaFileSha256 $file.FullName) -cne $Row.sha256) {
    throw "The $($Row.id) build does not match its published size and digest."
  }
  return $file
}

function New-EaFileOperation([string]$Source, [string]$Destination, [string]$Sha = '', [int64]$Bytes = -1) {
  if ($Source) {
    if (-not $Sha) { $Sha = Get-EaFileSha256 $Source }
    if ($Bytes -lt 0) { $Bytes = (Get-Item -LiteralPath $Source -ErrorAction Stop).Length }
  }
  return @{source=$Source; destination=[IO.Path]::GetFullPath($Destination); sha=$Sha; bytes=$Bytes}
}

function Set-EaTransactionFile($Operation) {
  if (-not $Operation.source) { [IO.File]::Delete($Operation.destination) }
  elseif ($Operation.existed) { [IO.File]::Replace($Operation.stage, $Operation.destination, [NullString]::Value) }
  else { [IO.File]::Move($Operation.stage, $Operation.destination) }
}

function Invoke-EaFileTransaction([object[]]$Operations) {
  $backup = Join-Path $ConfigDir ('ea-backups\' + [guid]::NewGuid().ToString('N'))
  $prepared = @(); $applied = @(); $seen = @{}
  try {
    foreach ($op in $Operations) {
      if ($seen.ContainsKey($op.destination)) { throw "Duplicate Expert transaction destination: $($op.destination)" }
      $seen[$op.destination] = $true
      $op.existed = Test-Path -LiteralPath $op.destination -PathType Leaf
      if ($op.source) {
        if ($op.sha -notmatch '^[a-f0-9]{64}$' -or $op.bytes -lt 0 -or
            (Get-EaFileSha256 $op.source) -cne $op.sha -or (Get-Item -LiteralPath $op.source).Length -ne $op.bytes) {
          throw 'Expert source integrity verification failed.'
        }
        if ($op.existed -and (Get-EaFileSha256 $op.destination) -ceq $op.sha -and
            (Get-Item -LiteralPath $op.destination).Length -eq $op.bytes) { continue }
      } elseif (-not $op.existed) { continue }
      $op.stage = Join-Path (Split-Path $op.destination -Parent) ([guid]::NewGuid().ToString('N') + '.new')
      $op.saved = Join-Path $backup ($prepared.Count.ToString() + '-' + [IO.Path]::GetFileName($op.destination))
      $prepared += $op
      New-Item -ItemType Directory -Force (Split-Path $op.destination -Parent) | Out-Null
      if ($op.existed) {
        $handle = $null
        try {
          $handle = [IO.File]::Open($op.destination, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        } catch { throw "Expert update blocked by a locked or unwritable file: $($op.destination). Close MT5 and retry; no files were replaced." }
        finally { if ($handle) { $handle.Dispose() } }
        New-Item -ItemType Directory -Force $backup | Out-Null
        Copy-Item -LiteralPath $op.destination -Destination $op.saved -ErrorAction Stop
        if ((Get-EaFileSha256 $op.saved) -cne (Get-EaFileSha256 $op.destination)) { throw 'Expert backup verification failed.' }
      }
      if ($op.source) {
        Copy-Item -LiteralPath $op.source -Destination $op.stage -ErrorAction Stop
        if ((Get-EaFileSha256 $op.stage) -cne $op.sha -or (Get-Item -LiteralPath $op.stage).Length -ne $op.bytes) {
          throw 'Expert staging verification failed.'
        }
      }
    }
    foreach ($op in $prepared) {
      Set-EaTransactionFile $op
      $applied += $op
      if ($op.source -and ((Get-EaFileSha256 $op.destination) -cne $op.sha -or
          (Get-Item -LiteralPath $op.destination).Length -ne $op.bytes)) { throw 'Installed Expert read-back failed.' }
      if (-not $op.source -and (Test-Path -LiteralPath $op.destination)) { throw 'Stale Expert removal failed.' }
    }
  } catch {
    $failure = $_; $rollbackFailed = @()
    for ($i = $applied.Count - 1; $i -ge 0; $i--) {
      $op = $applied[$i]
      try {
        if ($op.existed) {
          Copy-Item -LiteralPath $op.saved -Destination $op.stage -Force -ErrorAction Stop
          if (Test-Path -LiteralPath $op.destination) { [IO.File]::Replace($op.stage, $op.destination, [NullString]::Value) }
          else { [IO.File]::Move($op.stage, $op.destination) }
          if ((Get-EaFileSha256 $op.destination) -cne (Get-EaFileSha256 $op.saved)) { throw 'Rollback digest mismatch.' }
        } else { [IO.File]::Delete($op.destination) }
      } catch { $rollbackFailed += $op.destination }
    }
    if ($rollbackFailed.Count) { throw "Expert rollback needs attention. Backups: $backup. Files: $($rollbackFailed -join '; '). Original failure: $failure" }
    throw $failure
  } finally {
    foreach ($op in $prepared) {
      if (Test-Path -LiteralPath $op.stage) { Remove-Item -LiteralPath $op.stage -Force -ErrorAction SilentlyContinue }
    }
  }
}

function Get-EaInstallOperations([string]$Source, [string]$Mql5, [string]$Sha, [int64]$Bytes) {
  $dir = Join-Path $Mql5 "Experts\$EaSubFolder"
  $dest = [IO.Path]::GetFullPath((Join-Path $dir 'Mapsim_Assistance_Bot.ex5'))
  New-EaFileOperation $Source $dest $Sha $Bytes
  $stale = @(Get-ChildItem -LiteralPath $dir -Recurse -File -Filter '*.ex5' -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -ine $dest })
  $stale += @(Get-ChildItem -LiteralPath (Join-Path $Mql5 'Experts') -File -Filter 'Mapsim_Assistance_Bot*.ex5' -ErrorAction SilentlyContinue)
  foreach ($old in @($stale | Where-Object { $_.FullName -ine $dest } | Sort-Object FullName -Unique)) {
    New-EaFileOperation '' $old.FullName
  }
}

function Install-EaFile([string]$Source, [string]$Mql5, [string]$Sha, [int64]$Bytes) {
  Invoke-EaFileTransaction @(Get-EaInstallOperations $Source $Mql5 $Sha $Bytes)
}

function Install-Ea([string]$Version, [switch]$Auto, [string]$Build) {
  if (-not $Build) { $Build = $ExpertBuild }
  if (-not $Version) { $Version = Get-EaLatestVersion }
  if (-not $Version) {
    Write-MapsimError 'error: could not determine the latest Expert version - check your internet connection.'
    return
  }
  $mql5List = @(Find-Mql5Folders)
  if ($mql5List.Count -eq 0) {
    Write-MapsimError 'error: no MetaTrader 5 data folder (MQL5) was found.'
    Write-Host 'hint: install MT5, run it once (File -> Open Data Folder), then retry.' -ForegroundColor Yellow
    return
  }
  Write-Host "latest Expert version: $Version"
  # Checked before anything is downloaded, because the answer changes what the
  # customer should expect to land on this machine.
  $drift = ''
  if ($script:EaReleaseVersion -ne $Version) { $drift = Get-EaTagDrift $Version }
  if ($drift) {
    Write-Tag 'WARN' "$drift."
    Write-Hint 'the Expert is downloaded from the tag, not from the newest commit - ask the seller to publish a new tag.'
  }
  $current = Get-EaInstalledVersion
  if ($current) { Write-Host "installed version    : $current" }
  Write-Host 'MQL5 folders found:'
  for ($i = 0; $i -lt $mql5List.Count; $i++) { Write-Host "  $($i + 1)) $($mql5List[$i])" }
  if ($Auto) {
    # Updates only revisit terminals selected by a previous installation.
    $savedPaths = @(Get-EaSelectedFolders)
    $mql5List = @($mql5List | Where-Object { $savedPaths -contains $_ })
    if ($mql5List.Count -eq 0) {
      Write-MapsimError 'No previously selected MT5 folder is available; select a terminal in the Expert menu.' 'WARN'
      return
    }
    $sel = 'a'
  }
  elseif ($mql5List.Count -gt 1) { $sel = Read-Default "choose 1-$($mql5List.Count) (or 'a' for all)" '1' }
  else { $sel = '1' }
  if ($sel -notin @('a', 'A')) {
    $index = 0
    if (-not [int]::TryParse($sel, [ref]$index) -or $index -lt 1 -or $index -gt $mql5List.Count) {
      Write-MapsimError 'Invalid terminal selection; nothing was changed.'
      return
    }
    $mql5List = @($mql5List[$index - 1])
    $sel = 'a'
  }

  Write-Host "downloading Expert $Version ..."
  $tmp = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
  # Keep a verified portable copy available until the installation and immediate
  # refusal check finish. Each invocation owns and cleans its temporary folders.
  $stage = Join-Path ([IO.Path]::GetTempPath()) ('mapsim-ea-fallback-' + [guid]::NewGuid().ToString('N'))
  $fallbackPath = ''
  New-Item -ItemType Directory -Force $tmp | Out-Null
  try {
    $zip = Join-Path $tmp 'ea.zip'
    $sourceRef = $Version
    $archiveUrl = "https://github.com/$Repo/archive/refs/tags/$Version.zip"
    if ($script:EaReleaseVersion -eq $Version -and $script:EaReleaseRef -match '^[a-f0-9]{40}$') {
      $sourceRef = $script:EaReleaseRef
      $archiveUrl = "https://github.com/$Repo/archive/$sourceRef.zip"
    }
    Invoke-WebRequest -Uri $archiveUrl -OutFile $zip -TimeoutSec 600 -UseBasicParsing
    Expand-Archive -Path $zip -DestinationPath (Join-Path $tmp 'src') -Force
    $root = Get-ChildItem (Join-Path $tmp 'src') -Directory | Select-Object -First 1
    $pkg = Join-Path $root.FullName 'Expert\Meta_trader_5'
    if (-not (Test-Path $pkg)) { throw "the $Version package has no Expert folder." }
    # Which file belongs on this machine is answered from the published build
    # catalogue when the tag carries one, and only from a file name when it does not.
    # A name states no instruction set - and the two lines this replaced, "no Windows
    # build found" and "is a 32-bit Windows build", were both guesses, both wrong, and
    # both hid the real fact that the file was compiled for CPU instructions this
    # machine does not have.
    $catalogueDir = Join-Path $pkg 'Experts\Mapsim_Assistance_Bot'
    if (-not (Test-Path (Join-Path $catalogueDir 'targets.env'))) { $catalogueDir = Join-Path $root.FullName 'Expert\Builds' }
    $catalogue = Read-EaBuildCatalogue $catalogueDir
    if (-not $catalogue -and (Test-Path (Join-Path $catalogueDir 'targets.env'))) {
      throw 'The Expert catalogue is present but invalid; installation refused.'
    }
    $catalogueSha = ''
    if ($catalogue) { $catalogueSha = Get-EaFileSha256 (Join-Path $catalogueDir 'targets.env') }
    if ($sourceRef -match '^[a-f0-9]{40}$' -and (-not $catalogue -or $catalogueSha -cne $script:EaCatalogueSha)) {
      throw 'Downloaded Expert catalogue does not match the pinned revision.'
    }
    if ($catalogue -and $catalogue.version) {
      if ($catalogue.version -notmatch '^\d+\.\d+\.\d+$') { throw 'Invalid Expert code version.' }
      if ($sourceRef -match '^[a-f0-9]{40}$' -and "v$($catalogue.version)" -ne $Version) { throw 'Expert version changed during download.' }
      $Version = "v$($catalogue.version)"
    }
    $eaTarget = ''
    $eaSource = 'package'
    $eaInstallAs = ''
    $fallbackRow = $null
    if ($catalogue) {
      $policy = Get-EaBuildPolicy $Build
      $profile = Get-EaCpuProfile
      $pick = Select-EaBuild $catalogue $profile $policy
      $listed = @($catalogue.rows | Where-Object { $_.present } | ForEach-Object { $_.id }) -join ', '
      Write-Host "published builds   : $listed"
      if (-not $pick.row) { throw "cannot choose an Expert build - $($pick.why)." }
      $row = $pick.row
      $file = Join-Path $root.FullName ($row.path -replace '/', '\')
      if (-not (Test-Path $file)) {
        throw "the catalogue names $($row.path), which the $Version package does not contain."
      }
      $ex5 = Resolve-EaBuildFile $root.FullName $row
      $eaSha = Get-EaFileSha256 $ex5.FullName
      if ($row.sha256 -and $eaSha -ne [string]$row.sha256) {
        throw "the $($row.id) build is not the file that was published - digest $eaSha, recorded $($row.sha256)."
      }
      if ($row.bytes -and [int64]$ex5.Length -ne [int64]$row.bytes) {
        throw "the $($row.id) build is $($ex5.Length) bytes, the catalogue recorded $($row.bytes)."
      }
      $eaBytes = [int64]$ex5.Length
      $eaTarget = [string]$row.id
      $eaInstallAs = [string]$row.install_as
      $eaSource = 'catalogue'
      Write-Host "chosen build       : $eaTarget ($eaBytes bytes)"
      Write-Hint $pick.why
      # A portable install on a machine that could run more is worth one line: the
      # customer who wants the faster build has to know the word to type.
      if ($pick.kind -eq 'portable') {
        $faster = @($catalogue.rows | Where-Object { $_.present -and [int]$_.rank -gt [int]$row.rank })
        if ($faster.Count -gt 0) {
          Write-Hint 'an instruction-set build is published too - the portable one was chosen.'
          Write-Hint 'Mapsim_BOT -ExpertBuild best installs the best build with verified CPU support.'
        }
      }
      $fallbackRow = @($catalogue.rows | Where-Object {
          $_.id -eq [string]$catalogue.default -and $_.present -and $_.path -and @($_.requires).Count -eq 0
        } | Select-Object -First 1)
      if ($eaTarget -ne [string]$catalogue.default -and $fallbackRow) {
        $fallbackFile = Resolve-EaBuildFile $root.FullName $fallbackRow[0]
        New-Item -ItemType Directory -Force $stage | Out-Null
        $fallbackPath = Join-Path $stage 'Mapsim_Assistance_Bot.ex5'
        Copy-Item -LiteralPath $fallbackFile.FullName -Destination $fallbackPath -ErrorAction Stop
        Write-Host "portable fallback  : available ($($fallbackRow.bytes) bytes)"
        if ($profile.detectable) {
          Write-Hint 'if MetaTrader still refuses this build, the portable one replaces it on the next run.'
        } else {
          Write-Hint 'Windows cannot read the CPU flags, so MetaTrader decides: a refusal puts the portable build here by itself.'
        }
      }
    }
    if (-not $eaTarget) {
      # No catalogue: this tag predates the build folders, or the seller has not
      # generated one yet. One Expert is published at the packaged path, and it is
      # installed as it is, with no claim about what it was compiled for.
      $all = @(Get-ChildItem $pkg -Recurse -Filter '*.ex5' | Sort-Object Name)
      if ($all.Count -eq 0) { throw "no .ex5 Expert file in the $Version package." }
      $ex5 = @($all | Where-Object { $_.Name -eq "$EaSubFolder.ex5" } | Select-Object -First 1)
      if (-not $ex5) { $ex5 = $all | Select-Object -Last 1 }
      if ($all.Count -gt 1) {
        Write-Host "Expert files in $Version :"
        foreach ($b in $all) { Write-Host "  $($b.Name)  ($($b.Length) bytes)" }
      }
      $eaTarget = 'unlabelled'
      $eaInstallAs = [string]$ex5.Name
      Write-Host "chosen build       : $($ex5.Name)  ($($ex5.Length) bytes)"
      Write-Hint 'this version carries no build catalogue - the packaged Expert is installed as it is.'
      $eaSha = Get-EaFileSha256 $ex5.FullName
      $eaBytes = [int64]$ex5.Length
    }
    $eaInstallAs = 'Mapsim_Assistance_Bot.ex5'
    $existing = @()
    foreach ($mql5 in @($mql5List)) {
      $f = Join-Path $mql5 "Experts\$EaSubFolder\$eaInstallAs"
      if (Test-Path $f) { $existing += $f }
      # The flat copy left behind by an older menu: it is the same file in the
      # wrong place, and the user must know it is about to go.
      $g = Join-Path $mql5 "Experts\$eaInstallAs"
      if (Test-Path $g) { $existing += $g }
    }
    if ($existing.Count -gt 0 -and -not $Auto) {
      Write-Host "this replaces an Expert that is already installed ($eaInstallAs):"
      foreach ($f in $existing) { Write-Host "  $f" }
      $a = Read-Default 'replace it? (y/n)' 'n'
      if ($a -ne 'y') { Write-Host 'nothing was changed.'; return }
    }
    $includeZip = Get-ChildItem (Join-Path $pkg 'Include') -Filter '*.zip' -ErrorAction SilentlyContinue | Select-Object -First 1
    $dll = Join-Path $pkg 'Libraries\sqlite3.dll'
    $sounds = Join-Path $pkg 'Sounds\Mapsim_Assistance_Bot\Sounds'

    $installedTo = @($mql5List)
    $operations = @()
    $includeStage = Join-Path $tmp 'includes'
    if ($includeZip) { Expand-Archive -Path $includeZip.FullName -DestinationPath $includeStage -Force -ErrorAction Stop }
    foreach ($mql5 in $installedTo) {
      $operations += @(Get-EaInstallOperations $ex5.FullName $mql5 $eaSha $eaBytes)
      if (Test-Path $dll) { $operations += New-EaFileOperation $dll (Join-Path $mql5 'Libraries\sqlite3.dll') }
      if ($includeZip) {
        foreach ($file in @(Get-ChildItem -LiteralPath $includeStage -Recurse -File)) {
          $relative = $file.FullName.Substring($includeStage.Length).TrimStart('\')
          $operations += New-EaFileOperation $file.FullName (Join-Path "$mql5\Include" $relative)
        }
      }
      foreach ($file in @(Get-ChildItem -LiteralPath $sounds -Filter '*.wav' -File -ErrorAction SilentlyContinue)) {
        $operations += New-EaFileOperation $file.FullName (Join-Path "$mql5\Files\Mapsim_Assistance_Bot\Sounds" $file.Name)
      }
    }
    $stateStage = Join-Path $tmp 'ea-state.env'
    @(
      "EA_VERSION=$Version",
      "EA_SOURCE_REF=$sourceRef",
      "EA_CATALOG_SHA=$catalogueSha",
      "EA_FILE=$eaInstallAs",
      "EA_TARGET=$eaTarget",
      "EA_BUILD_SOURCE=$eaSource",
      "EA_BUILD_POLICY=$($(if ($policy) { $policy.mode } else { 'portable' }))",
      "EA_SHA256=$eaSha",
      "EA_BYTES=$eaBytes",
      "EA_INSTALLED_AT=$([DateTimeOffset]::Now.ToUnixTimeSeconds())",
      "EA_SUBFOLDER=$EaSubFolder",
      "EA_MQL5=$($installedTo -join ';')",
      "EA_UPDATED=$(Get-Date -Format yyyy-MM-dd)"
    ) | Set-Content $stateStage -Encoding UTF8
    $operations += New-EaFileOperation $stateStage $EaState
    Invoke-EaFileTransaction $operations
    Remove-Item $EaCacheFile -Force -ErrorAction SilentlyContinue
    Write-Host "installed: $eaInstallAs ($Version, $eaTarget) -> $($installedTo -join '; ')"
    if ($eaSha) { Write-Host "build digest     : $($eaSha.Substring(0, 12))  ($eaBytes bytes)" }
    Write-Host "the Expert is now in its own folder: Experts\$EaSubFolder"
    Write-Host 'next steps in MetaTrader 5:'
    Write-Host '  1) restart MetaTrader 5'
    Write-Host '  2) allow DLL imports in the EA options'
    Write-Host "  3) attach the Mapsim Assistance Bot Expert to your chart (Navigator - Experts - $EaSubFolder)"
    Write-Host '  4) activate your serial in the License menu (item 4)'
    Write-Host '  5) the same serial opens the dashboard (main menu - 2)'
    # The one check that no installer can skip: MetaTrader already told this machine
    # whether the file it was given can run. A refusal is reported here instead of
    # leaving the customer to discover it on an empty chart, and a refusal of an
    # accelerated build is answered by putting the portable build in its place.
    $fault = Get-EaLoadFault @($mql5List)
    if ($fault -and $fault.fresh) {
      $arch = Get-EaRequiredArch $fault.line
      if ($arch) { Write-Tag 'FAIL' "this CPU cannot run the $eaTarget build - it needs $arch." }
      else { Write-Tag 'FAIL' 'MetaTrader refused the installed Expert on this machine.' }
      if ($fallbackRow -and $fallbackPath -and (Test-Path $fallbackPath) -and $eaTarget -ne [string]$fallbackRow.id) {
        Write-Host "falling back to the portable build ($($fallbackRow.id)) ..."
        foreach ($mql5 in @($installedTo)) {
          $eaDir2 = Join-Path $mql5 "Experts\$EaSubFolder"
          New-Item -ItemType Directory -Force $eaDir2 | Out-Null
          Install-EaFile $fallbackPath $mql5 ([string]$fallbackRow.sha256) ([int64]$fallbackRow.bytes)
          Write-Host "  replaced in $mql5"
        }
        $eaTarget = [string]$fallbackRow.id
        $eaSha = Get-EaFileSha256 $fallbackPath
        $eaBytes = [int64]$fallbackRow.bytes
        (Get-Content $EaState) |
          ForEach-Object { $_ -replace '^EA_TARGET=.*', "EA_TARGET=$eaTarget" -replace '^EA_SHA256=.*', "EA_SHA256=$eaSha" -replace '^EA_BYTES=.*', "EA_BYTES=$eaBytes" } |
          Set-Content $EaState -Encoding UTF8
        Write-Tag 'OK' "the portable build is installed instead ($eaTarget)."
        Write-Hint 'restart MetaTrader 5 and attach the Expert again.'
      } else {
        Write-Hint 'the published Expert must be compiled as X64 Regular to run on every 64-bit CPU.'
      }
    }
    elseif ($fault) {
      Write-Hint 'an earlier Expert build was refused by this CPU - the log still shows that attempt.'
    }
  } finally {
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $stage -ErrorAction SilentlyContinue
  }
}

function Show-EaStatus {
  $null = Repair-EaBuild
  $cur = Get-EaInstalledVersion
  $latest = Get-EaLatestVersion -Force
  if (-not $cur) { Write-Host "Expert Advisor: not installed through Mapsim_BOT" }
  else {
    Write-Host "installed version : $cur"
    $target = Get-EaInstalledTarget
    if ($target) { Write-Host "installed build   : $target" }
    if (Test-Path $EaState) {
      $upd = (Get-Content $EaState | Where-Object { $_ -match '^EA_UPDATED=' } | Select-Object -Last 1) -replace '^EA_UPDATED=', ''
      if ($upd) { Write-Host "last updated      : $upd" }
    }
  }
  if ($latest) {
    Write-Host "latest version    : $latest"
    # What the seller has published for this version, and which of those files this
    # machine would be given. Read from the tag itself, so the answer costs a few
    # hundred bytes and never a repository archive.
    $cat = Get-EaBuildCatalogue $latest
    if ($cat) {
      $profile = Get-EaCpuProfile
      Write-Host 'published Expert builds:'
      foreach ($r in $cat.rows) {
        if ($r.present) {
          $short = [string]$r.sha256
          if ($short.Length -gt 12) { $short = $short.Substring(0, 12) }
          Write-Host ("  {0,-12} {1,9} B  {2}  needs {3}" -f $r.id, [int64]$r.bytes, $short, (@($r.requires) -join '+'))
        }
        else { Write-Host ("  {0,-12} (not published)" -f $r.id) }
      }
      $pick = Select-EaBuild $cat $profile (Get-EaBuildPolicy $ExpertBuild)
      if ($pick.row) {
        Write-Host "this machine gets : $($pick.row.id)"
        Write-Hint $pick.why
      }
      if (-not $profile.detectable) {
        Write-Hint 'CPU instruction-set detection unavailable; using the portable build'
        Write-Hint 'Mapsim_BOT -ExpertBuild best installs the best build with verified CPU support.'
      }
    }
    if ($cur -and $cur -ne $latest) {
      $a = Read-Default 'a newer version is available - install it now? (y/n)' 'y'
      if ($a -eq 'y') { Install-Ea $latest }
    }
  } else {
    Write-Host 'latest version    : (could not check - no internet?)'
  }
}

# policy=auto covers the Expert as well as the dashboard: a build published on
# GitHub replaces the installed one without anyone opening this menu, so the new
# Expert is waiting in Experts\Mapsim_Assistance_Bot when MetaTrader starts.
# It replaces the EA package files, but changes no trading settings or charts.
function Invoke-EaAutoUpdate {
  $latest = Get-EaLatestVersion -Force
  if (-not $latest) { Write-UpdateLog 'expert check failed (GitHub unreachable or rate limited).'; return }
  $cur = Get-EaInstalledVersion
  if ($cur -and $cur -eq $latest -and (Test-Path $EaState)) {
    $recorded = @(Get-Content $EaState | Where-Object { $_ -eq "EA_CATALOG_SHA=$($script:EaCatalogueSha)" })
    if ($script:EaCatalogueSha -and $recorded.Count -eq 1) { return }
  }
  Write-UpdateLog "expert update available: $(if ($cur) { $cur } else { 'none' }) -> $latest; installing."
  Write-Host "automatic Expert update: $(if ($cur) { $cur } else { 'none' }) -> $latest" -ForegroundColor Yellow
  try { Install-Ea $latest -Auto } catch { Write-UpdateLog "expert install of $latest failed: $($_.Exception.Message)"; return }
  if ((Get-EaInstalledVersion) -eq $latest) {
    Write-UpdateLog "expert installed $latest."
  } else {
    Write-UpdateLog "expert is still $(Get-EaInstalledVersion) - the install of $latest did not finish."
  }
}

# ------------------------------------------------------------------ uninstall model
# A professional uninstall never silently destroys what a customer cannot get
# back. Two things are treated as the customer's own data:
#   - the analysis database   (AppDir\MapsimReports\analyzer_history.db)
#   - the licence / device identity  (LicenseDir: .mapsim)
# Removing one component, or the ordinary uninstall, KEEPS both, so a reinstall
# reuses the same device and spends no new licence rebind. Only the explicitly
# confirmed clean uninstall deletes them, and even then a timestamped backup
# archive is written first and its path is reported. MetaTrader itself is never
# touched - only the Mapsim-named Expert artefacts, and only with MT5 closed.

function Remove-DesktopShortcuts {
  # A shortcut can live on the real desktop, the OneDrive-redirected desktop, or
  # the public desktop. [Environment]::GetFolderPath('Desktop') does not always
  # follow a OneDrive known-folder move, which is why an icon survived the
  # uninstall (the owner's report): it was removed from a path that was not the
  # one Explorer showed. Every location the shell may use is collected, and on top
  # of the three known names any .lnk that still points at the shim, the menu or
  # the dashboard executable is taken out, so a renamed icon goes too.
  $desktops = New-Object System.Collections.Generic.List[string]
  try { $desktops.Add([Environment]::GetFolderPath('Desktop')) } catch { }
  try { $desktops.Add([Environment]::GetFolderPath('CommonDesktopDirectory')) } catch { }
  $reg = (Get-ItemProperty -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -Name Desktop -ErrorAction SilentlyContinue).Desktop
  if ($reg) { $desktops.Add([Environment]::ExpandEnvironmentVariables([string]$reg)) }
  foreach ($od in @($env:OneDrive, $env:OneDriveCommercial)) {
    if ($od) { $desktops.Add((Join-Path $od 'Desktop')) }
  }
  $names = @('Mapsim BOT.lnk', 'MapsimDashboard.lnk', 'Mapsim Live Dashboard.lnk')
  $wsh = $null
  foreach ($d in ($desktops | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique)) {
    foreach ($ln in $names) { Remove-Item -LiteralPath (Join-Path $d $ln) -Force -ErrorAction SilentlyContinue }
    if (-not $wsh) { try { $wsh = New-Object -ComObject WScript.Shell } catch { $wsh = $null } }
    if (-not $wsh) { continue }
    foreach ($lnk in @(Get-ChildItem -LiteralPath $d -Filter '*.lnk' -File -ErrorAction SilentlyContinue)) {
      try {
        $target = $wsh.CreateShortcut($lnk.FullName).TargetPath
        if ($target -and ($target -ieq $ShimPath -or $target -ieq $Binary -or ($target -like '*mapsim-menu.*'))) {
          Remove-Item -LiteralPath $lnk.FullName -Force -ErrorAction SilentlyContinue
        }
      } catch { }
    }
  }
}

# Everything that can hold a Mapsim file open, not just the dashboard. The clean
# uninstall used to rely on Stop-Dashboard alone, which only ever looked at the
# dashboard exe; a licence renewal in flight (mapsim-license-agent.exe, or a
# python run of the Agent script) stayed alive in Task Manager and kept its folder
# locked, so the subsequent Remove-Item -ErrorAction SilentlyContinue deleted
# nothing and the AppData folders survived. Names first, then anything running
# from inside our own folders, then a python command line naming the Agent.
function Stop-MapsimProcesses {
  foreach ($n in @('MapsimDashboard', 'mapsim-license-agent')) {
    foreach ($proc in @(Get-Process -Name $n -ErrorAction SilentlyContinue)) {
      if ($proc.Id -ne $PID) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
    }
  }
  foreach ($proc in @(Get-Process -ErrorAction SilentlyContinue)) {
    if ($proc.Id -eq $PID) { continue }
    $procPath = $null
    try { $procPath = $proc.Path } catch { continue }
    if (-not $procPath) { continue }
    foreach ($root in @($AppDir, $MenuDir)) {
      if ($procPath -like ($root + '\*')) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue; break }
    }
  }
  foreach ($proc in @(Get-CimInstance Win32_Process -Filter "Name='python.exe' OR Name='pythonw.exe' OR Name='py.exe'" -ErrorAction SilentlyContinue)) {
    if ($proc.ProcessId -eq $PID) { continue }
    if ($proc.CommandLine -and ($proc.CommandLine -like ('*' + $AgentPy + '*') -or $proc.CommandLine -like '*mapsim_license_agent.py*')) {
      Stop-Process -Id $proc.ProcessId -Force -ErrorAction SilentlyContinue
    }
  }
  # Give the kernel a moment to release the exe handles before the delete runs.
  Start-Sleep -Milliseconds 700
}

# Windows refuses to delete a file a live process is executing, so the control
# centre can never remove its own running mapsim-menu.ps1 (nor the folder holding
# it) from inside itself. This spawns a hidden helper that waits for this process
# to exit and then deletes what is left. Detached and best-effort: it removes
# itself last, and a run that never happens leaves only harmless leftovers.
function Schedule-DeferredCleanup {
  param([string[]]$Paths)
  $pathsList = ($Paths | Where-Object { $_ } | ForEach-Object { "'" + ($_ -replace "'", "''") + "'" }) -join ', '
  if (-not $pathsList) { return }
  $mine = $PID
  $body = @"
`$mine = $mine
foreach (`$p in @($pathsList)) {
  for (`$i = 0; `$i -lt 120; `$i++) {
    if (-not (Get-Process -Id `$mine -ErrorAction SilentlyContinue)) { break }
    Start-Sleep -Milliseconds 500
  }
  Start-Sleep -Milliseconds 500
  if (Test-Path -LiteralPath `$p) { Remove-Item -LiteralPath `$p -Recurse -Force -ErrorAction SilentlyContinue }
}
Remove-Item -LiteralPath `$PSCommandPath -Force -ErrorAction SilentlyContinue
"@
  $helper = Join-Path $env:TEMP ('mapsim-cleanup-' + $mine + '.ps1')
  try {
    Set-Content -Path $helper -Value $body -Encoding UTF8
    Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', ('& ''' + $helper + '''')) | Out-Null
  } catch {
    Write-MapsimError ('the deferred cleanup helper could not be started: ' + $_.Exception.Message) 'WARN'
  }
}

function Test-Mt5Running {
  return [bool](Get-Process -Name 'terminal', 'terminal64' -ErrorAction SilentlyContinue)
}

function Get-UserDataPaths {
  return @((Join-Path $AppDir 'MapsimReports'), $ConfigDir, $LicenseDir)
}

function Backup-UserData {
  # Writes Documents\Mapsim\mapsim-uninstall-<ts>.zip from whatever exists and
  # returns its path, or '' when there is nothing to keep or the zip failed.
  $paths = @(Get-UserDataPaths | Where-Object { Test-Path -LiteralPath $_ })
  if ($paths.Count -eq 0) { return '' }
  $dest = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Mapsim'
  try {
    New-Item -ItemType Directory -Force $dest | Out-Null
    $zip = Join-Path $dest ('mapsim-uninstall-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.zip')
    Compress-Archive -Path $paths -DestinationPath $zip -CompressionLevel Optimal -Force
    return $zip
  } catch {
    Write-MapsimError ('the backup archive could not be created: ' + $_.Exception.Message) 'WARN'
    return ''
  }
}

# The Expert half, without a prompt: used by the all-in-one paths. Leaves shared
# generically-named files (Libraries\sqlite3.dll, Include headers) in place, because
# deleting a file another tool may also use is worse than a harmless leftover.
function Uninstall-EaSilent {
  if (-not (Test-Path $EaState)) { Remove-Item $EaCacheFile -Force -ErrorAction SilentlyContinue; return }
  if (Test-Mt5Running) { Write-Tag 'WARN' 'MetaTrader 5 is running; the Expert was left in place. Close MT5 and use item 3.'; return }
  $folders = @(Get-EaSelectedFolders)
  if ($folders.Count -eq 0) { $folders = @(Find-Mql5Folders) }
  foreach ($mql5 in $folders) {
    foreach ($rel in @("Experts\$EaSubFolder", "Files\Mapsim_Assistance_Bot")) {
      $p = Join-Path $mql5 $rel
      if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
    }
    $flat = Join-Path $mql5 "Experts\$EaSubFolder.ex5"
    if (Test-Path -LiteralPath $flat) { Remove-Item -LiteralPath $flat -Force -ErrorAction SilentlyContinue }
  }
  Remove-Item $EaState -Force -ErrorAction SilentlyContinue
  Remove-Item $EaCacheFile -Force -ErrorAction SilentlyContinue
}

# The work behind both "all" paths and the -Uninstall switch, with no prompt so it
# is safe to call from a script. Keeps the analysis database, the licence and the
# settings so a later reinstall reuses this exact device.
function Remove-AllKeepData {
  Remove-AgentInstall
  Remove-UpdateTask
  Remove-LegacyPieces
  Remove-Service
  Stop-Dashboard | Out-Null
  Stop-MapsimProcesses
  Uninstall-EaSilent
  Remove-DesktopShortcuts
  Remove-Item $ShimPath -Force -ErrorAction SilentlyContinue
  if (Test-Path $AppDir) {
    Get-ChildItem -LiteralPath $AppDir -Force | Where-Object { $_.Name -ne 'MapsimReports' } |
      Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
  }
  Remove-Item $MenuPath -Force -ErrorAction SilentlyContinue
  if ((Test-Path $MenuDir) -and -not (Test-Path $AgentDir)) { Remove-Item -LiteralPath $MenuDir -Recurse -Force -ErrorAction SilentlyContinue }
  # The menu runs from $MenuDir, so the folder above usually cannot finish its own
  # delete; the detached helper clears it (and the still-locked script file) after
  # exit. The licence and analysis database are deliberately left untouched here.
  if (Test-Path $MenuDir) { Schedule-DeferredCleanup @($MenuDir) }
}

function Uninstall-Everything {
  # CLI -Uninstall: full removal that never destroys data silently.
  Remove-AllKeepData
  Write-Host 'Mapsim uninstalled. Your licence (.mapsim) and analysis database were kept, so a reinstall reuses this device.'
  Write-Host 'use the clean option in the menu to also remove them (a backup is written first). MT5 and your charts were not touched.'
}

function Uninstall-Dashboard {
  if (-not (Test-Path $AppDir) -and -not (Test-ServiceInstalled)) { Write-Tag 'INFO' 'the dashboard is not installed.'; return }
  Stop-Dashboard | Out-Null
  Remove-Service
  Remove-UpdateTask
  if (Test-Path $AppDir) {
    Get-ChildItem -LiteralPath $AppDir -Force | Where-Object { $_.Name -ne 'MapsimReports' } |
      Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
  }
  Write-Tag 'OK' 'dashboard removed (your analysis database and licence were kept).'
  Write-Hint 'item 4 installs it again; nothing was lost.'
}

function Uninstall-Agent {
  $null = & schtasks.exe /Query /TN $AgentTaskName 2>&1
  $hasTask = ($LASTEXITCODE -eq 0)
  if (-not $hasTask -and -not (Test-Path $AgentDir)) { Write-Tag 'INFO' 'the Agent is not installed.'; return }
  $revoke = Read-Default 'revoke this device licence (lease) too? type n to keep it so a quick reinstall reactivates for free (y/n)' 'n'
  if ($revoke -eq 'y') { Protect-DeviceIdentity { $null = Invoke-Agent @('uninstall') } }
  Remove-AgentInstall
  Write-Tag 'OK' 'Agent and its renewal task removed.'
  if ($revoke -eq 'y') { Write-Host 'the licence lease was revoked on this machine.' }
  else { Write-Hint 'the licence was kept in .mapsim, so the Agent reinstalls and reactivates without a new serial.' }
}

function Uninstall-Ea {
  if (-not (Test-Path $EaState)) {
    Write-Tag 'INFO' 'no Expert is recorded as installed on this machine.'
    Remove-Item $EaCacheFile -Force -ErrorAction SilentlyContinue
    return
  }
  if (Test-Mt5Running) {
    Write-Tag 'WARN' 'MetaTrader 5 is running and locks the Expert files.'
    Write-Hint 'close MetaTrader 5 completely, then choose this again. Nothing was changed.'
    return
  }
  $folders = @(Get-EaSelectedFolders)
  if ($folders.Count -eq 0) { $folders = @(Find-Mql5Folders) }
  Write-Host 'Expert will be removed from these MetaTrader folders:'
  foreach ($mql5 in $folders) { Write-Host "  $mql5" }
  $a = Read-Default 'remove the Expert Advisor? your charts and settings are kept (y/n)' 'n'
  if ($a -ne 'y') { Write-Host 'cancelled.'; return }
  Uninstall-EaSilent
  Write-Tag 'OK' 'Expert Advisor removed from MetaTrader.'
  Write-Hint 'shared files were left on purpose: Libraries\sqlite3.dll and any Include headers other tools may use.'
  Write-Hint 'restart MetaTrader 5 to refresh its Navigator list.'
}

function Uninstall-Menu {
  $a = Read-Default 'remove the Mapsim_BOT control center itself (its file, command and shortcut)? (y/n)' 'n'
  if ($a -ne 'y') { Write-Host 'cancelled.'; return }
  Remove-DesktopShortcuts
  Remove-Item $ShimPath -Force -ErrorAction SilentlyContinue
  Stop-MapsimProcesses
  Remove-Item $MenuPath -Force -ErrorAction SilentlyContinue
  if (-not (Test-Path $AgentDir)) {
    Remove-Item $MenuDir -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path $MenuDir) { Schedule-DeferredCleanup @($MenuDir) }
  }
  Write-Tag 'OK' 'the control center was removed; this window can now be closed.'
  Write-Hint 'install it again from the dashboard website at any time.'
  $script:MenuRemoved = $true
}

function Clear-LogsCaches {
  $targets = @(
    (Join-Path $ConfigDir 'update.log'), (Join-Path $ConfigDir 'dashboard.log'),
    (Join-Path $ConfigDir 'dashboard.log.err'), (Join-Path $ConfigDir 'update-cache.json'),
    $EaCacheFile, (Join-Path $LicenseDir 'agent.log'), (Join-Path $MenuDir 'agent\__pycache__')
  )
  $n = 0
  foreach ($t in $targets) { if ($t -and (Test-Path -LiteralPath $t)) { Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction SilentlyContinue; $n++ } }
  foreach ($j in @(Get-ChildItem $LicenseDir -Filter 'snapshot.before-*.json' -ErrorAction SilentlyContinue)) {
    Remove-Item -LiteralPath $j.FullName -Force -ErrorAction SilentlyContinue; $n++
  }
  Write-Tag 'OK' "cleared $n log/cache item(s); everything keeps working."
}

function Uninstall-KeepData {
  $a = Read-Default 'uninstall the dashboard, Agent, menu and Expert but KEEP your licence and database? (y/n)' 'n'
  if ($a -ne 'y') { Write-Host 'cancelled.'; return }
  Remove-AllKeepData
  Write-Tag 'OK' 'Mapsim uninstalled. Licence and analysis database were kept.'
  Write-Hint 'install again from the website and the same licence is reused (no new rebind).'
}

function Uninstall-Clean {
  $a = Read-Default 'the clean uninstall removes EVERYTHING including your licence and analysis database (a backup is written first). Continue? (y/n)' 'n'
  if ($a -ne 'y') { Write-Host 'cancelled.'; return }
  $zip = Backup-UserData
  if ($zip) { Write-Tag 'OK' "backup written: $zip" } else { Write-Host 'no user data was found to back up.' }
  if ((Test-Path $AgentExe) -or (Test-Path $AgentPy)) { $null = Invoke-Agent @('uninstall') }
  Remove-AgentInstall
  Remove-UpdateTask
  Remove-LegacyPieces
  Remove-Service
  Stop-Dashboard | Out-Null
  Stop-MapsimProcesses
  Uninstall-EaSilent
  Remove-DesktopShortcuts
  foreach ($d in @($AppDir, $MenuDir, $ConfigDir, $LicenseDir)) {
    if (Test-Path $d) { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue }
  }
  # The running mapsim-menu.ps1 sits inside $MenuDir, so Windows will not let this
  # process delete its own folder; the detached helper finishes $MenuDir (and
  # re-attempts the rest once the killed processes release their handles) the
  # moment this window exits. MetaTrader and the user's charts are never touched.
  Schedule-DeferredCleanup @($AppDir, $MenuDir, $ConfigDir, $LicenseDir)
  Write-Tag 'OK' 'Mapsim removed completely (MT5 itself and your charts were not touched).'
  $script:MenuRemoved = $true
}

function Show-UninstallMenu {
  while ($true) {
    Clear-Host
    Write-MenuVersionLine
    Ui-Top
    Ui-Head 'Uninstall - what stays and what goes'
    $dbRow = if (Test-Path (Join-Path $AppDir 'MapsimReports')) { 'present (kept unless clean uninstall)' } else { 'none yet' }
    $licRow = if (Test-Path $AgentLeaseFile) { 'active (kept unless clean uninstall)' } else { 'none' }
    Ui-Row 'Database' $dbRow
    Ui-Row 'Licence' $licRow
    Ui-Sep
    Ui-Item '1' 'Uninstall the dashboard (keeps licence and database)'
    Ui-Item '2' 'Uninstall the License Agent'
    Ui-Item '3' 'Uninstall the Expert Advisor (from MetaTrader 5)'
    Ui-Item '4' 'Uninstall the control center menu'
    Ui-Item '5' 'Remove logs and caches only (safe housekeeping)'
    Ui-Sep
    Ui-Item '6' 'Uninstall everything - KEEP licence and database'
    Ui-Item '7' 'Clean uninstall - BACK UP, then remove everything'
    Ui-Sep
    Ui-Item '0' 'Back to the main menu'
    Ui-Bottom
    $c = Read-Host "`nEnter Number Of List"
    switch ($c) {
      '0' { return }
      '1' { Uninstall-Dashboard }
      '2' { Uninstall-Agent }
      '3' { Uninstall-Ea }
      '4' { Uninstall-Menu }
      '5' { Clear-LogsCaches }
      '6' { Uninstall-KeepData }
      '7' { Uninstall-Clean }
      default { Write-Host 'please choose 0-7.' }
    }
    if ($script:MenuRemoved) { Write-Host 'the control center was removed; press Enter to exit.'; $null = Read-Host ''; return }
    $null = Read-Host "`nPress Enter to continue"
  }
}

# ---------------------------------------------------------------- snapshot menu
# The Linux/macOS menu has had this as option 12 for a long time. Windows kept the
# same dashboard capability but never exposed a picker, because a single terminal
# is found on its own under %APPDATA%. This makes the override reachable for the
# real Windows cases that auto-detect cannot settle: several terminals, or an MT5
# using a custom data folder.
function Show-SnapshotMenu {
  if (-not (Test-Installed)) { Write-Host 'not installed yet - use menu 4.'; return }
  $cur = Get-CurrentSnapshot
  $det = Find-Snapshot
  if ($cur) {
    if (Test-Path -LiteralPath $cur) { Write-Host "saved snapshot : $cur" }
    else { Write-Host "saved snapshot : $cur (missing)" }
  } else { Write-Host 'saved snapshot : not set (auto-detect is used)' }
  if ($det) { Write-Host "detected       : $det" }
  else { Write-Host 'detected       : nothing (no MQL5\Files\MapsimLive\snapshot.json yet)' }
  Write-Host '  1) use the detected file'
  Write-Host '  2) enter a path (snapshot.json, MQL5 folder, or the MetaTrader 5 folder)'
  Write-Host '  3) clear (let the dashboard search by itself)'
  $m = Read-Default 'choose 1, 2 or 3 (0 = back)' '1'
  if ($m -eq '0') { Write-Host 'back to the main menu.'; return }
  $new = $null
  switch ($m) {
    '1' {
      if (-not $det) { Write-Host 'nothing was detected - the saved value was not changed.'; return }
      $new = $det
    }
    '2' {
      $typed = Read-Default 'path (0 = back)' ''
      if ($typed -eq '0') { Write-Host 'back to the main menu.'; return }
      if (-not $typed) { Write-Host 'cancelled.'; return }
      $new = Resolve-SnapshotInput $typed
      if ($new -and -not (Test-Path -LiteralPath $new)) {
        Write-Host "not found yet: $new"
        $a = Read-Default 'save this path anyway? (y/n, 0 = back)' 'y'
        if ($a -eq '0') { Write-Host 'back to the main menu.'; return }
        if ($a -ne 'y') { Write-Host 'cancelled.'; return }
      }
    }
    '3' { $new = '' }
    default { Write-Host 'cancelled.'; return }
  }
  $bind = Get-CurrentBind
  Write-EnvFile $bind $new
  if ($new) { Write-Host "saved: snapshot = $new" } else { Write-Host 'saved: snapshot = auto-detect' }
  if (Get-DashboardPid) {
    $a = Read-Default 'restart the dashboard now? (y/n)' 'y'
    if ($a -eq 'y') {
      $port = Choose-Port
      if (-not (Confirm-License)) { Write-Host 'the dashboard was not restarted.'; return }
      Stop-Dashboard
      Start-Dashboard $bind $port
    }
  }
}

# ---------------------------------------------------------------- window host
# Why a window at all: a console cannot join Persian letters and orders a line
# that mixes Persian, digits and English words run by run from the left, so the
# sentence comes out scrambled on Windows 10, 11 and Server alike whichever font
# is set. The window is the same menu drawn by a text engine that shapes and
# orders it: the overridden Write-Host paints into a rich-text log, Read-Host
# waits for a text box, Clear-Host empties the log, so no menu function changes -
# only where its text lands. English keeps the console, and MAPSIM_MENU_CONSOLE=1
# (or -Console) keeps it for Persian as well.
$script:GuiHost = $false
$script:GuiAlive = $false
$script:GuiClosed = $false
$script:GuiAnswer = $null
$script:GuiPending = ''
$script:GuiSnapTaken = $false
$script:GuiSnapshot = $env:MAPSIM_MENU_SNAPSHOT
$script:GuiTitleFont = $null
# Branded error strip (see Show-GuiError). The emblem is decoded once from the
# base64 copy of Brand\mapsim-emblem-64.png carried inside this file, so the
# window shows the real logo without downloading anything.
$script:GuiEmblem = $null
$script:GuiErrorStrip = $null
$script:GuiErrorPic = $null
$script:GuiErrorLabel = $null
$script:GuiErrorTimer = $null
$script:GuiErrorKind = 'FAIL'
$script:GuiErrorPhase = 0.0
$script:GuiErrorUntil = 0
$script:GuiWheel = $null

# Any machine that can run the dashboard also has Segoe UI or Tahoma, both of
# which shape Persian, so the window never needs a font file installed; a bundled
# Persian face is used when the user already has one.
function Get-GuiFontFamily {
  $wanted = @('Vazirmatn', 'Vazir', 'IRANSansX', 'IRANSans', 'IRANYekan', 'Sahel', 'Shabnam', 'Segoe UI', 'Tahoma')
  $names = @()
  try {
    $fonts = New-Object System.Drawing.Text.InstalledFontCollection
    $names = @($fonts.Families | ForEach-Object { $_.Name })
  } catch { }
  foreach ($name in $wanted) { if ($names -contains $name) { return $name } }
  return 'Segoe UI'
}

# One page, one direction. Persian reads from the right; English reads from the
# left and is drawn by the console, but the window still honours it when it has
# to paint an English line.
function Get-GuiAlignment {
  if ($script:MapsimLang -eq 'fa') { return 'Right' }
  return 'Left'
}

# A console rule is 79 characters. In a window that is a short line floating at
# one edge of a 940-pixel page, so the rule is measured from the mono font and
# spans the page; it is recomputed on every redraw, so it follows a resize.
function Get-GuiRuleCount {
  $width = 0
  try { $width = $script:GuiLog.ClientSize.Width } catch { }
  if ($width -le 0) { $width = 900 }
  $unit = 0
  try {
    $sample = [string][char]0x2500
    $unit = [System.Windows.Forms.TextRenderer]::MeasureText(($sample * 10), $script:GuiMono).Width / 10.0
  } catch { }
  if ($unit -le 0) { $unit = 7 }
  $count = [int](($width - 40) / $unit)
  if ($count -lt 24) { $count = 24 }
  return $count
}

function Write-GuiRule {
  $line = [string][char]0x2500
  Write-Host ($Cyan + ($line * (Get-GuiRuleCount)) + $NoColor)
}

# The window title is text, not art: one wordmark at a size a proportional font
# can draw without clipping.
function Write-GuiWordmark {
  $log = $script:GuiLog
  if (-not $log -or -not $script:GuiTitleFont) { return }
  $log.SelectionStart = $log.TextLength
  $log.SelectionLength = 0
  try { $log.SelectionAlignment = Get-GuiAlignment } catch { }
  $log.SelectionFont = $script:GuiTitleFont
  $log.SelectionColor = [System.Drawing.ColorTranslator]::FromHtml('#D2A8FF')
  # One colour run on purpose: two runs split the wordmark into two bidi units,
  # and a right-to-left page lays those units out backwards ('BOT MAPSIM').
  # The accent colour goes on the subtitle line instead.
  $log.AppendText("MAPSIM BOT`n")
  $log.SelectionStart = $log.TextLength
  $log.ScrollToCaret()
}

# The direction is set from the language every time it changes: an English page
# painted into a right-to-left window is exactly the broken English layout that
# was reported, so this pair of calls is the guard against it.
function Set-GuiLanguage {
  if (-not $script:GuiForm) { return }
  $rtl = ($script:MapsimLang -eq 'fa')
  $direction = $(if ($rtl) { 'Yes' } else { 'No' })
  try { $script:GuiForm.RightToLeft = $direction } catch { }
  try { $script:GuiForm.RightToLeftLayout = $rtl } catch { }
  try { $script:GuiLog.RightToLeft = $direction } catch { }
  try { $script:GuiInput.RightToLeft = $direction } catch { }
  try { $script:GuiButton.Text = $(if ($rtl) { 'تأیید' } else { 'OK' }) } catch { }
  # A right-to-left label reads MiddleLeft as its own right edge, so one
  # alignment puts the sentence next to the emblem in both languages.
  # The strip is not a mirrored container, so the emblem is docked to the edge
  # the page is read from explicitly; Paint-GuiError puts the severity bar on the
  # same edge. Both languages then read logo-first.
  try { $script:GuiErrorPic.Dock = $(if ($rtl) { 'Right' } else { 'Left' }) } catch { }
  # Changing RightToLeft recreates the log's window handle, and the wheel router
  # holds a handle, not a control: point it at the new one or the wheel dies here.
  try { if ($script:GuiWheel -and $script:GuiLog) { $script:GuiWheel.Target = $script:GuiLog.Handle } } catch { }
}

# The console colours (30-37) on a dark log; the palette is the same as the
# console one so a red line still means the same thing.
function Get-GuiColor([object]$Code, [string]$Fallback = '#E6EDF3') {
  $key = -1
  [void][int]::TryParse([string]$Code, [ref]$key)
  switch ($key) {
    31 { return '#FF7B72' }
    32 { return '#7EE787' }
    33 { return '#E3B341' }
    34 { return '#79C0FF' }
    35 { return '#D2A8FF' }
    36 { return '#56D4DD' }
    37 { return '#E6EDF3' }
    90 { return '#8B949E' }
  }
  return $Fallback
}

function Get-GuiTintCode([object]$Tint) {
  switch ([string]$Tint) {
    'Red' { return 31 }
    'Green' { return 32 }
    'Yellow' { return 33 }
    'Blue' { return 34 }
    'Magenta' { return 35 }
    'Cyan' { return 36 }
    'White' { return 37 }
    'Gray' { return 90 }
    'DarkGray' { return 90 }
  }
  return 0
}

function Add-GuiRun([string]$Text, [string]$Hex) {
  $log = $script:GuiLog
  $log.SelectionStart = $log.TextLength
  $log.SelectionLength = 0
  $log.SelectionColor = [System.Drawing.ColorTranslator]::FromHtml($Hex)
  $log.AppendText($Text)
}

function Clear-GuiScreen {
  if (-not $script:GuiHost -or -not $script:GuiAlive) { return }
  try { $script:GuiLog.Clear(); $script:GuiPending = '' } catch { }
  Hide-GuiError
}

# A RichEdit takes the paragraph direction from the paragraph format and offers
# no public API for it: the only lever is EM_SETPARAFORMAT, which on this engine
# rewrites the first paragraph of a page and leaves the rest as they were, so it
# cannot turn a whole screen around. The menu keeps the plain layout in Persian
# (no padded columns, no box) and hands the direction to the control's own
# RightToLeft setting in Set-GuiLanguage.

function Write-GuiLine([string]$Text, [bool]$NoNewline, [object]$Tint) {
  if (-not $script:GuiHost -or -not $script:GuiAlive) { return }
  if ($null -eq $Text) { $Text = '' }
  if ($script:GuiPending) { $Text = $script:GuiPending + $Text; $script:GuiPending = '' }
  if ($NoNewline) { $script:GuiPending = $Text; return }
  $log = $script:GuiLog
  # The console padded a label with spaces to line its colon up; a proportional
  # font does not need that and the gap reads as a hole inside the sentence.
  # Only runs inside the line are collapsed - the leading spaces are the indent
  # of the row and must survive, or every line loses its margin.
  if ($Text -match '[\u0600-\u06FF]') {
    $indent = [regex]::Match($Text, '^[ \t]+').Value
    $rest = $Text.Substring($indent.Length)
    $Text = $indent + (($rest.TrimEnd() -replace '[ \t]{2,}', ' ') -replace ' +:', ':')
  }
  $base = Get-GuiColor -Code (Get-GuiTintCode $Tint)
  if ($log.TextLength -gt 150000) {
    try {
      $log.ReadOnly = $false
      $log.Select(0, 40000)
      $log.SelectedText = ''
      $log.ReadOnly = $true
    } catch { }
  }
  $log.SelectionStart = $log.TextLength
  $log.SelectionLength = 0
  # A page carries one alignment, taken from the language of the page. Mixing
  # them by line leaves the menu ragged on one side, and an English page in a
  # right-to-left log is exactly the broken English layout reported on 1.0.9.
  $log.SelectionAlignment = Get-GuiAlignment
  $log.SelectionFont = $(if ($Text -match '[\u2588\u2500-\u254B]') { $script:GuiMono } else { $script:GuiFont })
  $cursor = 0
  foreach ($m in [regex]::Matches($Text, "$([char]27)\[([0-9;]*)m")) {
    if ($m.Index -gt $cursor) { Add-GuiRun $Text.Substring($cursor, $m.Index - $cursor) $base }
    $parts = $m.Groups[1].Value.Split(';')
    $code = 0
    [void][int]::TryParse($parts[$parts.Count - 1], [ref]$code)
    if ($parts.Count -ge 5 -and ($parts[0] -eq '38' -or $parts[0] -eq '48')) {
      # 24-bit colour (38;2;r;g;b): the error banner carries the logo's own
      # magenta and purple, which are not among the eight console colours.
      $base = '#{0:X2}{1:X2}{2:X2}' -f [int]$parts[2], [int]$parts[3], [int]$parts[4]
    }
    elseif ($code -eq 0) { $base = Get-GuiColor -Code (Get-GuiTintCode $Tint) }
    else { $base = Get-GuiColor -Code $code -Fallback $base }
    $cursor = $m.Index + $m.Length
  }
  if ($cursor -lt $Text.Length) { Add-GuiRun $Text.Substring($cursor) $base }
  Add-GuiRun "`n" (Get-GuiColor -Code 0 -Fallback '#E6EDF3')
  $log.SelectionStart = $log.TextLength
  $log.ScrollToCaret()
  # Keep the window painted while a download or a service call blocks the script.
  [System.Windows.Forms.Application]::DoEvents()
}

# ------------------------------------------------------- branded error strip
# The window can do what a console cannot: show the real logo and move. The strip
# is the same error the log prints, on a dark tile with the brand hairline, the
# emblem beside it and one slow sheen crossing it - the same visual language as
# the dashboard and the customer site. It hides itself after a few seconds and on
# every page change, so it never covers a page the customer is reading.
#
# The emblem is the owner's own logo (Brand\mapsim-emblem-64.png, white made
# transparent) carried inside this file as base64: the menu is one downloaded
# script, so it must not depend on a second file being reachable.
$script:MapsimEmblemB64 = @'
iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAAAXNSR0IArs4c6QAAAARnQU1BAACx
jwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAABHuSURBVHhe7ZsJcGRHecc3kBDCaQg4BBIDdsDG
AQdjmyIxDke2ythgEjAh3IcLB2JswDFOMMXaxljYa93SHNLco9G5upbVIq2869Wu95Y09/HmnTPv
mpk3t+YeSe4v1bPWZvd51yut7V25yr+qqXrd/6+7n97r7vf1160tW17j4gIA70Acej/44Ep0EH0Q
DsGVaAFdhcLog5CHdwDAn6jLvGpBCL0ZzaKbM0OlX0Z6lRFPe8S7sJ3I+bpocGsImO/0wWJHCFzd
DLj0LMy3BAvu5ihB6RK7UyPFR4szK1vRYfRWdb2bGvwG0QF0E2dRWha7giJh4oE2xsHTGokFWvg5
XxdrIzTsb0kj+0BAT97t74n+KKTjf0EahCdIfcQRbBb2e1qFOKHngemTwK0lZdIgW6p70OcQQn+h
bu+SAfDI6/BvLY3fdv6P1Z/4ezhvyCA33qpPyxxirbEHYD/cAACvP7OGcwMAf4qHRXwg/kNCz0+7
Ork6Z85AQBtNJEby21AC/ZW6zMUHtpwaq5ndla8TvbIg2QsQ1PMK54g9jAT0vjMLXDhQgHdJY7kf
uHTsUdKQAm9PJCmPp3+BH7ra9mJw6g9H8+ijrD29nzWmIGDgmORE7i6E0DvPNH95yR+CGwJG8dmY
uQiEgSfye4tb1TYXBWki/X2XVqgG9XGID2eaAOCNaptXkuLuyteD+kiM6I2DtCPTBgBvUtu8IuCJ
SBzOmOLmAjDGmBudQH+vtrlYoDi6XLSnTIwhAaSVn0Y8eq/a5mUFpdBbKYs8HTVngXEIbZdqDKph
h6U7nB3h5+heWUTu+skX8nL7EyDDuzhT/DCll0EaVX6p1i81uZniZ71dbMajZfja4drVav0lgT00
0hI/xhmzkJvI3aXWNwuFPYVrFtvYJX+PlAQCPqDWLwjs2JB2aTJqzUN8PP9Ttb7ZKB9En/R28YWA
PrIIAG9X6xuGtcUfk/sqEBvNPKHWNiupkdzngxoZyF5hSq1tiMzU0u1BkwTCQHof9s7U+maGtMn3
svoMcAPJn6u1dYG/q0E9LzC2WOFlG08XmUAvP+fV8eiCPtW0RWpP9Feh+nT9R2rt1QK44QPBDn6Z
1Eb2qbUXBQ7BDbIhB6w5PqnWNgs4roAnOQD4M7XW4Pm1imBUmsKGJGSfLnxGbXJOAkZuKt5XAHQC
3ajWLjXKaOF/GW3CGWrhKkQrV4p0J8KJoezD53oQ2EV3dtJsQMNR61qRogPoY4RVBJ+DG1NrlxLw
wTWEXpr1dkbh+PYgzXUkRiMdyR0nnqT8nnYRwlrhKHKha9XlMLRJvo8zZKD0zMrtau0FcPaEibLH
obhQ/5hau1TgCdnXyTgDzRLERlL/pdZTO8r3BFtECGgjAYTQ29Q6znN20YWQUdir1s4AUehtXh1T
9PZSR9XahYAOok+yg6nfLhrYcXcvtZO2ifqVWfR5td35YG3yvZQ2DqmJ/E9wurJr+TOMI9bPmuSR
3HT5azgvMZH9TqgtAfGhrOFsw0G2paZ8rTwgP/pbtXaKpZ3lLysDZVDG8/eptY2AfQZ5LP4Y1asA
bUyBq5vMu7uphLuLBsqchOhIcg9i1xfVwXUdbF5g5jv9TpxOT6U/6e2l60F9dDXYzT1H6uIgT+b+
DWuednbW38RDoIchXfqw369jvPN66vh8b+AY0cWXqSdzwE0p31O3cQrWLOsjthR+Sh9RaxuBG4qZ
E/0F8JnoAXQUfWItH8XQu6MDyRbOlgbKIRyH7PldVTgB75l7av65kI1/CqfdXcS++XY/hUj0PhRD
7/e3CAvHm4MRrNHt4vdObAtDqJejXT3hE14dM+/uoeedvWG3T8McixpTs/zu1A3qNhrgbuPXs2LQ
EPGrtY2Q3pnfGjZLEBvMNr69KI3eFhkpfjNkU75Xn0UfxXnJ8aX7RUcGhKH4g+ryapAbve9wsxs4
e2IbTrs6yMCJVuLUWA62ioMHf+9awjM8+ST//cW2ML7euOMG83AlaZaA65d1am0juPXUHwIGvgo5
uKy+D13HmBNyzFqGqDEPjDYD6T8W7sR2AR21sNhFUPAInAqsng2E0J8fbHNljusCEzjNOIQHw3YZ
ooOxndEhZZLVZYAyRjRY87dEup3buFW+Pz4TsjEDYVPERhojJsoYtTJmoY828Y7oYPIJdARdrm5n
izJWulUcWIL8VPletbZecIBkUUMVaJPcWISQffIoaY4vV2ern0eH0ecojZJyaUkSa7Ij8YsFTWj1
rDejwmOiHg+ZhBV0BP0zTrOjse2kVawFTJGVsEOyA8Ab0LPo2uPbyaLrsciqr5MqLXZ7aq72YM3d
EVp2tQdXXG3BmreDAlaThfxE+QVfki3icPohfiALMAOfVWvrBccN3BpmNWpJN3pRwBxdiPTF2TVd
smTnFtupVTzckgOZ252a8Ap6+vxhLEjAla5t0eXgk3Ic8Sf9elwH7h34GgXQtWFDjPVoueeQC30G
5dE7EYMuRxL6Szzv4Am3kcei60JtElBaoUndxhbOLhrpvhigZ9GH1dp6wW/CpSEZwiQ0ZuzoDqUp
NlCA5HBOkxottJLdSSDM/EGsiabkdlarAPKcnBdeDGU0+1NfkwD+dgmCWrYk9eUG01OluzJThbsj
jrg9rImsBnrE5zJTxW+oy6pxdhCKXxdtDKczoGzCzoAlUsOBRrW2EWiraCN0cQBnYzPkDVJfajpt
q4BsLIBkylHoGPoIALwu2MZz7G8LQDnEg6iA3q2uZw28h+jViMtBg3QAKejmcJOU8T+Yg4SlApIh
A2RXAkR74kRl//LN6rJnw93OeT16yavO3xKwRZ/1mWjxpWw/4ags35OLBn5TAMaQ4hE6+TDRYXT1
Ws9qPJSRXL9bEwVpMDXubKeAM2QodBz9g7o+DNkbfXqxk0KVvXBFdm/2CrpVXmZ1ydnK7PLN+dHy
jegIer+6zIvhamUPejsj3AvWBSEbc8RnDAsvJfARtkd2M71JyP6hNLnQStSDbSKXHC1sQ0fR36HD
6KrsdOU7RHc8SDflID1R2YPL5HcXtwa7+RKhl2vFvcVv496xVl95ZvXnZG8Oon3x/8Hp+XZ6wdlN
JfBO8untboSF7ewz7k6WPb2dBqSZPxK1xOsoiT50hrBO5B1KG9ufBH40+WucjvcVD7APlUE2FIGy
xkC0ZoHvy4CnJVIMPBoF0ajIy8fRp7AtOoY+FNTzXqJNBMmccRJmfjFkiFLebQIEW2IlVEC3RPuU
VkaXg9jE0m3qtjeC+ynuiLuTCavzt3BDCU1isAJ0f4zPztR+dq5NBjyrpiar9wSswlSoj3EFrcyU
6MgNCz0Z4Ppju7CNNJX8BqFPQ8SxNFZ+ZuXL9KD0QGwo89/5qdKteOusOlv+caCNWfZ1R4vl/Sv/
issszdQM9KN5CD0qgbebJjzayD7nkyTpbhWA0sbqrsdZCFv4QfX9bBRPM+f1aSM+df4W5ELvZkfl
R70mlssOIaAMyeXojpQtO1f49JpN/mhxK2MRpXw/gFvD1j06gvJpqRLbXADx93WoPYMegjBcE+iO
LrMmRXmx7arK4eVbgp1CIdgsQmqoeDzcoQBnVfYj55kxiOo8bA08IXB0cwrQIrr1dG2j4OHtaWUS
hF5qfInOSXkXuiNsSuzyGRkQ+/NAmmLHkjvKNlInI5+ekTMTxW+ufYNxpStz6AuEMe4MdsVq4lP5
ZKA7WkDPovNGYNAC+hjXnQr57k8B1ZM4gevCk1Nh9/JvYqN5S/p5pwy7wyEjH/Ua2QMvGLsbALvl
Cy3h1aCWbVdrW2AO3iiOxlszk8Xfre2/Y3dWGM7ex1iSidC2PITaY1XEocauS25P+c7YrkzT0p7S
Dxu2AO/wtUQ4+ldLUNlZO6+Pv0aqf6kp9JSMSnOljyMPejM9JB0Uh3NAOiSQR8pADQid2I4bVL7v
NUShOl29Sl3HeinO1T9KahLADybuV2tbgIcrF5tpCP4mAUQXX4/YlCm0D93ROKywD90r6UuwNFr7
GbaN7VAMsdElEHakITG+BPxwuuH6ZneWvyxaS5CbrK47kHq81Tt+4jEvh6+V8fw9gi0LiYnM3VCC
98j2jNXTy0JsNn8DTMJlx1qDVcLK/0Bdx3rhrNK/C7o81KZXvqLW8N7fmzzdPCX05GqCPUH4uniQ
7EWgTbE005WMzm+n69hJKu9dvklxFEHoU4bREXS9MpJvEfqXIDgRuQ13X6eGrfsM0WF1/efi2BPe
A4vbiCC+pozSwyGdBIhHjbdcm6p9JWiIQGwyfSeue65pPrPQG3jh21snix2h3kAXD8h7she/ANIm
DRD90iqi0ScQgz4UHUn9kuiVKc8DIhx7iC7gxU58LP8fGdsqoKdPTkjIj64STHkIDHGN5epiB73k
7ubWHYYOtkXGFn9H5fF1eqa4leyJAatPhJb2VJv8XZLs6Qovl53l95afRu/1dtEQtce/pK5jPeAH
eLTNzy1qqNA5fZ3sZPa78kAG8pPVH6/lYc9QseeGBF0asLdW3Fe/LmLMAKmXj5X3rN7L6ZX9orYA
8lThFmDh7aRWXOXM8YEzaz43xfH6N/zdPPAD8V/htNSXanI/xRUCGgE8nSKfH6t8C+f7LYzhRGew
DmF4l7qO9VDbh671dQtAOhINP+WsoCj6a6pHXqVN8WdPzy8fXr6Rs8ZAGEzYcTqyM3E/1aNA0lIF
QiuC2J9uRGvk4dxjiYESFHedvOn1gGd1Vzvj5DrzUD9U//rzea8v28qnzhjld1UeESw5CPdxLWcU
3gCuXurhkCaGX+KLe5EhqzDC2lOAFv4/lIXxWJkd/GAOqrPVxg4x9u1L06XbkfOkL44Ooa8SvQos
mNlj2N8/vez5wD0rqBWS/k4KIpb4aG0GfRW50E2lmfp3SYs8TRrT4NNFh/EBDXXZ9QAKvGW+1R/3
dlP+835G83vLN3F9KZCHU7bT87EHSFpFn2RNgTCoDNePoOuRB12O5tCN3HBSL9iXgDTLSu3EhS2n
sQNF9Qj7A+1xYAwZiFgSINqy4OngIGyXm8974y9CeiR3l2zJQX5nuRFVPi/uHvpAxJZZRa4z1wU4
EMnY5D7CKAHTr0DIKkJkIANhawxCFmkMjsA1p9tfCMiJrmPNsa8RHZGfKMOFO9EFPtA1cG/0dIfp
oJZJrPu8wNJs7ba4tQYRu9RwQtSgeXS1PJi8O2CJPh7dkb4PHUT/pLbZLCR2ZP6Ts2QgPpLdWKiP
MEWeYS1xKB9abqzYXo3gkFigky37tJHghg9h1zzow6EeucTZE8RmOQ22UUiL7PDqRSjPlu9Qa+si
NrJ0f9ZRg9hgsnst75FHtlzwZHQxSUxkvilbqhC0Sm1qbd3gmZc1SdO0JQXydPbban2zgr9MC130
cqBHPPxSQnwNAOAtRI/IMIY45Ocu0bncDYDXK95umie6pGTZefagzoaBw/DxkEFKMZZUfeUIuiBf
/GIALFxB6AXC08msVv64vijxuqnsrXya7JULwZ5oMbe/+i9q/VKDfRC/Nko72+nV1K7iK3N/5eny
pwidLDGmJCRmMuvzqi4CxbmVrWGdkHe2kZXsTOUWtf6ygo6h6zhbzMfZFYiNpo2X8r838LJWHEs/
5OxiwK/jufp06Xq1zSsCnhi5/oQlaa8Ba1ak2v6VL6ptXmnABzdQ9vhhpX8ZSJM0jXyX4EWkxivf
9mo5ljRKwNtS4+go+oLa5uUG7yWmhspmWpeG411kSRkv3HO2IzEXDdwbhH6lRzClIepQgBqU9tT2
IRwee4va9kLB/gg6im5mB+PNbgOLIsYscCZlsLqZTrCieXQTbRNNLh31XMSRhZBJlIShVHtppvZF
cMNlavvzgf/o+l50fXw08yhrlkOsIQFsbwIYqzyydKDyj2r7TQME4AppKPWgR0+7nRoaCIcIwWF2
KdBPz/oMlNGvi/yatSV/JPcXv6WMlL+Gf6nRyneEvvS9YTP/K4+R7vDY2Emfg4tQfRL4dAwENFyI
64s14SCsur1NDZpDfyONpbeSo/z2QB/ndenJAmlQIGoqgWAugWgpg2wpg2QpA28pAm1RwKUP1cIO
nowOJwfiY7kfoImXFg/YVOBVJSzCNTAHny7OVLcmJ0pfyo6V78iOlr5UnUK34n/Dw0tYdbnXeI1X
jv8DmlC3LsjS9FcAAAAASUVORK5CYII=
'@

function Get-MapsimEmblem {
  if ($script:GuiEmblem) { return $script:GuiEmblem }
  try {
    $bytes = [Convert]::FromBase64String(($script:MapsimEmblemB64 -replace '\s', ''))
    $stream = New-Object System.IO.MemoryStream(, $bytes)
    $script:GuiEmblem = [System.Drawing.Image]::FromStream($stream)
  } catch { $script:GuiEmblem = $null }
  return $script:GuiEmblem
}

function Hide-GuiError {
  try {
    if ($script:GuiErrorTimer) { $script:GuiErrorTimer.Stop() }
    if ($script:GuiErrorStrip) { $script:GuiErrorStrip.Visible = $false }
  } catch { }
}

# One frame of the sheen. The timer only runs while an error is on screen and
# stops by itself, so an idle menu costs nothing.
function Step-GuiError {
  if (-not $script:GuiErrorStrip) { return }
  if ([Environment]::TickCount -gt $script:GuiErrorUntil) { Hide-GuiError; return }
  $script:GuiErrorPhase += 0.035
  if ($script:GuiErrorPhase -gt 1.0) { $script:GuiErrorPhase = 0.0 }
  try { $script:GuiErrorStrip.Invalidate() } catch { }
}

function Paint-GuiError([object]$Sender, [object]$e) {
  $r = $Sender.ClientRectangle
  if ($r.Width -le 4 -or $r.Height -le 4) { return }
  $g = $e.Graphics
  $warn = ($script:GuiErrorKind -eq 'WARN')
  $tile = $(if ($warn) { '#241C10' } else { '#22101C' })
  $bg = New-Object System.Drawing.Drawing2D.LinearGradientBrush($r, [System.Drawing.ColorTranslator]::FromHtml($tile), [System.Drawing.ColorTranslator]::FromHtml('#0E1017'), 90.0)
  $g.FillRectangle($bg, $r)
  $bg.Dispose()
  # brand hairline along the bottom edge, magenta into purple
  $edgeRect = New-Object System.Drawing.Rectangle(0, ($r.Height - 2), $r.Width, 2)
  $edge = New-Object System.Drawing.Drawing2D.LinearGradientBrush($edgeRect, [System.Drawing.ColorTranslator]::FromHtml('#F213EF'), [System.Drawing.ColorTranslator]::FromHtml('#8311EC'), 0.0)
  $g.FillRectangle($edge, $edgeRect)
  $edge.Dispose()
  # severity bar on the edge the page is read from
  $sev = [System.Drawing.ColorTranslator]::FromHtml($(if ($warn) { '#F3B64A' } else { '#F04F5F' }))
  $barX = $(if ($script:MapsimLang -eq 'fa') { $r.Width - 3 } else { 0 })
  $bar = New-Object System.Drawing.SolidBrush($sev)
  $g.FillRectangle($bar, (New-Object System.Drawing.Rectangle($barX, 0, 3, $r.Height)))
  $bar.Dispose()
  # the sheen: one soft band travelling across the tile
  $bandW = [int]($r.Width * 0.30)
  if ($bandW -lt 24) { $bandW = 24 }
  $x = [int](($r.Width + $bandW) * $script:GuiErrorPhase) - $bandW
  $bandRect = New-Object System.Drawing.Rectangle($x, 0, $bandW, $r.Height)
  $sheen = New-Object System.Drawing.Drawing2D.LinearGradientBrush($bandRect, [System.Drawing.Color]::Transparent, [System.Drawing.Color]::Transparent, 0.0)
  $blend = New-Object System.Drawing.Drawing2D.ColorBlend(3)
  $blend.Colors = [System.Drawing.Color[]]@([System.Drawing.Color]::Transparent, [System.Drawing.Color]::FromArgb(40, 242, 19, 239), [System.Drawing.Color]::Transparent)
  $blend.Positions = [float[]]@(0.0, 0.5, 1.0)
  $sheen.InterpolationColors = $blend
  $g.FillRectangle($sheen, $bandRect)
  $sheen.Dispose()
}

# Called by Write-MapsimError. The line it receives is already translated and
# coloured for the log; the strip shows the same sentence without the escapes.
function Show-GuiError([string]$Line, [string]$Kind) {
  if (-not $script:GuiHost -or -not $script:GuiAlive) { return }
  if (-not $script:GuiErrorStrip) { return }
  try {
    $text = ([regex]::Replace($Line, "$([char]27)\[[0-9;]*m", '')).Trim()
    $script:GuiErrorKind = $Kind
    $script:GuiErrorLabel.Text = $text
    $script:GuiErrorPhase = 0.0
    $script:GuiErrorUntil = [Environment]::TickCount + 7000
    $script:GuiErrorStrip.Visible = $true
    if ($script:GuiErrorTimer -and -not $script:GuiErrorTimer.Enabled) { $script:GuiErrorTimer.Start() }
    $script:GuiErrorStrip.Invalidate()
    [System.Windows.Forms.Application]::DoEvents()
  } catch { }
}

function Save-GuiSnapshot {
  # Diagnostics only (MAPSIM_MENU_SNAPSHOT): a screen grab of the window plus the
  # plain text it holds, so the log can be checked without a person looking at it.
  try {
    $form = $script:GuiForm
    # A screen grab only shows the window while it is on top.
    $wasTop = [bool]$form.TopMost
    $form.TopMost = $true
    try { $form.Activate() } catch { }
    [System.Windows.Forms.Application]::DoEvents()
    Start-Sleep -Milliseconds 300
    $bounds = $form.Bounds
    $bmp = New-Object System.Drawing.Bitmap($bounds.Width, $bounds.Height)
    $graphics = [System.Drawing.Graphics]::FromImage($bmp)
    try { $graphics.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size) }
    catch { $form.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $bounds.Width, $bounds.Height))) }
    $graphics.Dispose()
    $bmp.Save($script:GuiSnapshot, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    $form.TopMost = $wasTop
    $log = $script:GuiLog
    $dump = @("chars : $($log.TextLength)", "lines : $($log.Lines.Count)", '--- text ---') + @($log.Lines)
    [IO.File]::WriteAllLines("$($script:GuiSnapshot).txt", $dump, (New-Object System.Text.UTF8Encoding($false)))
  } catch {
    try { [IO.File]::AppendAllText("$($script:GuiSnapshot).err", $_.Exception.Message) } catch { }
  }
}

function Read-GuiLine([string]$Prompt, [bool]$Secret) {
  if (-not $script:GuiAlive) { exit }
  if ($Prompt) { Write-GuiLine $Prompt $false $null }
  $script:GuiAnswer = $null
  $script:GuiInput.Text = ''
  $script:GuiInput.UseSystemPasswordChar = $Secret
  $script:GuiPanel.Visible = $true
  [void]$script:GuiInput.Focus()
  $tick = [Environment]::TickCount
  while ($null -eq $script:GuiAnswer) {
    if (-not $script:GuiAlive) { exit }
    [System.Windows.Forms.Application]::DoEvents()
    Start-Sleep -Milliseconds 20
    if ($script:GuiSnapshot -and -not $script:GuiSnapTaken -and (([Environment]::TickCount - $tick) -gt 600)) {
      $script:GuiSnapTaken = $true
      Save-GuiSnapshot
      exit
    }
  }
  $answer = [string]$script:GuiAnswer
  $script:GuiAnswer = $null
  $script:GuiInput.UseSystemPasswordChar = $false
  $script:GuiPanel.Visible = $false
  [System.Windows.Forms.Application]::DoEvents()
  return $answer
}

function Initialize-MapsimHost {
  if ($script:GuiHost) { return }
  if ($script:MapsimLang -ne 'fa') { return }
  if ($Console -or $env:MAPSIM_MENU_CONSOLE -eq '1') {
    # Asked to stay in the console: say so in Persian, then draw text only.
    Write-Host 'note: Persian needs the window; press L and choose English for the console.'
    return
  }
  try {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
    Add-Type -AssemblyName System.Drawing -ErrorAction Stop
    [System.Windows.Forms.Application]::EnableVisualStyles()

    $family = Get-GuiFontFamily
    try { $script:GuiFont = New-Object System.Drawing.Font($family, 11.5) }
    catch { $script:GuiFont = New-Object System.Drawing.Font('Segoe UI', 11.5) }
    try { $script:GuiMono = New-Object System.Drawing.Font('Consolas', 10.5) }
    catch { $script:GuiMono = $script:GuiFont }
    try { $script:GuiTitleFont = New-Object System.Drawing.Font($family, 21, [System.Drawing.FontStyle]::Bold) }
    catch { $script:GuiTitleFont = New-Object System.Drawing.Font('Segoe UI', 21, [System.Drawing.FontStyle]::Bold) }

    $form = New-Object System.Windows.Forms.Form
    # On Windows the title bar is what a customer calls "the header", so it
    # carries the menu counter as well as the wordmark inside the window.
    $form.Text = 'Mapsim BOT  ·  menu ' + $MapsimMenuVersion
    $form.ClientSize = New-Object System.Drawing.Size(940, 740)
    $form.MinimumSize = New-Object System.Drawing.Size(720, 520)
    $form.StartPosition = 'CenterScreen'
    $form.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#14161B')
    $form.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#E6EDF3')
    $form.Font = $script:GuiFont

    $log = New-Object System.Windows.Forms.RichTextBox
    $log.Dock = 'Fill'
    $log.ReadOnly = $true
    $log.BorderStyle = 'None'
    $log.WordWrap = $true
    # A vertical bar, not none. With 'None' the log had no scroll range at all, so
    # ScrollToCaret could not move the page and every line below the window was
    # simply lost - the truncation reported on the licence screen. The bar sits at
    # the reading edge (left in Persian, right in English) and the control reserves
    # its width: measured 908 px docked against 891 px of client, so the text does
    # not run under it and no inset is needed.
    $log.ScrollBars = 'Vertical'
    $log.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#14161B')
    $log.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#E6EDF3')
    $log.Font = $script:GuiFont
    $log.DetectUrls = $false
    # The answer strip and the error strip both take height from the log when they
    # appear, and a page that ended at the old bottom edge then sits below the new
    # one - the question itself was the line that disappeared. Following the caret
    # on every size change keeps the newest line on screen through all of them.
    $log.Add_ClientSizeChanged({
      if (-not $script:GuiLog) { return }
      try {
        $script:GuiLog.SelectionStart = $script:GuiLog.TextLength
        $script:GuiLog.SelectionLength = 0
        $script:GuiLog.ScrollToCaret()
      } catch { }
    })

    $panel = New-Object System.Windows.Forms.Panel
    $panel.Dock = 'Bottom'
    $panel.Height = 58
    $panel.Padding = New-Object System.Windows.Forms.Padding(12, 10, 12, 10)
    $panel.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#1B1F26')
    $panel.Visible = $false

    $grid = New-Object System.Windows.Forms.TableLayoutPanel
    $grid.Dock = 'Fill'
    $grid.ColumnCount = 2
    $grid.RowCount = 1
    [void]$grid.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, 100)))
    [void]$grid.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Absolute, 110)))

    $input = New-Object System.Windows.Forms.TextBox
    $input.Dock = 'Fill'
    $input.BorderStyle = 'FixedSingle'
    $input.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#0F1115')
    $input.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#E6EDF3')
    $input.Font = $script:GuiFont
    $input.Margin = New-Object System.Windows.Forms.Padding(0, 0, 8, 0)

    $ok = New-Object System.Windows.Forms.Button
    $ok.Dock = 'Fill'
    $ok.Text = 'OK'
    $ok.FlatStyle = 'Flat'
    $ok.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#2F6FEB')
    $ok.ForeColor = [System.Drawing.Color]::White
    $ok.Font = $script:GuiFont

    [void]$grid.Controls.Add($input, 0, 0)
    [void]$grid.Controls.Add($ok, 1, 0)
    [void]$panel.Controls.Add($grid)
    # A RichTextBox paints from its own edge and has no padding of its own, so a
    # right-to-left page ran every line into the right border and clipped the
    # last letter. A padded host gives the text the same margin in either
    # direction, which is what the screenshots of the licence screen showed.
    $host3 = New-Object System.Windows.Forms.Panel
    $host3.Dock = 'Fill'
    $host3.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#14161B')
    $host3.Padding = New-Object System.Windows.Forms.Padding(16, 6, 16, 6)
    [void]$host3.Controls.Add($log)
    [void]$form.Controls.Add($host3)
    [void]$form.Controls.Add($panel)

    # Branded error strip: hidden until Write-MapsimError reports a problem. The
    # emblem is a real picture of the owner's logo; the tile, the hairline and the
    # travelling sheen are painted by Paint-GuiError. Set-GuiLanguage docks the
    # emblem to the reading edge, so the logo comes first in both languages.
    $strip = New-Object System.Windows.Forms.Panel
    $strip.Dock = 'Top'
    $strip.Height = 58
    $strip.Visible = $false
    $strip.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#14161B')
    $strip.Add_Paint({ param($s, $e) Paint-GuiError $s $e })

    $emblem = New-Object System.Windows.Forms.PictureBox
    $emblem.Dock = 'Left'
    $emblem.Width = 60
    $emblem.SizeMode = 'Zoom'
    $emblem.Padding = New-Object System.Windows.Forms.Padding(14, 10, 8, 12)
    $emblem.BackColor = [System.Drawing.Color]::Transparent
    $emblem.Image = Get-MapsimEmblem

    $errLabel = New-Object System.Windows.Forms.Label
    $errLabel.Dock = 'Fill'
    $errLabel.AutoSize = $false
    $errLabel.TextAlign = 'MiddleLeft'
    $errLabel.Padding = New-Object System.Windows.Forms.Padding(0, 6, 16, 8)
    $errLabel.BackColor = [System.Drawing.Color]::Transparent
    $errLabel.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#F5E9FF')
    $errLabel.Font = $script:GuiFont

    [void]$strip.Controls.Add($errLabel)
    [void]$strip.Controls.Add($emblem)
    [void]$form.Controls.Add($strip)

    $errTimer = New-Object System.Windows.Forms.Timer
    $errTimer.Interval = 60
    $errTimer.Add_Tick({ Step-GuiError })

    $form.AcceptButton = $ok

    $ok.Add_Click({
      if ($null -eq $script:GuiAnswer) { $script:GuiAnswer = $script:GuiInput.Text }
    })
    $form.Add_FormClosing({
      $script:GuiClosed = $true
      $script:GuiAlive = $false
      if ($null -eq $script:GuiAnswer) { $script:GuiAnswer = '' }
    })

    $script:GuiForm = $form
    $script:GuiLog = $log
    $script:GuiPanel = $panel
    $script:GuiInput = $input
    $script:GuiButton = $ok
    $script:GuiErrorStrip = $strip
    $script:GuiErrorPic = $emblem
    $script:GuiErrorLabel = $errLabel
    $script:GuiErrorTimer = $errTimer
    $script:GuiAlive = $true
    $script:GuiHost = $true
    # Direction, button text and input alignment all come from the language;
    # nothing here is hard-wired to right-to-left.
    Set-GuiLanguage
    $form.Show()
    [System.Windows.Forms.Application]::DoEvents()
    $form.Activate()
    Start-GuiWheel

    # The shim owns the console window it opened, so it is hidden once the menu
    # has a window of its own; started from an existing terminal the console is
    # left alone. Close-MapsimHost brings it back when the menu returns to
    # English.
    if ($env:MAPSIM_MENU_SHIM -eq '1') {
      $hostType = Get-ConsoleHostType
      if ($hostType) {
        try {
          $handle = $hostType::GetConsoleWindow()
          if ($handle -ne [IntPtr]::Zero) { [void]$hostType::ShowWindow($handle, 0) }
        } catch { }
      }
    }
  } catch {
    $script:GuiHost = $false
    $script:GuiAlive = $false
    Write-Host 'note: the Persian window could not be opened; the menu continues in this console.'
    Write-Host 'note: Persian needs the window; press L and choose English for the console.'
  }
}

# Windows delivers a wheel turn to the control that holds the focus, and while
# the menu is asking a question that is the answer box, not the log. Measured on
# this machine: with the box focused a real turn over the log moved it by 0
# lines, with the log focused the same turn moved it by 18. This filter hands the
# turn to the log whenever the pointer is over it, without taking the focus off
# the answer box, so a page can be read back while the prompt is still waiting.
function Get-GuiWheelType {
  if (-not ('MapsimGuiWheel' -as [type])) {
    try {
      Add-Type -Language CSharp -ReferencedAssemblies 'System.Windows.Forms.dll', 'System.Drawing.dll' -TypeDefinition @'
using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public sealed class MapsimGuiWheel : IMessageFilter {
    public IntPtr Target;

    [DllImport("user32.dll")]
    private static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wParam, IntPtr lParam);

    public bool PreFilterMessage(ref Message m) {
        if (m.Msg != 0x020A) { return false; }
        if (Target == IntPtr.Zero) { return false; }
        Control log = Control.FromHandle(Target);
        if (log == null || !log.IsHandleCreated || !log.Visible) { return false; }
        if (log.Focused) { return false; }
        int lp = m.LParam.ToInt32();
        Point p = new Point((short)(lp & 0xFFFF), (short)((lp >> 16) & 0xFFFF));
        if (!log.RectangleToScreen(log.ClientRectangle).Contains(p)) { return false; }
        SendMessage(Target, m.Msg, m.WParam, m.LParam);
        return true;
    }
}
'@
    } catch { return $null }
  }
  return ('MapsimGuiWheel' -as [type])
}

function Start-GuiWheel {
  if ($script:GuiWheel) { return }
  $type = Get-GuiWheelType
  if (-not $type -or -not $script:GuiLog) { return }
  try {
    $filter = [Activator]::CreateInstance($type)
    $filter.Target = $script:GuiLog.Handle
    [System.Windows.Forms.Application]::AddMessageFilter($filter)
    $script:GuiWheel = $filter
  } catch { $script:GuiWheel = $null }
}

function Stop-GuiWheel {
  if (-not $script:GuiWheel) { return }
  try { [System.Windows.Forms.Application]::RemoveMessageFilter($script:GuiWheel) } catch { }
  $script:GuiWheel = $null
}

# The console handle is needed twice: once to hide the console the shim opened,
# once to bring it back when the menu switches to English.
function Get-ConsoleHostType {
  if (-not ('Mapsim.ConsoleHost' -as [type])) {
    try {
      Add-Type -Namespace Mapsim -Name ConsoleHost -MemberDefinition '[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow(); [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow); [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);'
    } catch { return $null }
  }
  return ('Mapsim.ConsoleHost' -as [type])
}

# Closing the window is not the same as exiting the menu: the console takes the
# next page. English is a console language here, so leaving the window open
# would paint it into a right-to-left page - the broken layout reported on 1.0.9.
function Close-MapsimHost {
  if (-not $script:GuiHost) { return }
  $script:GuiAlive = $false
  $script:GuiHost = $false
  Stop-GuiWheel
  try { $script:GuiForm.Close() } catch { }
  try { $script:GuiForm.Dispose() } catch { }
  try { $script:GuiErrorTimer.Stop(); $script:GuiErrorTimer.Dispose() } catch { }
  try { $script:GuiEmblem.Dispose() } catch { }
  $script:GuiErrorTimer = $null
  $script:GuiErrorStrip = $null
  $script:GuiErrorPic = $null
  $script:GuiErrorLabel = $null
  $script:GuiEmblem = $null
  $script:GuiForm = $null
  $script:GuiLog = $null
  $script:GuiPanel = $null
  $script:GuiInput = $null
  $script:GuiButton = $null
  $script:GuiPending = ''
  $script:GuiSnapTaken = $false
  $hostType = Get-ConsoleHostType
  if ($hostType) {
    try {
      $handle = $hostType::GetConsoleWindow()
      if ($handle -ne [IntPtr]::Zero) {
        [void]$hostType::ShowWindow($handle, 5)
        [void]$hostType::SetForegroundWindow($handle)
      }
    } catch { }
  }
}

# ------------------------------------------------------------------ entrypoint

# The one-shot switches print into this console, which cannot draw Persian, so
# they answer in English even when the menu itself is set to Persian. Only the
# file on disk decides the language; this never writes it.
if ($Status -or $Stop -or $RemoveService -or $Uninstall -or $Bootstrap -or $AutoUpdate -or $UpdateNow) { $script:MapsimLang = 'en' }

# An older install may still carry the derived login and the python bridge; a
# bridge left running would hold the port. Clear them before anything starts.
Remove-LegacyPieces

if ($Uninstall) { Uninstall-Everything; return }
if ($RemoveService) { Remove-Service; Write-Host 'service removed.'; return }
if ($Stop) { Stop-Dashboard; return }
if ($Status) { Show-Status; return }

# The hourly task runs this branch. No window, no menu, no question: it does what
# the automatic policy would have done the next time the menu was opened, which on
# a machine that is rarely opened is otherwise never.
if ($AutoUpdate) {
  Trim-Logs
  Invoke-AutoUpdatePass
  return
}

# The dashboard's update button lands here. It is the same work the menu's U key
# does - pressed by a person who asked for it - so it ignores the stored policy:
# 'notify' must not talk back to someone who just clicked Update.
if ($UpdateNow) {
  Trim-Logs
  Update-EverythingNow
  return
}

# --------------------------------------------------------- install the licence half
# The shop's launcher runs this bootstrap, and a customer who bought the Expert
# should not have to discover that only the dashboard arrived. The licence Agent is
# installed, the terminal is registered, an existing lease is never asked for
# again, the refresh task is pointed at whatever actually runs the Agent, and the
# Expert is deployed. Every step is idempotent, so the same command repairs a
# machine that already has parts of the product.
function Invoke-AgentBootstrap {
  Write-Host ''
  Ui-Head 'licence Agent'
  if (-not (Install-Agent)) {
    Write-MapsimError 'the licence Agent could not be installed - the Expert cannot be activated yet.'
    return
  }
  if (Test-Path $AgentExe) {
    Write-Host "  agent      : standalone build $((Get-AgentBinaryVersion))"
  }
  else {
    Write-Host "  agent      : script $((Get-AgentFileVersion $AgentPy)) - this needs Python 3"
  }
  if (-not (Test-Path $AgentLeaseFile)) {
    # No lease at all: the serial is the one thing nobody else can supply, so the
    # menu asks for it once and pipes it to the Agent. It is never stored in the
    # launcher, an environment variable or the clipboard.
    Write-Host ''
    Write-Hint 'this machine has no licence yet - paste the serial the shop sent you.'
    Activate-Agent
  }
  else {
    Write-Host ''
    Write-Host 'a licence is already stored on this machine - nothing is asked for it again.'
    $null = Get-AgentFields
    if ((Get-AgentTerminalCount) -eq 0) { $null = Register-AgentTerminal '' }
    $null = Sync-AgentTask -Quiet
    $code = Invoke-Agent @('refresh') -Capture
    # An account refusal is not "could not be refreshed": the bootstrap runs unattended, and
    # the one sentence worth printing there is the step that makes the next attempt work.
    if (-not (Write-AccountGateNote $code) -and $code -ne 0) {
      Write-Tag 'WARN' "the licence could not be refreshed (code $code) - the current lease keeps working."
    }
  }
  if (-not (Get-EaInstalledVersion)) {
    Write-Host ''
    Install-Ea ''
  }
  Show-InstallationState
}

# What is on this machine, one line per part, read back from the state instead of
# from what the installer intended. "Installation complete" used to be printed when
# only the dashboard had arrived: the Expert had no licence to read and nothing was
# renewing it. Each line below answers a question that can be checked.
function Show-InstallationState {
  Write-Host ''
  Ui-Head 'installation state'
  $missing = @()
  if (Test-Installed) {
    $v = Get-InstalledVersion
    if (-not $v) { $v = 'installed' }
    Ui-Status 'Dashboard' 'OK' $v
  }
  else { Ui-Status 'Dashboard' 'FAIL' 'not installed'; $missing += 'Dashboard' }
  if (Test-Path $AgentExe) {
    Ui-Status 'Agent' 'OK' "standalone $((Get-AgentBinaryVersion))"
  }
  elseif (Test-Path $AgentPy) {
    Ui-Status 'Agent' 'WARN' "script $((Get-AgentFileVersion $AgentPy)) - needs Python 3"
    $missing += 'standalone Agent'
  }
  else { Ui-Status 'Agent' 'FAIL' 'not installed'; $missing += 'Agent' }
  $state = ''
  $folders = 0
  if (Test-Path $AgentLeaseFile) {
    $fields = Get-AgentFields
    $state = [string]$fields['status']
    [void][int]::TryParse([string]$fields['terminals'], [ref]$folders)
  }
  if ($state -eq 'ACTIVE') { Ui-Status 'Licence' 'OK' 'active' }
  elseif ($state -eq 'GRACE') { Ui-Status 'Licence' 'WARN' 'in grace - refresh it (item 4)' }
  elseif ($state) { Ui-Status 'Licence' 'FAIL' $state; $missing += 'Licence' }
  else { Ui-Status 'Licence' 'FAIL' 'no licence on this machine'; $missing += 'Licence' }
  if ($folders -gt 0) { Ui-Status 'Terminals' 'OK' "$folders folder(s) receive the licence" }
  else { Ui-Status 'Terminals' 'FAIL' 'no MetaTrader folder registered'; $missing += 'terminal folder' }
  if (Test-AgentSchedule) {
    $kind = 'OK'
    $note = 'every hour'
    if (-not (Test-Path $AgentExe)) { $kind = 'WARN'; $note = 'every hour - runs through Python' }
    Ui-Status 'Auto refresh' $kind $note
  }
  else { Ui-Status 'Auto refresh' 'FAIL' 'not installed'; $missing += 'refresh task' }
  $ea = Get-EaInstalledVersion
  if ($ea) {
    $eaNote = $ea
    $eaTarget = Get-EaInstalledTarget
    if ($eaTarget) { $eaNote += " [$eaTarget]" }
    $eaDigest = Get-EaInstalledSha
    if ($eaDigest -and $eaDigest.Length -ge 8) { $eaNote += " ($($eaDigest.Substring(0, 8)))" }
    # A version number says which tag was installed; only the terminal knows whether
    # this CPU can run the bytes that came with it.
    $fault = Get-EaLoadFault @(Get-EaSelectedFolders)
    if ($fault -and $fault.fresh) {
      $arch = Get-EaRequiredArch $fault.line
      if ($arch) { Ui-Status 'Expert' 'FAIL' "this CPU cannot run it - it needs $arch" }
      else { Ui-Status 'Expert' 'FAIL' 'the terminal refused this Expert' }
      $missing += 'Expert'
      if ($eaTarget -and $eaTarget -ne 'x64-regular') {
        Write-Hint 'the portable build replaces it: open item 9 (Expert Advisor) or run Mapsim_BOT -ExpertBuild portable.'
      }
    }
    elseif ($fault) { Ui-Status 'Expert' 'OK' "$eaNote - an earlier build was refused here" }
    else { Ui-Status 'Expert' 'OK' $eaNote }
  }
  else { Ui-Status 'Expert' 'FAIL' 'not installed'; $missing += 'Expert' }
  Write-Host ''
  if ($missing.Count -eq 0) {
    Write-Tag 'OK' 'the dashboard, the licence and the Expert are installed on this machine.'
  }
  else {
    Write-Tag 'WARN' ("not complete yet: " + ($missing -join ', ') + ' - open Mapsim_BOT and follow the lines above.')
  }
}

if ($Bootstrap) {
  if (-not (Test-Installed)) { Install-Dashboard }
  else { Install-Self; Write-Shim }
  if ($Public) {
    Write-EnvFile '0.0.0.0'
    $null = New-AccessKey
    Write-Host 'public access: reachable from other devices on 0.0.0.0.'
    Write-Host '  start the dashboard from the menu (2) - it prints one ready link, no username or password.'
    # The firewall rule follows the chosen port inside Start-Dashboard and
    # Install-Service; a hardcoded 8765 rule left every other port closed.
  }
  if ($Service) {
    Install-Service
    Write-Host 'task installed and enabled: the dashboard starts now and at every logon.'
    if (-not (Test-LicenseReady)) {
      Write-Host 'note: the dashboard needs a valid Mapsim license before it runs.'
      Write-Host '      open Mapsim_BOT and choose 12 (License).'
    }
  } elseif (-not $NoLaunch) {
    if (-not (Get-DashboardPid)) {
      Write-Host ''
      if (-not (Test-LicenseReady)) {
        Write-Host 'the dashboard was not started: a valid Mapsim license is required.'
        Write-Host 'open Mapsim_BOT and choose 12 (License).'
      } else {
        Write-Host 'starting the dashboard ...'
        $port = 8765
        if ((Test-PortListening $port) -and -not (Test-DashboardUp $port)) {
          $port = 8766
          Write-Host "note: port 8765 is busy, using $port."
        }
        Start-Dashboard (Get-CurrentBind) $port
      }
    } else {
      Write-Host "the dashboard is already running (pid $(Get-DashboardPid))."
    }
  }
  Invoke-AgentBootstrap
  Write-Host ''
  Write-Host "done. From now on manage everything with:  $ShimPath"
  return
}

Initialize-MapsimHost
Show-Menu
if ($script:GuiHost) { try { $script:GuiForm.Close() } catch { } }
