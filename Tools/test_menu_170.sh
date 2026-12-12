#!/bin/sh
# Offline harness for mapsim-menu.sh 1.7.5: the Expert build catalogue,
# the licence handoff and the uninstall submenu parity.
#
# The functions are lifted out of the menu file by name, so nothing here installs,
# downloads or touches an installed product. Each one is then asked the questions a
# customer's machine would ask: which builds exist, which one belongs here, what
# happens when the digest disagrees, and whether a refusal written by MetaTrader is
# told apart from the same refusal a day older.
#
# Run it from a checkout with no arguments: it finds Dashboard_Release/mapsim-menu.sh
# beside the Tools/ folder this file lives in. Pass a path to test a working copy.
set -u

here=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd)
[ -n "$here" ] || here=.
def_src="$here/../Dashboard_Release/mapsim-menu.sh"
[ -f "$def_src" ] || def_src="/d/MP/Mapsim/Mapsim Bot/Source code/V1/_scratch/ea-fix/mapsim-menu.sh"
SRC=${1:-$def_src}
def_repo="$here/.."
[ -f "$def_repo/Tools/ea-builds.ps1" ] || def_repo="d:/MP/GitHub/Mapsim_Assistance_Bot"
REPO_DIR=${2:-$def_repo}
fails=0
skips=0

if [ ! -f "$SRC" ]; then
  echo "harness cannot find the menu file: $SRC" >&2
  exit 2
fi

say_ok() { printf '  ok    %s\n' "$1"; }
say_fail() { printf '  FAIL  %s\n' "$1"; fails=$((fails + 1)); }
say_skip() { printf '  skip  %s\n' "$1"; skips=$((skips + 1)); }
check() { if [ "${1:-1}" = "0" ]; then say_ok "${2:-unnamed check}"; else say_fail "${2:-unnamed check}"; fi; }

# ea_build_select reports through globals as well as stdout, and a command
# substitution would run it in a subshell and lose them. So the row goes to a file
# and the globals stay in this shell - the same way the menu uses them.
choose() { # choose <policy-argument> <targets file>
  ea_build_policy "$1"
  ea_build_select "$2" > "$WORK/select.out"
  CHOSE=$(cut -d'|' -f1 "$WORK/select.out")
}

# ---------------------------------------------------------------- 1. the file itself
printf -- '--- 1. syntax and the promises the file makes\n'
sh -n "$SRC" 2>/dev/null
check $? "the file parses as POSIX shell (sh -n)"
grep -q '^MENU_VERSION=1\.9\.1' "$SRC"
check $? "menu version is 1.9.1"
def_ps1="$here/../Dashboard_Release/mapsim-menu.ps1"
[ -f "$def_ps1" ] || def_ps1="/d/MP/Mapsim/Mapsim Bot/Source code/V1/_scratch/ea-fix/mapsim-menu.ps1"
PS1_SRC=${3:-$def_ps1}
grep -q "'1\.9\.1'" "$PS1_SRC"
check $? "the Windows menu carries the same version"
# Menu box graphics regression (1.7.4): the group heading pads to the full frame
# (it used to be 79 - 3, one column short) and ui_row clamps over-wide values.
grep -Fq 'pad=$((79 - 2 - ${#1}))' "$SRC"
check $? "ui_head pads to the full 79-column frame"
grep -Fq 'cut -c1-' "$SRC"
check $? "ui_row clamps over-wide values to the frame"

# Uninstall submenu regression (1.7.5): item 8 now opens a granular submenu with
# the same keep-data standard as the Windows menu - the database and the licence
# survive unless the clean path (which backs up first) is chosen, and the Expert
# is removed only with MetaTrader closed. The snapshot option (12) already existed.
# Match the source directly (the extract() helper is defined further down).
for f in uninstall_dashboard uninstall_agent uninstall_ea uninstall_menu uninstall_keep_data \
         uninstall_clean remove_all_keep_data backup_user_data user_data_paths uninstall_ea_silent; do
  grep -qE "^$f\(\) \{" "$SRC"
  check $? "$f is defined"
done
grep -qF 'Uninstall - what stays and what goes' "$SRC"
check $? "menu_uninstall draws the keep/clean submenu header"
grep -qF 'ui_item "8" "Uninstall / remove (menu, dashboard, agent, Expert)"' "$SRC"
check $? "item 8 advertises the granular uninstall"
grep -qF 'if [ "${MENU_REMOVED:-0}" = "1" ]' "$SRC"
check $? "removing the control center exits the menu loop"
grep -qF 'mapsim-uninstall-' "$SRC"
check $? "the clean uninstall writes a timestamped backup archive"

# Licence cycle regression (1.7.7): Agent 2.3.5 deleted ~/.mapsim/device.json on
# uninstall, so re-activating the same serial on the SAME machine looked like a new
# device and the server refused it ("belongs to another machine"). The menu keeps the
# identity around a licence removal, and the local-only integrity verdicts are now
# explained as a refresh rather than a server lock.
grep -qE '^protect_device_identity\(\) \{' "$SRC"
check $? "protect_device_identity is defined"
grep -qF 'protect_device_identity agent_invoke uninstall' "$SRC"
check $? "a licence removal runs inside protect_device_identity"
grep -qF 'DEVICE_MISMATCH' "$SRC"
check $? "a device mismatch is explained as a local refresh, not a block"
grep -qF 'rebind this computer' "$SRC"
check $? "a device mismatch offers a rebind fallback so a diverged machine is never stranded"
grep -qF 'LEASE_TAMPERED' "$SRC"
check $? "a tampered lease is explained as a local file, not a server lock"
grep -qF 'this computer keeps its identity' "$SRC"
check $? "the licence removal promises the identity is kept"

# Error reporting (1.7.9): gate 2.2.0 answers a block with one sentence per code plus
# a technical line. The menu has to pass both through instead of printing only the
# verdict, and the clock / closed-serial cases get their own next step here too.
grep -qF 'why     : $detail' "$SRC"
check $? "the reason the dashboard gave is printed"
grep -qF 'code    : $technical' "$SRC"
check $? "the error code is printed so a screenshot is enough"
grep -qF '"$lstate" = CLOCK_SKEW' "$SRC"
check $? "a rolled back clock is given as a system setting, not a lock"
grep -qF 'BANNED_SECURITY' "$SRC"
check $? "a serial closed by the server is told apart from a local file fault"

# Version skew (1.8.0, gate 2.3.0): one licence is judged twice on one machine - by
# the installed agent and by the copy of the agent frozen inside the installed
# dashboard. When only the build refuses, the build is what is old, and the control
# center is the one component that can still reach that customer and say so.
grep -qF 'KEYSTORE_UNREADABLE' "$SRC"
check $? "the new agent verdict has its own next step"
grep -qF 'lskew=' "$SRC"
check $? "the licence screen compares the agent answer with the installed build"
grep -qF 'this build refuses a licence the agent accepts' "$SRC"
check $? "a build that refuses is named as the thing to update"
grep -qF 'nothing on the licence server is locked' "$SRC"
check $? "the skew says the licence server never blocked anything"
grep -qF 'Get-LicenseSkew' "$PS1_SRC"
check $? "the Windows menu carries the same comparison"

# ---------------------------------------------------------------- 1b. handoff
# A serial that reaches the Agent as an argument is readable by every other
# account on the machine - /proc/<pid>/cmdline on Linux, ps on macOS, the
# process-creation log wherever auditing is switched on - and it outlives the
# installation that used it. Comments may name the old form; live code may not.
live=$(sed 's/#.*//' "$SRC")
bad=$(printf '%s\n' "$live" | grep -cE '(activate|refresh) +--serial')
check $([ "$bad" = "0" ] && echo 0 || echo 1) "the serial is never an argument ($bad line(s) left)"
bad=$(printf '%s\n' "$live" | grep -c 'MAPSIM_SERIAL')
check $([ "$bad" = "0" ] && echo 0 || echo 1) "the serial is never parked in the environment ($bad left)"
# 1.9.0: activation now asks which trading account the licence will be bound to before
# the serial is spent, so the argument list is built with set -- instead of being a
# literal. The property these two lines guard has not moved: the serial still reaches
# the Agent on standard input only, and the list that is allowed to carry the account
# arguments must start without any credential in it.
printf '%s\n' "$live" | grep -qF 'set -- activate --yes'
check $? "the menu still calls activate"
printf '%s\n' "$live" | grep -qF '| agent_invoke "$@"'
check $? "the serial is piped to the Agent on stdin"
bad=$(printf '%s\n' "$live" | grep -cE 'set -- "\$@" --serial')
check $([ "$bad" = "0" ] && echo 0 || echo 1) "the built argument list never grows a serial ($bad line(s))"
printf '%s\n' "$live" | grep -qF 'account_rows "$evout"'
check $? "activation shows the account evidence before the serial is sent"
printf '%s\n' "$live" | grep -qF 'agent_account_ask "$evout"'
check $? "activation asks for agreement before the serial is sent"
grep -qF 'serial=""' "$SRC"
check $? "the shell drops its own copy of the serial afterwards"

# A name cannot state an instruction set; no live line may claim otherwise.
left=$(sed 's/#.*//' "$SRC" | grep -c '32-bit Windows build\|no Windows build found')
check $([ "$left" = "0" ] && echo 0 || echo 1) "the old 32-bit claim is gone from the code ($left left)"

# ---------------------------------------------------------------- 2. the functions
# Extract one function: from 'name() {' to the first line that is exactly '}'.
extract() {
  awk -v fn="$1" '
    $0 ~ "^"fn"\\(\\) \\{" { inside = 1 }
    inside { print }
    inside && $0 == "}" { exit }
  ' "$SRC"
}

printf -- '--- 2. the catalogue functions exist and load\n'
FUNCS="ea_state_value ea_installed_target ea_installed_at ea_cpu_profile ea_has_flags
ea_targets_rows ea_targets_default ea_build_policy ea_build_select ea_file_sha256 ea_validate_build ea_install_file
ea_required_arch ea_load_fault ea_repair_build ea_tag_drift ea_pick_expert
ea_latest_version ea_release_field agent_file_version agent_installed_version"
for f in $FUNCS; do
  body=$(extract "$f")
  check $([ -n "$body" ] && echo 0 || echo 1) "$f is defined"
done

# The globals the extracted code reads, and the stubs it calls.
OS=Linux
ARCH=x86_64
REPO="MAPSIM-co/Mapsim_Assistance_Bot"
MENU_CMD=Mapsim_BOT
EA_SUBFOLDER=Mapsim_Assistance_Bot
UPDATE_HTTP_TIMEOUT=15
EA_BUILD_REQUEST=""
FAKE_MQL5=""
WORK=$(mktemp -d 2>/dev/null) || { echo "no mktemp" >&2; exit 2; }
CONFIG_DIR="$WORK/config"
EA_STATE="$CONFIG_DIR/ea-state.env"
EA_CACHE_FILE="$CONFIG_DIR/ea-cache"
mkdir -p "$CONFIG_DIR"
msg_ok() { printf 'ok: %s\n' "$*"; }
msg_err() { printf 'err: %s\n' "$*" >&2; }
msg_warn() { printf 'warn: %s\n' "$*"; }
ask_default() { printf '%s' "$2"; }
wants_back() { return 1; }
ea_find_mql5() { printf '%s\n' "$FAKE_MQL5"; }
ea_installed_version() { ea_state_value EA_VERSION; }

eval "$(for f in $FUNCS; do extract "$f"; printf '\n'; done)"

# ---------------------------------------------------------------- 3. the real catalogue
printf -- '--- 3. the manifest the repository writes\n'
REAL="$REPO_DIR/Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/targets.env"
if [ -f "$REAL" ]; then
  rows=$(ea_targets_rows "$REAL")
  check $([ -n "$rows" ] && echo 0 || echo 1) "targets.env parses"
  check $([ "$(ea_targets_default "$REAL")" = "x64-regular" ] && echo 0 || echo 1) "default is x64-regular"
  n=$(printf '%s\n' "$rows" | wc -l | tr -d ' ')
  check $([ "$n" = "4" ] && echo 0 || echo 1) "four owner builds are published ($n)"
  while IFS='|' read -r id rank requires sha bytes install_as path; do
    file="$REPO_DIR/$path"
    got=$(ea_file_sha256 "$file")
    check $([ -n "$got" ] && [ "$got" = "$sha" ] && echo 0 || echo 1) "$id recorded digest matches"
    check $([ "$(wc -c < "$file" | tr -d ' ')" = "$bytes" ] && echo 0 || echo 1) "$id recorded size matches"
  done <<EOF
$rows
EOF
else
  say_skip "no targets.env in $REPO_DIR yet"
fi

# ---------------------------------------------------------------- 4. a full catalogue
ALL="$WORK/all.env"
{
  echo "schema|1"
  echo "default|x64-regular"
  echo "packaged|Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/Mapsim_Assistance_Bot.ex5"
  echo "x64-regular|1|10||aaa|773130|Mapsim_Assistance_Bot.ex5|Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/x64-regular/Mapsim_Assistance_Bot.ex5"
  echo "avx|1|20|avx|bbb|773200|Mapsim_Assistance_Bot.ex5|Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/avx/Mapsim_Assistance_Bot.ex5"
  echo "avx2|1|30|avx2+fma|ccc|775870|Mapsim_Assistance_Bot.ex5|Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/avx2/Mapsim_Assistance_Bot.ex5"
  echo "avx512|1|40|avx512f+fma|ddd|776100|Mapsim_Assistance_Bot.ex5|Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/avx512/Mapsim_Assistance_Bot.ex5"
} > "$ALL"
check $([ "$(ea_targets_rows "$ALL" | wc -l | tr -d ' ')" = "4" ] && echo 0 || echo 1) "four published builds are seen"
EMPTY="$WORK/none.env"
printf 'schema|1\ndefault|x64-regular\nx64-regular|0|10|||||\n' > "$EMPTY"
check $([ -z "$(ea_targets_rows "$EMPTY")" ] && echo 0 || echo 1) "an unpublished row is not a build"

# ---------------------------------------------------------------- 5. what each machine gets
printf -- '--- 5. the choice, per machine and per policy\n'
EA_SELECT_KIND=""
EA_SELECT_WHY=""
# machine <arch> <flags> <detectable> <request> <targets>  -> CHOSE / EA_SELECT_KIND / EA_SELECT_WHY
machine() {
  ARCH=$1
  ea_cpu_profile
  EA_CPU_FLAGS=$2
  EA_CPU_DETECTABLE=$3
  choose "$4" "$5"
}
machine x86_64 "avx avx2 fma" 1 portable "$ALL"
check $([ "$CHOSE" = "x64-regular" ] && echo 0 || echo 1) "explicit portable on an AVX2 Linux box: x64-regular"
machine x86_64 "avx avx2 fma" 1 best "$ALL"
check $([ "$CHOSE" = "avx2" ] && [ "$EA_SELECT_KIND" = "best" ] && echo 0 || echo 1) "best with avx2+fma: avx2"
machine x86_64 "avx avx2 fma avx512f" 1 best "$ALL"
check $([ "$CHOSE" = "avx512" ] && echo 0 || echo 1) "best with avx512f: avx512"
machine x86_64 "sse4_2 fpu vme de" 1 best "$ALL"
check $([ "$CHOSE" = "x64-regular" ] && echo 0 || echo 1) "best on an older CPU: x64-regular"
machine aarch64 "" 1 best "$ALL"
check $([ "$CHOSE" = "x64-regular" ] && echo 0 || echo 1) "ARM emulation conservatively chooses x64-regular"
machine x86_64 "" 0 best "$ALL"
check $([ "$CHOSE" = "x64-regular" ] && [ "$EA_SELECT_KIND" = "portable" ] && echo 0 || echo 1) "unreadable flags use portable"
choose avx2 "$ALL"
check $([ -z "$CHOSE" ] && echo 0 || echo 1) "an unverified accelerated pin is refused"
machine x86_64 "avx avx2" 1 best "$ALL"
check $([ "$CHOSE" = "avx" ] && echo 0 || echo 1) "AVX2 does not imply FMA"
machine x86_64 "avx avx2 fma" 1 '' "$ALL"
check $([ "$CHOSE" = "avx2" ] && echo 0 || echo 1) "automatic default chooses verified AVX2"
choose avx512 "$ALL"
check $([ -z "$CHOSE" ] && echo 0 || echo 1) "an incompatible pin is refused"
choose avx2 "$ALL"
check $([ "$CHOSE" = "avx2" ] && echo 0 || echo 1) "a typed target pins it"
choose "pin:avx" "$ALL"
check $([ "$CHOSE" = "avx" ] && echo 0 || echo 1) "pin: syntax works"
choose not-a-target "$ALL"
check $([ -z "$CHOSE" ] && echo 0 || echo 1) "an unknown target selects nothing"
case "$EA_SELECT_WHY" in
  *"published: x64-regular"*) check 0 "and it names what is published" ;;
  *) check 1 "and it names what is published ($EA_SELECT_WHY)" ;;
esac
choose best "$EMPTY"
check $([ -z "$CHOSE" ] && [ "$EA_SELECT_WHY" = "the catalogue lists no published build" ] && echo 0 || echo 1) "an empty catalogue says so"

NO_PORTABLE="$WORK/no-portable.env"
sed '/^x64-regular|/d' "$ALL" > "$NO_PORTABLE"
machine x86_64 "" 0 best "$NO_PORTABLE"
check $([ -z "$CHOSE" ] && echo 0 || echo 1) "unknown flags plus absent portable fails closed"
machine x86_64 "avx avx2 fma" 1 portable "$NO_PORTABLE"
check $([ -z "$CHOSE" ] && echo 0 || echo 1) "portable never silently substitutes AVX"
BAD_DEFAULT="$WORK/bad-default.env"
sed 's/^default|x64-regular$/default|avx512/' "$NO_PORTABLE" > "$BAD_DEFAULT"
machine x86_64 "" 1 best "$BAD_DEFAULT"
check $([ -z "$CHOSE" ] && echo 0 || echo 1) "unsupported catalogue default is refused"
choose portable "$BAD_DEFAULT"
check $([ -z "$CHOSE" ] && echo 0 || echo 1) "accelerated default cannot masquerade as portable"

# ---------------------------------------------------------------- 6. the policy knob
printf -- '--- 6. how the choice is asked for\n'
ea_build_policy ""
EA_BUILD_REQUEST=""
check $([ "$EA_POLICY_MODE" = "best" ] && echo 0 || echo 1) "no request means best verified support"
ea_build_policy "BEST"
check $([ "$EA_POLICY_MODE" = "best" ] && echo 0 || echo 1) "best is case-insensitive"
EA_BUILD_REQUEST=avx2
ea_build_policy ""
check $([ "$EA_POLICY_MODE" = "pin" ] && [ "$EA_POLICY_PIN" = "avx2" ] && echo 0 || echo 1) "the environment is honoured when nothing was typed"
ea_build_policy portable
check $([ "$EA_POLICY_MODE" = "portable" ] && echo 0 || echo 1) "a typed request beats the environment"
EA_BUILD_REQUEST=""

# ---------------------------------------------------------------- 7. the terminal decides
printf -- '--- 7. the refusal is read out of MetaTrader log\n'
check $([ "$(ea_required_arch "19:51:15.001 ; your CPU architecture does not allow to run the file 'Mapsim_Assistance_Bot.ex5': AVX2 required, you have X64 only")" = "AVX2" ] && echo 0 || echo 1) "the required instruction set is read from the line"
check $([ -z "$(ea_required_arch '19:51:15.001 ; nothing interesting here')" ] && echo 0 || echo 1) "an unrelated line names no architecture"
FAKE_MQL5="$WORK/MQL5"
mkdir -p "$FAKE_MQL5/Logs"
TODAY=$(date +%Y%m%d)
printf '12:00:00.001 ; an unrelated line\n' > "$FAKE_MQL5/Logs/$TODAY.log"
ea_load_fault
check $([ -z "$EA_FAULT_LINE" ] && echo 0 || echo 1) "a log without a refusal is no fault"
printf "%s ; your CPU architecture does not allow to run the file 'Mapsim_Assistance_Bot.ex5': AVX2 required, you have X64 only\n" \
  "$(date +%H:%M:%S)" >> "$FAKE_MQL5/Logs/$TODAY.log"
printf 'EA_VERSION=v24.0.48\nEA_TARGET=avx2\nEA_INSTALLED_AT=%s\n' "$(($(date +%s) - 3600))" > "$EA_STATE"
ea_load_fault
check $([ "$EA_FAULT_FRESH" = "1" ] && echo 0 || echo 1) "a refusal written after the install is fresh"
printf 'EA_VERSION=v24.0.48\nEA_TARGET=avx2\nEA_INSTALLED_AT=%s\n' "$(($(date +%s) + 3600))" > "$EA_STATE"
ea_load_fault
check $([ "$EA_FAULT_FRESH" = "0" ] && [ -n "$EA_FAULT_LINE" ] && echo 0 || echo 1) "a refusal from before the install is history, not a new failure"
check $([ "$(ea_installed_target)" = "avx2" ] && echo 0 || echo 1) "the installed target is read back from the state"
if command -v iconv >/dev/null 2>&1; then
  printf '%s ; your CPU architecture does not allow to run the file Mapsim_Assistance_Bot.ex5: AVX512 required\n' "$(date +%H:%M:%S)" |
    iconv -f UTF-8 -t UTF-16LE > "$FAKE_MQL5/Logs/$TODAY.log" 2>/dev/null
  printf 'EA_VERSION=v24.0.48\nEA_TARGET=avx512\nEA_INSTALLED_AT=%s\n' "$(($(date +%s) - 10))" > "$EA_STATE"
  ea_load_fault
  check $([ "$EA_FAULT_FRESH" = "1" ] && [ "$(ea_required_arch "$EA_FAULT_LINE")" = "AVX512" ] && echo 0 || echo 1) "a real UTF-16 log is readable"
else
  say_skip "no iconv: the UTF-16 log path was not exercised"
fi

printf '00:00:00 ; CPU architecture does not allow Mapsim_Assistance_Bot.ex5: AVX2 required\n' > "$FAKE_MQL5/Logs/$TODAY.log"
printf '%s ; unrelated new log entry\n' "$(date +%H:%M:%S)" >> "$FAKE_MQL5/Logs/$TODAY.log"
printf 'EA_INSTALLED_AT=%s\n' "$(date +%s)" > "$EA_STATE"
ea_load_fault
check $([ "$EA_FAULT_FRESH" = 0 ] && echo 0 || echo 1) 'appending unrelated log entries does not make an old refusal fresh'

# ---------------------------------------------------------------- 7b. installation integrity
printf -- '--- 7b. canonical installation and recoverable backups\n'
portable=$(ea_targets_rows "$REAL" | awk -F'|' '$1=="x64-regular" {print; exit}')
ea_validate_build "$REPO_DIR" "$portable"
check $? 'portable fallback validates before installation'
bad=$(printf '%s\n' "$portable" | sed 's|Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/x64-regular/|../|')
if ea_validate_build "$REPO_DIR" "$bad"; then say_fail 'path traversal refused'; else say_ok 'path traversal refused'; fi
source="$REPO_DIR/$(printf '%s' "$portable" | cut -d'|' -f7)"
sha=$(printf '%s' "$portable" | cut -d'|' -f4)
bytes=$(printf '%s' "$portable" | cut -d'|' -f5)
dir="$FAKE_MQL5/Experts/$EA_SUBFOLDER"
mkdir -p "$dir/avx512"
printf old > "$dir/avx512/old.ex5"
printf flat > "$FAKE_MQL5/Experts/Mapsim_Assistance_Bot_old.ex5"
printf unrelated > "$FAKE_MQL5/Experts/OtherExpert.ex5"
ea_install_file "$source" "$FAKE_MQL5" "$sha" "$bytes"
check $? 'verified installation succeeds'
check $([ "$(find "$dir" -name '*.ex5' | wc -l | tr -d ' ')" = 1 ] && echo 0 || echo 1) 'exactly one compiled Expert remains active'
check $([ "$(ea_file_sha256 "$dir/Mapsim_Assistance_Bot.ex5")" = "$sha" ] && echo 0 || echo 1) 'installed bytes match the manifest'
check $([ "$(find "$CONFIG_DIR/ea-backups" -name '*.ex5' | wc -l | tr -d ' ')" = 2 ] && echo 0 || echo 1) 'old variants archived outside Experts'
check $([ -f "$FAKE_MQL5/Experts/OtherExpert.ex5" ] && echo 0 || echo 1) 'unrelated Expert preserved'
ea_install_file "$source" "$FAKE_MQL5" "$sha" "$bytes"
check $? 'repeat installation succeeds'
if ea_install_file "$source" "$FAKE_MQL5" bad "$bytes"; then say_fail 'bad digest refused'; else say_ok 'bad digest refused'; fi
check $([ "$(ea_file_sha256 "$dir/Mapsim_Assistance_Bot.ex5")" = "$sha" ] && echo 0 || echo 1) 'failed verification preserves working file'
printf '12:00:00 ; CPU architecture does not allow Unrelated.ex5: AVX2 required\n' > "$FAKE_MQL5/Logs/$TODAY.log"
ea_load_fault
check $([ -z "$EA_FAULT_LINE" ] && echo 0 || echo 1) 'another Expert cannot trigger fallback'

printf -- '--- 7c. version identity and pinned catalog lookup\n'
UPDATE_CACHE_TTL=900
pinned_url() { printf 'https://raw.githubusercontent.com/%s/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/%s\n' "$REPO" "$1"; }
curl() {
  while [ "$#" -gt 0 ]; do
    if [ "$1" = '-o' ]; then shift; cp "$REAL" "$1"; return; fi
    shift
  done
  return 1
}
printf '%s v24.0.61\n' "$(date +%s)" > "$EA_CACHE_FILE"
check $([ "$(ea_latest_version)" = 'v24.0.48' ] && echo 0 || echo 1) 'old tag cache is migrated to actual code version'
check $([ "$(ea_release_field v24.0.48 3)" = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ] && echo 0 || echo 1) 'resolved commit is kept across command substitution'
check $([ "$(ea_release_field v24.0.48 4)" = "$(ea_file_sha256 "$REAL")" ] && echo 0 || echo 1) 'catalog digest is recorded'
curl() { return 1; }
check $([ -z "$(ea_latest_version --force)" ] && echo 0 || echo 1) 'offline lookup never returns a stale latest version'
AGENT_PY="$WORK/agent.py"
AGENT_BIN="$WORK/agent-bin"
printf 'AGENT_VERSION = "2.3.2"\n' > "$AGENT_PY"
check $([ "$(agent_installed_version)" = 2.3.2 ] && echo 0 || echo 1) 'Python-only version is visible'
printf '#!/bin/sh\nprintf "Mapsim License Agent 12.3.5\\n"\n' > "$AGENT_BIN"
chmod +x "$AGENT_BIN"
check $([ "$(agent_installed_version)" = 12.3.5 ] && echo 0 || echo 1) 'standalone version wins without truncating multi-digit major'
printf '#!/bin/sh\nexit 1\n' > "$AGENT_BIN"
check $([ -z "$(agent_installed_version)" ] && echo 0 || echo 1) 'failed binary probe never reports old Python version'

# ---------------------------------------------------------------- 8. the legacy package
printf -- '--- 8. a tag with no catalogue still installs\n'
LEG="$WORK/Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot"
mkdir -p "$LEG"
printf 'old\n' > "$LEG/Mapsim_Assistance_Bot.ex5"
printf 'new\n' > "$LEG/Mapsim_Assistance_Bot_AVX2.ex5"
got=$(ea_pick_expert "$WORK/Expert/Meta_trader_5" 2>/dev/null)
check $([ "$(basename "${got:-}")" = "Mapsim_Assistance_Bot.ex5" ] && echo 0 || echo 1) "the canonical file is preferred over a name-suffixed one"
check $([ "$(ea_pick_expert "$WORK/nonexistent" 2>/dev/null)" = "" ] && echo 0 || echo 1) "no .ex5 is reported as nothing, not as a guess"

# ---------------------------------------------------------------- 9. the account gate (B-130)
printf -- '--- 9. code 14 says which half of it happened\n'
GATE='agent_error_code account_gate_note'
for f in $GATE; do
  body=$(extract "$f")
  check $([ -n "$body" ] && echo 0 || echo 1) "$f is defined"
done
msg_problem() { printf 'problem: %s\n' "$*"; }
eval "$(for f in $GATE; do extract "$f"; printf '\n'; done)"

LOCAL_SAY='problem: activation stopped on this machine - nothing was sent to the licence server.'
SERVER_SAY='problem: the licence server refused this request - no lease was written on this machine.'
# The four tokens the Agent reaches before it ever opens a socket keep the local sentence...
for token in ACCOUNT_DECLINED ACCOUNT_INVALID TERMINAL_NOT_FOUND BAD_CONFIG; do
  AGENT_LAST_OUT="error=$token
message=the account shown is not the one this licence will trade on"
  got=$(account_gate_note 14 | head -n 1)
  check $([ "$got" = "$LOCAL_SAY" ] && echo 0 || echo 1) "code 14 after $token still says this machine stopped"
done
# ...and the ones that exist only because the server answered may not claim otherwise.
for token in HTTP_401 HTTP_422 HTTP_400 NO_LEASE LEASE_TOO_LARGE; do
  AGENT_LAST_OUT="error=$token
message=the licence server answered no"
  got=$(account_gate_note 14 | head -n 1)
  check $([ "$got" = "$SERVER_SAY" ] && echo 0 || echo 1) "code 14 after $token is not called a local stop"
done
AGENT_LAST_OUT='status=ACTIVE'
check $([ "$(account_gate_note 14 | head -n 1)" = "$SERVER_SAY" ] && echo 0 || echo 1) 'a code 14 that names no token never claims nothing was sent'
AGENT_LAST_OUT=''
check $([ "$(account_gate_note 14 | head -n 1)" = "$SERVER_SAY" ] && echo 0 || echo 1) 'an empty stream is never read as a local stop'
check $([ "$(agent_error_code 'error=no_lease')" = 'NO_LEASE' ] && echo 0 || echo 1) 'a lower case token is read as the code the Agent means'
check $([ "$(agent_error_code 'lease=1
error=OTHER')" = 'OTHER' ] && echo 0 || echo 1) 'the token is found after other fields'
check $([ "$(agent_error_code 'error=NO_LEASE
error=OTHER')" = 'NO_LEASE' ] && echo 0 || echo 1) 'the first token wins, the way the message reader works'
check $([ -z "$(agent_error_code 'status=ACTIVE')" ] && echo 0 || echo 1) 'a stream with no token reads as no token'
# The three neighbours of code 14 keep their own sentences.
for pair in '17|this licence has no trading account on record' '18|the account this licence is bound to' '19|two MetaTrader folders on this machine'; do
  code=${pair%%|*}
  half=${pair#*|}
  case "$(account_gate_note "$code" | head -n 1)" in
    *"$half"*) say_ok "code $code still opens with its own sentence" ;;
    *) say_fail "code $code no longer opens with its own sentence" ;;
  esac
done
check $([ "$(account_gate_note 16 >/dev/null; echo $?)" = 1 ] && echo 0 || echo 1) 'code 16 is left to the caller wording'

printf '\n'
if [ "$fails" -gt 0 ]; then
  printf 'harness failed: %s problem(s), %s skipped.\n' "$fails" "$skips"
  rm -rf "$WORK"
  exit 1
fi
printf 'harness ok: the shell menu reads the catalogue, picks per CPU and reads the terminal back (%s skipped).\n' "$skips"
rm -rf "$WORK"
exit 0
