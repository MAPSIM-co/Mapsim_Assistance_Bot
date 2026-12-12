#!/bin/sh
# Mapsim BOT control center - interactive management menu for macOS and Linux.
#
# This script is the single source of truth for installing, starting, stopping,
# servicing and removing the Mapsim Live Dashboard. The installer (install.sh)
# only downloads this file and runs it; the Mapsim_BOT command is a symlink to
# it.
#
# Usage:
#   Mapsim_BOT                open the interactive menu
#   Mapsim_BOT --bootstrap    non-interactive install (used by install.sh)
#   Mapsim_BOT --auto-update  unattended update pass (what the hourly timer runs)
#   Mapsim_BOT --update-now   update everything now, whatever the policy says
#   Mapsim_BOT --expert-build best   install the most capable build this CPU can run
#
set -u

REPO="MAPSIM-co/Mapsim_Assistance_Bot"
FALLBACK_VERSION="dashboard-v2.0.0"
# Bumped whenever this file changes in a way an installed copy must pick up.
# install.sh runs once and a dashboard update never touches this file, so the
# menu refreshes itself from GitHub (refresh_menu_self) instead of staying at
# whatever version happened to be downloaded that first time.
#
# This number must move whenever this file's behaviour does, or an installed copy
# on the same number never sees the fix: refresh_menu_self only replaces the file
# when the published value is greater. It is the one number the control centre
# uses: the Windows file carries the same value and both are bumped together, so
# a customer reads the same version on every platform.
#
# 1.7.1: the licence reaches the Agent on standard input instead of in its
# argument list, which is what the Windows menu has done all along. Nothing else
# in the file moves, because nothing else in the file was wrong.
# 1.7.4: menu box graphics, kept in lockstep with the Windows menu. The group
# heading ("Versions & updates") was one column short of its own frame, and the
# row renderer now clamps any over-wide value so the fixed 79-column box can
# never break on any machine or locale.
# 1.7.5: uninstall is now a submenu, matching the Windows menu. The old item 8
# could only wipe the whole install and never touched the Expert. It now removes
# each component separately (dashboard, Agent, Expert, menu) or all at once, and
# follows the same product standard: the analysis database and the licence are
# kept unless the customer chooses the clean uninstall, which writes a timestamped
# archive first. MetaTrader itself and the user's charts are never removed, and
# the Expert is only taken out with MT5 closed. (The snapshot / data source picker
# at option 12 already existed here; the Windows menu has now gained it too.)
# 1.7.6: the two menu files are one program on one counter, so this number moves
# with the Windows file. The fix is Windows-side - a clean uninstall now stops the
# Agent process and removes the folder that holds the running script, which POSIX
# has always been able to do inline. Nothing here changes behaviour.
# 1.7.7: the licence cycle no longer strands a machine (this platform too). Agent
# 2.3.5 deleted ~/.mapsim/device.json on uninstall, so re-activating the same serial
# on the same computer looked like a different device and the server refused it. The
# Agent fix keeps device_id; the menu here also preserves it across any licence
# removal, and a damaged/stale local licence file is now explained as a local refresh
# (item 7) rather than a server lock. This number moves with the Windows file.
# 1.7.9: the dashboard's answer is read with its reason, not only its verdict. Gate
# 2.2.0 returns one sentence per block code plus a technical line, so eight different
# problems stop sharing the words "This licence is locked". The same distinction is
# carried here: a rolled back clock is an operating-system setting, a revoked or
# suspended serial is support's to lift, and the next-step rows say which is which.
# 1.8.0: the licence screen now asks both halves of one licence. An installed
# dashboard judges the lease with the copy of the agent frozen inside its own build,
# so a build older than the licence files on the machine can refuse a licence the
# agent on that same machine calls ACTIVE. The control center is the part that
# updates itself, so it is the place that can still tell a customer which of the two
# programs to update - and that nothing on the licence server is locked.
MENU_VERSION=1.9.1
MENU_URL="https://raw.githubusercontent.com/$REPO/main/Dashboard_Release/mapsim-menu.sh"
APP_NAME="MapsimDashboard"
MENU_CMD="Mapsim_BOT"
CONFIG_DIR="$HOME/.config/mapsim-dashboard"
ENV_FILE="$CONFIG_DIR/mapsim-dashboard.env"
PID_FILE="$CONFIG_DIR/dashboard.pid"
PORT_FILE="$CONFIG_DIR/dashboard.port"
LOG_FILE="$CONFIG_DIR/dashboard.log"
# Logs are capped so a long-running dashboard never fills the disk: past this
# size only the newest lines are kept. 256 KB holds thousands of startup lines.
LOG_MAX_BYTES=262144
LOG_KEEP_LINES=200
VERSION_FILE="$CONFIG_DIR/dashboard.version"
UPDATE_POLICY_FILE="$CONFIG_DIR/update-policy"
UPDATE_CACHE_FILE="$CONFIG_DIR/update-cache"
UPDATE_LOG_FILE="$CONFIG_DIR/update.log"
UPDATE_TIMER_NAME="mapsim-dashboard-update"
UPDATE_CACHE_TTL=900
UPDATE_HTTP_TIMEOUT=6
UPDATE_INSTALLED=""
UPDATE_LATEST=""
UPDATE_AVAILABLE=0
# The published menu counter, captured while the self-refresh downloads the new
# file anyway. The Versions block needs it to tell the customer that a newer
# control center exists even in the session that does not run it yet.
MENU_REMOTE_VERSION=""
# The Expert's published version is asked for with the same rule as the
# dashboard's: cached for UPDATE_CACHE_TTL so repainting the menu costs nothing,
# and a stale cache still beats showing nothing when GitHub is unreachable.
EA_CACHE_FILE="$CONFIG_DIR/ea-cache"
WRAPPER="$HOME/.local/bin/mapsim-dashboard"
LICENSE_DIR="$HOME/.mapsim"
LICENSE_FILE="$LICENSE_DIR/dashboard.license"
LICENSE_AUTH_FILE="$LICENSE_DIR/dashboard.auth"
# The key a remote visitor types once. The dashboard binary reads this file
# itself (--access-key and MAPSIM_DASHBOARD_ACCESS_KEY win over it), so the menu
# only has to create it before a non-loopback bind is started.
ACCESS_KEY_FILE="$LICENSE_DIR/dashboard.access"
ACCESS_KEY_QUERY="k"
# The Expert's own licence (serial based). The Agent keeps its lease in the same
# ~/.mapsim folder, so one directory holds everything the customer was given.
AGENT_DIR="$HOME/.local/share/MapsimBOT/agent"
AGENT_PY="$AGENT_DIR/mapsim_license_agent.py"
AGENT_BIN="$AGENT_DIR/dist/mapsim-license-agent"
AGENT_URL="https://raw.githubusercontent.com/$REPO/main/Agent/mapsim_license_agent.py"

# raw.githubusercontent.com can hand back the file from before the newest push
# for a few minutes, and a query string does not help: the edge ignores it for
# this host. A file addressed by commit is immutable, so the newest commit is
# asked for first - that API endpoint answers with the bare sha when it is asked
# that way - and the download is pinned to it. Without an answer the plain main
# URL is used, which is what this file always did.
pinned_url() {
  local path plain sha
  path=$1
  plain="https://raw.githubusercontent.com/$REPO/main/$path"
  sha=$(curl -fsSL --max-time 10 -H 'User-Agent: Mapsim-BOT' \
    -H 'Accept: application/vnd.github.sha' \
    "https://api.github.com/repos/$REPO/commits/main" 2>/dev/null | tr -d ' \r\n')
  if [ ${#sha} -eq 40 ]; then
    case "$sha" in
      *[!0-9a-f]*) : ;;
      *)
        printf 'https://raw.githubusercontent.com/%s/%s/%s' "$REPO" "$sha" "$path"
        return 0 ;;
    esac
  fi
  printf '%s' "$plain"
}
AGENT_LEASE="$LICENSE_DIR/lease.json"
# One MQL5 folder per line: what the Expert receives the lease in.
AGENT_TERMINALS="$LICENSE_DIR/ea_mql5.txt"
AGENT_TIMER="mapsim-license-agent"
AGENT_LABEL="com.mapsim.license"
AGENT_SUMMARY=""
SERVICE_NAME="mapsim-dashboard.service"
LABEL="com.mapsim.dashboard"

OS=$(uname -s)
ARCH=$(uname -m)

case "$OS" in
  Darwin)
    APP_ROOT="$HOME/Applications/MapsimDashboard.app"
    BINARY="$APP_ROOT/Contents/MacOS/MapsimDashboard"
    ;;
  Linux)
    APP_ROOT="$HOME/.local/share/MapsimDashboard"
    BINARY="$APP_ROOT/MapsimDashboard"
    ;;
  *)
    echo "error: unsupported operating system: $OS (on Windows run install.ps1 instead)" >&2
    exit 1
    ;;
esac

# Kept outside APP_ROOT: an update replaces APP_ROOT wholesale, and a menu that
# lived inside it would be deleted mid-update along with the running script.
MENU_DEST="$HOME/.local/share/MapsimBOT/mapsim-menu.sh"
LEGACY_MENU_DEST="$HOME/.local/share/MapsimDashboard/mapsim-menu.sh"

# ---------------------------------------------------------------- utilities

need() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "error: '$1' is required but was not found." >&2
    exit 1
  fi
}

# ---------------------------------------------------------------- ui (colors, boxes, title)

ESC=$(printf '\033')
RED="$ESC[0;31m"
GREEN="$ESC[0;32m"
YELLOW="$ESC[1;33m"
BLUE="$ESC[0;34m"
CYAN="$ESC[0;36m"
MAGENTA="$ESC[0;35m"
WHITE="$ESC[1;37m"
NC="$ESC[0m"

# Brand accent, sampled from the owner's mapsim-logo.jpeg: magenta #F213EF into
# purple #8311EC - the same two colours as the Windows menu, the dashboard and
# the customer site, so one product reads the same on every platform.
BRAND_A="$ESC[38;2;242;19;239m"
BRAND_B="$ESC[38;2;131;17;236m"
BRAND_DIM="$ESC[38;2;96;44;150m"

# The owner's rule: no problem is ever bare text. Every error prints the Mapsim
# network emblem and a brand rule above the message; the message itself is not
# rewritten. A terminal cannot animate, so the banner is static here exactly as
# it is in the Windows console (the Windows window host adds the moving sheen).
mapsim_error_banner() {
  printf '%b\n' "  ${BRAND_A}●${BRAND_B}─${BRAND_A}●${BRAND_B}─${BRAND_A}●${NC} ${BRAND_A}MAPSIM${NC} ${BRAND_DIM}$(hline 64)${NC}"
}

msg_ok()   { printf '%b\n' "${GREEN}✓ $*${NC}"; }
msg_info() { printf '%b\n' "${BLUE}ℹ $*${NC}"; }
msg_warn() { printf '%b\n' "${YELLOW}⚠ $*${NC}"; }
msg_err()  { mapsim_error_banner; printf '%b\n' "${RED}✗ $*${NC}"; }
# A warning that reports a real problem - not an informational notice - gets the
# same branded frame, in amber.
msg_problem() { mapsim_error_banner; printf '%b\n' "${YELLOW}⚠ $*${NC}"; }

disk_summary() {
  df -h "$HOME" 2>/dev/null | awk 'NR==2 {print $4 " free of " $2 " (" $5 " used)"}'
}

disk_usage_pct() {
  df -Pk "$HOME" 2>/dev/null | awk 'NR==2 {gsub("%", "", $5); print $5}'
}

hline() {
  n=$1
  out=''
  while [ "$n" -gt 0 ]; do out="${out}─"; n=$((n - 1)); done
  printf '%s' "$out"
}

ui_top()    { printf '%s┌%s┐%s\n' "$CYAN" "$(hline 79)" "$NC"; }
ui_sep()    { printf '%s├%s┤%s\n' "$CYAN" "$(hline 79)" "$NC"; }
ui_bottom() { printf '%s└%s┘%s\n' "$CYAN" "$(hline 79)" "$NC"; }

# ui_row LABEL PLAIN [COLORED]  -> one boxed row; PLAIN is the color-stripped
# text used only to compute padding so the right border stays aligned.
ui_row() {
  label=$1
  plain=$2
  colored=${3:-"$2"}
  # The frame is fixed at 79 columns. A value wider than the cell would push the
  # right border off the line and break the box, so the renderer clamps the
  # colour-stripped text to the real width; colour is dropped only when a value
  # actually overflows. Keeps the menu aligned on every machine and locale.
  lab=${#label}
  [ "$lab" -lt 10 ] && lab=10
  max=$((77 - lab - 2))
  if [ ${#plain} -gt "$max" ]; then
    if [ "$max" -gt 3 ]; then
      plain=$(printf '%s' "$plain" | cut -c1-$((max - 3)))
      plain="${plain}..."
    elif [ "$max" -gt 0 ]; then
      plain=$(printf '%s' "$plain" | cut -c1-$max)
    else
      plain=''
    fi
    colored="$plain"
  fi
  body=$(printf '%-10s: %s' "$label" "$colored")
  plainbody=$(printf '%-10s: %s' "$label" "$plain")
  pad=$((79 - 2 - ${#plainbody}))
  [ "$pad" -lt 0 ] && pad=0
  printf '%s│%s  %s%*s%s│%s\n' "$CYAN" "$NC" "$body" "$pad" '' "$CYAN" "$NC"
}

ui_item() {
  num=$1
  text=$2
  printf '%s│%s   %s%2s%s - %s%-71s%s%s│%s\n' "$CYAN" "$NC" "$MAGENTA" "$num" "$NC" "$WHITE" "$text" "$NC" "$CYAN" "$NC"
}

# A verdict is a coloured tag and never plain prose: the Windows menu prints the
# same three words, so a screenshot of either menu reads the same way.
tag_text() {
  case "$1" in
    OK)   printf '[ OK ]' ;;
    WARN) printf '[WARN]' ;;
    FAIL) printf '[FAIL]' ;;
    *)    printf '[INFO]' ;;
  esac
}

tag_color() {
  case "$1" in
    OK)   printf '%s' "$GREEN" ;;
    WARN) printf '%s' "$YELLOW" ;;
    FAIL) printf '%s' "$RED" ;;
    *)    printf '%s' "$CYAN" ;;
  esac
}

# ui_status LABEL KIND TEXT - a row whose value is a verdict.
ui_status() {
  tag=$(tag_text "$2")
  col=$(tag_color "$2")
  ui_row "$1" "$tag $3" "$col$tag $3$NC"
}

# A group title inside the box, so twelve numbered lines are three blocks and
# not one wall.
ui_head() {
  # Two leading spaces + title + pad to the 79-column border. It was "79 - 3",
  # which left the title one column short of the separators around it.
  pad=$((79 - 2 - ${#1}))
  [ "$pad" -lt 0 ] && pad=0
  printf '%s│%s  %s%s%*s%s│%s\n' "$CYAN" "$NC" "$YELLOW" "$1" "$pad" '' "$NC" "$CYAN" "$NC"
}

# The one place a customer can read which menu he is running. The self-update
# gate compares numbers and replaces the file silently, so without this line
# "is my menu current?" can only be answered by opening the script - and every
# support call about a missing fix starts with that question.
menu_platform_label() {
  case "$OS" in
    Darwin) printf 'macOS' ;;
    Linux)  printf 'Linux' ;;
    *)      printf '%s' "$OS" ;;
  esac
}

show_version_line() {
  _sv_agent=$(agent_installed_version 2>/dev/null || true)
  if [ -z "$_sv_agent" ]; then
    if [ -f "$AGENT_BIN" ] || [ -f "$AGENT_PY" ]; then _sv_agent=unknown; else _sv_agent='not installed'; fi
  fi
  printf '  %sMAPSIM control center%s  %smenu %s%s  %s·%s  %s%s %s%s' \
    "$BRAND_A" "$NC" "$WHITE" "$MENU_VERSION" "$NC" \
    "$BRAND_DIM" "$NC" "$CYAN" "$(menu_platform_label)" "$ARCH" "$NC"
  if [ -n "$_sv_agent" ]; then
    printf '  %s·%s  %slicence agent %s%s' "$BRAND_DIM" "$NC" "$GREEN" "$_sv_agent" "$NC"
  fi
  printf '\n'
}

show_title() {
  printf '\n%b\n' "${MAGENTA}    ██   ██  █████  ██████   ██████ ███████ ██   ██   █████   █████  ███████${NC}"
  printf '%b\n'   "${MAGENTA}    ███ ███ ██   ██ ██   ██ ██      ██      ███ ███  ██   ██ ██   ██   ███  ${NC}"
  printf '%b\n'   "${MAGENTA}    ██ █ ██ ███████ ██████   █████  ███████ ██ █ ██  ██████  ██   ██   ███  ${NC}"
  printf '%b\n'   "${MAGENTA}    ██   ██ ██   ██ ██           ██ ██      ██   ██  ██   ██ ██   ██   ███  ${NC}"
  printf '%b\n'   "${MAGENTA}    ██   ██ ██   ██ ██      ██████  ███████ ██   ██  ██████   █████    ███  ${NC}"
  show_version_line
}

is_installed() { [ -x "$BINARY" ]; }

# Since dashboard 2.2.0 a bind other than 127.0.0.1 is refused unless an access
# key of at least 12 characters exists, and the binary looks for that key here.
# Nothing used to create it, so choosing "internet" put the dashboard into a
# restart loop with "Access: 0.0.0.0 needs an access key" and the customer lost
# the dashboard entirely. The key is generated once, readable only by its owner,
# and never printed by itself - only inside the ready link.
stored_access_key() {
  [ -s "$ACCESS_KEY_FILE" ] || return 0
  head -n 1 "$ACCESS_KEY_FILE" 2>/dev/null | tr -d ' \r\n'
}

# ensure_access_key <bind>
ensure_access_key() {
  case "$1" in
    127.0.0.1|localhost|::1|"") return 0 ;;
  esac
  [ -n "$(stored_access_key)" ] && return 0
  mkdir -p "$LICENSE_DIR" 2>/dev/null || return 1
  chmod 700 "$LICENSE_DIR" 2>/dev/null || true
  key=""
  if command -v openssl >/dev/null 2>&1; then
    key=$(openssl rand -hex 16 2>/dev/null || true)
  fi
  if [ -z "$key" ]; then
    key=$(od -An -tx1 -N16 /dev/urandom 2>/dev/null | tr -d ' \n' || true)
  fi
  if [ -z "$key" ]; then
    key=$(date +%s)$$$RANDOM$RANDOM
  fi
  [ -z "$key" ] && return 1
  ( umask 077; printf '%s\n' "$key" > "$ACCESS_KEY_FILE" ) || return 1
  chmod 600 "$ACCESS_KEY_FILE" 2>/dev/null || true
  return 0
}

# The dashboard login comes from the Expert's lease (menu 13 syncs it); the
# remote visitor never sees a username, only the access key above.

# HTTP status of the dashboard on a port: prints 000 when nothing answers.
http_code() {
  curl -s -m 2 -o /dev/null -w '%{http_code}' "http://127.0.0.1:$1/healthz" 2>/dev/null || echo 000
}

# Run the dashboard binary for a short check without ever blocking the menu.
# When no license file is readable the binary asks on stdin for one; with stdin
# closed it fails fast, and the watchdog stops a build that ignores the flag.
binary_check() {
  _bc_wait=$1
  shift
  "$BINARY" "$@" </dev/null >/dev/null 2>&1 &
  _bc_pid=$!
  _bc_n=0
  _bc_limit=$((_bc_wait * 4))
  while [ "$_bc_n" -lt "$_bc_limit" ]; do
    if ! kill -0 "$_bc_pid" 2>/dev/null; then
      wait "$_bc_pid" 2>/dev/null || true
      return 0
    fi
    sleep 0.25
    _bc_n=$((_bc_n + 1))
  done
  kill -TERM "$_bc_pid" 2>/dev/null || true
  if command -v pkill >/dev/null 2>&1; then
    pkill -TERM -P "$_bc_pid" 2>/dev/null || true
  fi
  sleep 0.5
  if command -v pkill >/dev/null 2>&1; then
    pkill -KILL -P "$_bc_pid" 2>/dev/null || true
  fi
  kill -KILL "$_bc_pid" 2>/dev/null || true
  wait "$_bc_pid" 2>/dev/null || true
  return 124
}

# True when a port has a listener (anything at all).
port_listening() {
  if command -v ss >/dev/null 2>&1; then
    ss -ltn 2>/dev/null | grep -q ":$1 "
  elif command -v netstat >/dev/null 2>&1; then
    netstat -ltn 2>/dev/null | grep -qE "\.$1[[:space:]]"
  elif command -v lsof >/dev/null 2>&1; then
    lsof -iTCP:"$1" -sTCP:LISTEN >/dev/null 2>&1
  else
    [ "$(http_code "$1")" != "000" ]
  fi
}

# True when OUR dashboard answers on the port (200 local, 401 public).
dashboard_up() {
  code=$(http_code "$1")
  [ "$code" = "200" ] || [ "$code" = "401" ]
}

# True when the process is still running. A process started by this menu is
# our child, so after it exits it stays a zombie until the shell reaps it and
# "kill -0" keeps answering yes; the stat check avoids a pointless 10s wait.
process_alive() {
  [ -n "$1" ] || return 1
  st=$(ps -o stat= -p "$1" 2>/dev/null | tr -d ' ')
  case "$st" in
    ''|*Z*) return 1 ;;
  esac
  return 0
}

# PID of our dashboard process, or empty.
dashboard_pid() {
  if [ -f "$PID_FILE" ]; then
    pid=$(cat "$PID_FILE" 2>/dev/null || true)
    if process_alive "$pid"; then
      echo "$pid"
      return
    fi
  fi
  pgrep -f "$BINARY" 2>/dev/null | head -n 1 || true
}

# Every process of our dashboard: the pid file first, then anything running the
# installed binary. PyInstaller --onefile runs a bootloader parent plus a child,
# so stopping a single pid can leave an orphan holding the port.
dashboard_pids() {
  seen=""
  if [ -f "$PID_FILE" ]; then
    p=$(cat "$PID_FILE" 2>/dev/null || true)
    case "$p" in
      ''|*[!0-9]*) : ;;
      *)
        if process_alive "$p"; then
          seen="$p"
          printf '%s\n' "$p"
        fi
        ;;
    esac
  fi
  for p in $(pgrep -f "$BINARY" 2>/dev/null || true); do
    [ "$p" = "$$" ] && continue
    case " $seen " in *" $p "*) continue ;; esac
    process_alive "$p" || continue
    seen="$seen $p"
    printf '%s\n' "$p"
  done
}

# Log that the packaged app writes itself when it runs without a console
# (macOS .app double-click / Windows). The menu log is separate.
app_log_file() {
  case "$OS" in
    Darwin) printf '%s\n' "$HOME/Library/Application Support/MapsimDashboard/dashboard.log" ;;
    *) printf '%s\n' "$HOME/.local/share/MapsimDashboard/dashboard.log" ;;
  esac
}

# Keep logs useful but small: past LOG_MAX_BYTES only the last lines survive.
trim_log() {
  f=$1
  [ -f "$f" ] || return 0
  bytes=$(wc -c <"$f" 2>/dev/null | tr -d ' ')
  case "$bytes" in ''|*[!0-9]*) return 0 ;; esac
  if [ "$bytes" -gt "$LOG_MAX_BYTES" ]; then
    tail -n "$LOG_KEEP_LINES" "$f" > "$f.mapsim-tmp" 2>/dev/null && mv "$f.mapsim-tmp" "$f"
  fi
  return 0
}

trim_logs() {
  trim_log "$LOG_FILE"
  trim_log "$LOG_FILE.err"
  trim_log "$(app_log_file)"
}

# wait_dashboard <port> [seconds] - wait until our dashboard answers.
wait_dashboard() {
  wport=$1
  wleft=${2:-20}
  wi=0
  while [ "$wi" -lt "$wleft" ]; do
    if dashboard_up "$wport"; then return 0; fi
    wi=$((wi + 1))
    sleep 1
  done
  return 1
}

current_bind() {
  [ -f "$ENV_FILE" ] && grep -E '^MAPSIM_DASHBOARD_BIND=' "$ENV_FILE" | tail -n 1 | cut -d= -f2 || true
}

current_port() {
  if [ -f "$PORT_FILE" ]; then
    p=$(tail -n 1 "$PORT_FILE")
    case "$p" in
      ''|*[!0-9]*) : ;;
      *) echo "$p"; return ;;
    esac
  fi
  echo "8765"
}

# Address of this machine that a browser on another device can reach.
host_ip() {
  case "$OS" in
    Darwin)
      for i in en0 en1 en2; do
        ip=$(ipconfig getifaddr "$i" 2>/dev/null || true)
        [ -n "$ip" ] && { printf '%s\n' "$ip"; return; }
      done
      ;;
    *)
      ips=$(hostname -I 2>/dev/null | tr ' ' '\n' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | grep -v '^127\.' || true)
      # Prefer a public address over docker/private interfaces.
      ip=$(printf '%s\n' "$ips" | grep -vE '^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)' | head -n 1 || true)
      [ -z "$ip" ] && ip=$(printf '%s\n' "$ips" | head -n 1 || true)
      if [ -z "$ip" ]; then
        ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i = 1; i <= NF; i++) if ($i == "src") { print $(i + 1); exit }}')
      fi
      [ -n "$ip" ] && printf '%s\n' "$ip"
      ;;
  esac
}

# URL to open in a browser for the current bind/port.
# A non-loopback bind answers only with the access key, so the ready link is the
# one that works: without "?k=<key>" a remote visitor gets the access page and
# has to be told a value he cannot read by himself.
access_url() {
  port=$(current_port)
  if [ "$(current_bind)" = "0.0.0.0" ]; then
    ip=$(host_ip)
    [ -z "$ip" ] && ip="<this-pc-ip>"
    key=$(stored_access_key)
    if [ -n "$key" ]; then
      printf 'http://%s:%s/?%s=%s\n' "$ip" "$port" "$ACCESS_KEY_QUERY" "$key"
    else
      printf 'http://%s:%s/\n' "$ip" "$port"
    fi
  else
    printf 'http://127.0.0.1:%s/\n' "$port"
  fi
}

current_snapshot() {
  v=$([ -f "$ENV_FILE" ] && grep -E '^MAPSIM_SNAPSHOT=' "$ENV_FILE" | tail -n 1 | cut -d= -f2- || true)
  case "$v" in
    \'*\') v=${v#\'}; v=${v%\'} ;;
  esac
  printf '%s\n' "$v"
}

# Wine prefixes where MetaTrader 5 can live, one per line.
mt5_bases() {
  case "$OS" in
    Darwin)
      [ -d "$HOME/Library/Application Support/net.metaquotes.wine.metatrader5/drive_c" ] \
        && echo "$HOME/Library/Application Support/net.metaquotes.wine.metatrader5/drive_c"
      ;;
    Linux)
      [ -d "$HOME/.wine/drive_c" ] && echo "$HOME/.wine/drive_c"
      [ -d "$HOME/.var/app/net.metaquotes.wine.metatrader5/drive_c" ] && echo "$HOME/.var/app/net.metaquotes.wine.metatrader5/drive_c"
      for d in "$HOME"/*/drive_c; do
        [ -d "$d" ] && echo "$d"
      done
      ;;
  esac
}

# Newest MapsimLive/snapshot.json across the detected MT5 data folders.
# A stored MAPSIM_SNAPSHOT value wins while the file it points at still exists.
find_snapshot() {
  stored=$(current_snapshot)
  if [ -n "$stored" ] && [ -f "$stored" ]; then
    echo "$stored"
    return
  fi
  list=$(ea_find_mql5 2>/dev/null)
  [ -z "$list" ] && return
  best=""
  best_t=-1
  old_ifs=$IFS
  IFS='
'
  for d in $list; do
    cand="$d/Files/MapsimLive/snapshot.json"
    if [ -f "$cand" ]; then
      t=$(stat -c %Y "$cand" 2>/dev/null || stat -f %m "$cand" 2>/dev/null || echo 0)
      case "$t" in ''|*[!0-9]*) t=0 ;; esac
      if [ "$t" -gt "$best_t" ]; then
        best="$cand"
        best_t=$t
      fi
    fi
  done
  IFS=$old_ifs
  [ -n "$best" ] && echo "$best"
}

file_age() {
  t=$(stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || echo 0)
  case "$t" in ''|*[!0-9]*) t=0 ;; esac
  [ "$t" -le 0 ] && { echo "unknown age"; return; }
  now=$(date +%s)
  d=$((now - t))
  [ "$d" -lt 0 ] && d=0
  if [ "$d" -lt 90 ]; then
    echo "${d}s ago"
  elif [ "$d" -lt 5400 ]; then
    echo "$((d / 60))m ago"
  else
    echo "$((d / 3600))h ago"
  fi
}

# Pick the Wine prefix that holds a Windows path.
# $1 = optional path relative to drive_c; used to choose between prefixes.
pick_wine_prefix() {
  rel=${1:-}
  list=$(mt5_bases 2>/dev/null | sed 's#/drive_c/*$##' || true)
  if [ -n "$rel" ] && [ -n "$list" ]; then
    matches=""
    old_ifs=$IFS
    IFS='
'
    for d in $list; do
      if [ -e "$d/drive_c/$rel" ]; then
        matches="${matches}${d}
"
      fi
    done
    IFS=$old_ifs
    if [ -n "$matches" ]; then
      list=$(printf '%s' "$matches")
    fi
  fi
  count=$(printf '%s\n' "$list" | grep -c .)
  if [ "$count" -eq 1 ]; then
    printf '%s\n' "$list"
    return 0
  fi
  if [ "$count" -gt 1 ]; then
    msg_info "Wine prefixes found:" >&2
    i=1
    old_ifs=$IFS
    IFS='
'
    for d in $list; do
      printf '  %s) %s\n' "$i" "$d" >&2
      i=$((i + 1))
    done
    IFS=$old_ifs
    printf 'choose 1-%s (0 = back): ' "$count" >&2
    IFS= read -r pick || return 1
    if wants_back "$pick"; then
      return 1
    fi
    i=1
    old_ifs=$IFS
    IFS='
'
    for d in $list; do
      if [ "$i" = "$pick" ]; then
        IFS=$old_ifs
        printf '%s\n' "$d"
        return 0
      fi
      i=$((i + 1))
    done
    IFS=$old_ifs
    echo "error: invalid choice." >&2
    return 1
  fi
  printf 'Wine prefix folder that contains drive_c, e.g. ~/mt5 (0 = back): ' >&2
  IFS= read -r dir || return 1
  dir=$(printf '%s' "$dir" | sed "s/^'//; s/'$//")
  if wants_back "$dir"; then
    return 1
  fi
  if [ ! -d "$dir/drive_c" ]; then
    echo "error: no drive_c inside: $dir" >&2
    return 1
  fi
  printf '%s\n' "$dir"
}

# Turn what the user typed into the snapshot.json path. Accepts the file
# itself, an MT5 folder (native or Windows style like C:\Program Files\MetaTrader 5),
# an MQL5 folder, a drive_c folder or a whole Wine prefix.
resolve_snapshot_input() {
  raw=$1
  raw=$(printf '%s' "$raw" | sed "s/^[[:space:]]*//; s/[[:space:]]*$//; s/^'//; s/'$//; s/^\"//; s/\"$//")
  [ -z "$raw" ] && return 1
  case "$raw" in
    [A-Za-z]:[\\/]*|[A-Za-z]:)
      drive=$(printf '%s' "$raw" | cut -c1 | tr 'A-Z' 'a-z')
      rest=$(printf '%s' "$raw" | cut -c3- | sed 's#\\#/#g; s#^/##')
      prefix=$(pick_wine_prefix "$rest") || return 1
      base="$prefix/drive_$drive"
      [ -n "$rest" ] && base="$base/$rest"
      ;;
    *)
      base=$raw
      ;;
  esac
  base=$(printf '%s' "$base" | sed 's#/*$##')
  if [ -f "$base" ]; then
    printf '%s\n' "$base"
    return 0
  fi
  if [ -d "$base" ]; then
    found=$(find "$base" -maxdepth 9 -type f -path '*/MapsimLive/snapshot.json' 2>/dev/null | head -n 1)
    if [ -n "$found" ]; then
      printf '%s\n' "$found"
      return 0
    fi
    case "$base" in
      */MQL5)
        cand="$base/Files/MapsimLive/snapshot.json"
        ;;
      *)
        if [ -d "$base/MQL5" ]; then
          cand="$base/MQL5/Files/MapsimLive/snapshot.json"
        elif [ -d "$base/drive_c" ]; then
          cand="$base/drive_c/Program Files/MetaTrader 5/MQL5/Files/MapsimLive/snapshot.json"
        else
          cand="$base/MQL5/Files/MapsimLive/snapshot.json"
        fi
        ;;
    esac
    printf '%s\n' "$cand"
    return 0
  fi
  printf '%s\n' "$base"
  return 0
}

# Prompts go to stderr so callers can capture the answer with $(ask ...).
ask() {
  printf '%s' "$1 " >&2
  if ! IFS= read -r ans; then
    exit 0
  fi
  echo "$ans"
}

# ---------------------------------------------------------------- env/wrapper

# write_env_file <bind> [snapshot]
# snapshot omitted -> keep the stored path or auto-detect it; "" -> no path.
write_env_file() {
  bind="$1"
  # A non-loopback bind cannot start without the key, so it is created here -
  # the one place every path to "internet access" passes through.
  ensure_access_key "$bind" || true
  snap=${2-__auto__}
  if [ "$snap" = "__auto__" ]; then
    snap=$(current_snapshot)
    if [ -z "$snap" ] || [ ! -f "$snap" ]; then
      snap=$(find_snapshot)
    fi
  fi
  mkdir -p "$CONFIG_DIR"
  chmod 700 "$CONFIG_DIR"
  {
    echo "MAPSIM_DASHBOARD_BIND=$bind"
    if [ -n "$snap" ]; then
      # quoted: MT5 paths contain spaces, and the launcher sources this file
      echo "MAPSIM_SNAPSHOT='$snap'"
    fi
  } > "$ENV_FILE"
  chmod 600 "$ENV_FILE"
}

# ---------------------------------------------------------------- license

license_saved() {
  [ -s "$LICENSE_FILE" ] && [ -s "$LICENSE_AUTH_FILE" ]
}

# 0600 temp file for one license check; prints its path.
license_tmp() {
  f=$(mktemp "${TMPDIR:-/tmp}/mapsim-license.XXXXXX") || return 1
  chmod 600 "$f" 2>/dev/null || true
  printf '%s\n' "$f"
}

# The check result goes to a file, not stdout: windowed builds (Windows) have
# no console, so the menu could never read a printed answer there.
# license_run <license-file> <auth-file> <out-file>
license_run() {
  snap=$(current_snapshot)
  [ -z "$snap" ] && snap=$(find_snapshot)
  if [ -n "$snap" ] && [ -f "$snap" ]; then
    binary_check 20 --license-check --license-file "$1" --auth-file "$2" \
      --file "$snap" --no-browser --license-out "$3"
  else
    binary_check 20 --license-check --license-file "$1" --auth-file "$2" \
      --no-browser --license-out "$3"
  fi
  return 0
}

# The installed build must know --license-check (older builds do not).
license_supported() {
  [ -x "$BINARY" ] || return 1
  out=$(license_tmp) || return 1
  binary_check 20 --license-check --license-file "/nonexistent/mapsim.license" \
    --auth-file "/nonexistent/mapsim.auth" --no-browser --license-out "$out" || true
  found=0
  grep -q '^status=' "$out" 2>/dev/null && found=1
  rm -f "$out"
  [ "$found" -eq 1 ]
}

license_check_saved() {
  out=$(license_tmp) || return 1
  license_run "$LICENSE_FILE" "$LICENSE_AUTH_FILE" "$out"
  cat "$out" 2>/dev/null
  rm -f "$out"
  return 0
}

# Validate values before they are written anywhere; the password only touches
# a 0600 temp file, never the process list.
# license_check_values <license> <username> <password>
license_check_values() {
  lic=$(license_tmp) || return 1
  auth=$(license_tmp) || { rm -f "$lic"; return 1; }
  out=$(license_tmp) || { rm -f "$lic" "$auth"; return 1; }
  printf '%s\n' "$1" > "$lic"
  printf '%s\n%s\n' "$2" "$3" > "$auth"
  license_run "$lic" "$auth" "$out"
  cat "$out" 2>/dev/null
  rm -f "$lic" "$auth" "$out"
  return 0
}

license_field() {
  printf '%s\n' "$1" | grep "^$2=" | head -n 1 | cut -d= -f2-
}

license_save() {
  mkdir -p "$LICENSE_DIR"
  chmod 700 "$LICENSE_DIR"
  printf '%s\n' "$1" > "$LICENSE_FILE"
  chmod 600 "$LICENSE_FILE"
  printf '%s\n%s\n' "$2" "$3" > "$LICENSE_AUTH_FILE"
  chmod 600 "$LICENSE_AUTH_FILE"
}

license_show_result() {
  # $1 = raw --license-check output
  status=$(license_field "$1" status)
  msg=$(license_field "$1" message)
  user=$(license_field "$1" user)
  account=$(license_field "$1" account)
  expiry=$(license_field "$1" expiry)
  days=$(license_field "$1" days_left)
  warning=$(license_field "$1" warning)
  detail=$(license_field "$1" detail)
  technical=$(license_field "$1" technical)
  [ -n "$user" ] && echo "  user    : $user"
  [ -n "$account" ] && echo "  account : $account"
  [ -n "$expiry" ] && echo "  expires : $expiry ($days day(s) left)"
  [ -n "$msg" ] && echo "  status  : $status - $msg"
  # The reason and the code are what support asks for; before gate 2.2.0 the
  # build only had one sentence for every block, so printing them was pointless.
  [ -n "$detail" ] && echo "  why     : $detail"
  [ -n "$technical" ] && echo "  code    : $technical"
  [ -n "$warning" ] && echo "  warning : $warning"
  return 0
}

# Interactive gate for anything that starts the dashboard. Rebuilds the login
# from the Expert licence when there is none, and refuses when it is invalid.
license_prepare() {
  if ! license_supported; then
    echo "the installed dashboard build does not support the license yet."
    echo "update it from menu 4 (Install / update dashboard), then try again."
    return 1
  fi
  if ! license_saved; then
    echo "the dashboard runs on your Expert licence - preparing the login ..."
    if ! dashboard_login_sync; then
      echo "the Expert licence is not active on this machine yet."
      echo "activate your serial in the License menu (item 4), then start the dashboard again."
      return 1
    fi
  fi
  out=$(license_check_saved)
  if [ "$(license_field "$out" status)" != "ACTIVE" ]; then
    echo "the license check failed:"
    license_show_result "$out"
    echo "the dashboard was not started. Rebuild the login from the License menu (item 1)."
    return 1
  fi
  warning=$(license_field "$out" warning)
  if [ -n "$warning" ]; then
    echo "warning: $warning"
  fi
  return 0
}

# Non-interactive variant used by start_dashboard itself. A stale login
# (renewed licence, another account) is rebuilt once and retried.
license_ready() {
  license_supported || return 1
  if ! license_saved; then
    dashboard_login_sync quiet || return 1
  fi
  out=$(license_check_saved)
  [ "$(license_field "$out" status)" = "ACTIVE" ] && return 0
  dashboard_login_sync quiet || return 1
  out=$(license_check_saved)
  [ "$(license_field "$out" status)" = "ACTIVE" ]
}

menu_license_enter() {
  if ! license_supported; then
    echo "the installed dashboard build does not support the license yet."
    echo "update it from menu 4 (Install / update dashboard), then try again."
    return 1
  fi
  printf 'paste your license (0 = back): ' >&2
  IFS= read -r lic || return 1
  if wants_back "$lic"; then
    echo "back."
    return 1
  fi
  if [ -z "$lic" ]; then
    echo "no license entered."
    return 1
  fi
  printf 'license username (0 = back): ' >&2
  IFS= read -r user || return 1
  if wants_back "$user"; then
    echo "back."
    return 1
  fi
  printf 'license password (0 = back): ' >&2
  stty -echo 2>/dev/null || true
  IFS= read -r pass || pass=""
  stty echo 2>/dev/null || true
  echo "" >&2
  if wants_back "$pass"; then
    echo "back."
    return 1
  fi
  if [ -z "$user" ] || [ -z "$pass" ]; then
    echo "the username and password must not be empty."
    return 1
  fi
  out=$(license_check_values "$lic" "$user" "$pass")
  if [ "$(license_field "$out" status)" != "ACTIVE" ]; then
    echo "this license was rejected:"
    license_show_result "$out"
    echo "nothing was saved."
    return 1
  fi
  license_save "$lic" "$user" "$pass"
  echo "license saved:"
  license_show_result "$out"
  days=$(license_field "$out" days_left)
  case "$days" in
    ''|*[!0-9]*) ;;
    *)
      if [ "$days" -le 7 ]; then
        echo "warning: this license expires in $days day(s) - renew it soon."
      fi
      ;;
  esac
  return 0
}

menu_license_status() {
  if ! license_supported; then
    echo "the installed dashboard build does not support the license yet."
    echo "update it from menu 4 (Install / update dashboard)."
    return
  fi
  if ! license_saved; then
    echo "dashboard login : not prepared - item 1 builds it from your Expert licence"
    return
  fi
  echo "dashboard login files:"
  echo "  $LICENSE_FILE"
  echo "  $LICENSE_AUTH_FILE"
  out=$(license_check_saved)
  license_show_result "$out"
  if [ "$(license_field "$out" status)" = "ACTIVE" ]; then
    echo "dashboard login : ACTIVE"
  else
    echo "dashboard login : NOT ACTIVE - the dashboard will not start (item 1 rebuilds it)"
  fi
}

menu_license_remove() {
  if ! license_saved; then
    echo "no license is saved."
    return
  fi
  a=$(ask_default "n" "remove the saved dashboard login? it is rebuilt from your Expert licence on the next start (y/n, 0 = back)")
  if wants_back "$a"; then
    return
  fi
  case "$a" in
    y|Y) ;;
    *) echo "cancelled."; return ;;
  esac
  rm -f "$LICENSE_FILE" "$LICENSE_AUTH_FILE"
  rmdir "$LICENSE_DIR" 2>/dev/null || true
  echo "the dashboard login was removed."
}

# ---------------------------------------------------------------- licence agent
# The half of the product that talks to the licence server. It used to ship
# with its own menu (Agent/mapsim-license.sh), so a customer had two entry
# points for one product; it is folded in here and the second menu is gone.
#
# The Agent is a single-shot CLI and knows nothing about MetaTrader folders.
# Without 'link-terminal' the lease lands in ~/.mapsim but never reaches
# <MQL5>/Files/MapsimLive, the EA reads no lease, and the customer sees NO_LEASE
# with no explanation. This menu is the only place that order is enforced: link
# the terminal, then activate, then refresh.
#
# Delivery: the menu is installed alone, so the Agent is fetched from the
# product repository the first time it is needed and kept next to the menu. A
# frozen build dropped into $AGENT_DIR/dist wins, so a machine without Python
# works.

agent_python() {
  for c in python3 python; do
    if command -v "$c" >/dev/null 2>&1; then
      printf '%s\n' "$c"
      return 0
    fi
  done
  return 1
}

agent_present() {
  [ -x "$AGENT_BIN" ] || [ -f "$AGENT_PY" ]
}

# AGENT_VERSION of a downloaded Agent file, or empty when it is missing or
# carries no readable version.
agent_file_version() {
  sed -n 's/^[[:space:]]*AGENT_VERSION[[:space:]]*=[[:space:]]*"\([0-9][0-9.]*\)".*/\1/p' "$1" 2>/dev/null | head -n 1 || true
}

agent_installed_version() {
  if [ -f "$AGENT_BIN" ]; then
    agent_output=$("$AGENT_BIN" --version 2>/dev/null) || return 0
    printf '%s\n' "$agent_output" | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1
  else
    agent_file_version "$AGENT_PY"
  fi
}

# A frozen binary in dist/ always wins and is never touched. Otherwise the
# published script is fetched even when a copy is installed: a fix in the Agent
# (a server address, a new call) must reach a machine that still holds the older
# file, which the previous early return made impossible. The installed file is
# replaced only when the published AGENT_VERSION is strictly greater, and a
# failed download leaves it working.
agent_install() {
  [ -x "$AGENT_BIN" ] && return 0
  local=$(agent_file_version "$AGENT_PY")
  if ! command -v curl >/dev/null 2>&1; then
    [ -n "$local" ] && return 0
    msg_err "curl is required to download the licence Agent."
    return 1
  fi
  mkdir -p "$AGENT_DIR" || return 1
  msg_info "checking the licence Agent ..."
  if ! curl -fsSL --max-time 30 "$(pinned_url 'Agent/mapsim_license_agent.py')" -o "$AGENT_PY.new" 2>/dev/null; then
    rm -f "$AGENT_PY.new"
    if [ -n "$local" ]; then
      msg_problem "the licence Agent could not be refreshed; version $local keeps working."
      return 0
    fi
    msg_err "the licence Agent could not be downloaded (no internet?)."
    echo "hint: check the connection and try again; the dashboard is not affected."
    return 1
  fi
  if ! grep -q 'AGENT_VERSION' "$AGENT_PY.new" 2>/dev/null; then
    rm -f "$AGENT_PY.new"
    msg_err "the downloaded file is not the licence Agent."
    [ -n "$local" ] && return 0
    return 1
  fi
  remote=$(agent_file_version "$AGENT_PY.new")
  if [ -n "$local" ] && { [ -z "$remote" ] || ! version_gt "$remote" "$local"; }; then
    rm -f "$AGENT_PY.new"
    return 0
  fi
  mv "$AGENT_PY.new" "$AGENT_PY"
  chmod 600 "$AGENT_PY" 2>/dev/null || true
  if [ -n "$local" ] && [ -n "$remote" ]; then
    msg_ok "the licence Agent was updated from $local to $remote in $AGENT_DIR"
  else
    msg_ok "the licence Agent is installed in $AGENT_DIR"
  fi
  return 0
}

# agent_invoke ARGS... -> runs the Agent and returns its own exit code. A frozen
# build is preferred; otherwise Python runs the downloaded file.
agent_invoke() {
  if [ -x "$AGENT_BIN" ]; then
    "$AGENT_BIN" "$@"
  elif [ -f "$AGENT_PY" ]; then
    py=$(agent_python) || {
      msg_err "Python was not found, and no frozen Agent is installed."
      echo "hint: install Python 3, or drop the frozen binary into $AGENT_DIR/dist."
      return 1
    }
    "$py" "$AGENT_PY" "$@"
  else
    msg_problem "the licence Agent is not installed yet."
    return 1
  fi
}

# One line for the submenu and the main frame. 'status' is local (no network),
# but starting the interpreter is the slow part, so the answer is cached until
# an action changes it.
agent_summary() {
  if [ -n "${AGENT_SUMMARY:-}" ]; then
    printf '%s\n' "$AGENT_SUMMARY"
    return 0
  fi
  if [ ! -f "$AGENT_LEASE" ]; then
    printf 'not activated\n'
    return 0
  fi
  if ! agent_present; then
    printf 'not readable - the Agent is missing\n'
    return 0
  fi
  out=$(agent_invoke status 2>&1) || true
  state=$(license_field "$out" status)
  product=$(license_field "$out" product)
  days=$(license_field "$out" days_left)
  [ -z "$state" ] && state="unknown"
  line=$state
  [ -n "$product" ] && line="$line ($product)"
  case "$days" in
    ''|*[!0-9]*) ;;
    *) line="$line, $days day(s) left" ;;
  esac
  AGENT_SUMMARY=$line
  printf '%s\n' "$line"
}

agent_status() {
  agent_install || return
  echo ""
  agent_invoke status || true
  echo ""
  AGENT_SUMMARY=""
}

# ------------------------------------------------------------ derived login
# One licence, two programs - the same bridge the Windows menu uses. The serial
# activates the Expert half (the Agent holds a signed lease); the dashboard half
# reads dashboard.license and dashboard.auth, which used to be a second licence
# a customer had to buy and type himself. Here the Agent reports what the lease
# already proves and the menu seals it in the form the installed build expects:
# nine fields joined by a dash, AES-256-ECB, zero padding, lowercase hex.
# Nothing is invented - the dashboard re-checks every field against the Expert's
# own export, so a wrong value could not unlock anything.

# Carried inside the published dashboard build: the lock it already has.
DASH_AES_KEY='765BC5720769C61677895D7563GHH0TM'
DASH_ACTIVE_CODE='213250101'
DASHBOARD_NOTE=""

# Silent Agent call: a stale login must refresh before the dashboard starts
# without printing an Agent report in the middle of the screen.
agent_quiet() {
  if [ -x "$AGENT_BIN" ]; then
    "$AGENT_BIN" "$@" 2>&1
  elif [ -f "$AGENT_PY" ]; then
    py=$(agent_python) || return 0
    "$py" "$AGENT_PY" "$@" 2>&1
  fi
  return 0
}

dashboard_login_material() {
  out=$(agent_quiet dashboard-login)
  if [ "$(license_field "$out" status)" != "OK" ]; then
    code=$(license_field "$out" code)
    note=$(license_field "$out" message)
    [ -z "$code" ] && code="AGENT_ERROR"
    [ -z "$note" ] && note="the licence Agent did not answer."
    DASHBOARD_NOTE="the Expert licence cannot open the dashboard ($code): $note"
    return 1
  fi
  DL_USER=$(license_field "$out" user)
  DL_PASS=$(license_field "$out" password)
  DL_ACCOUNT=$(license_field "$out" account)
  DL_EXPIRY=$(license_field "$out" expiry)
  if [ -z "$DL_USER" ] || [ -z "$DL_PASS" ] || [ -z "$DL_ACCOUNT" ] || [ -z "$DL_EXPIRY" ]; then
    DASHBOARD_NOTE="the Agent returned an incomplete dashboard login."
    return 1
  fi
  # The dashboard reads the expiry as year.month.day hour:minute.
  DL_YEAR=$(printf '%s' "$DL_EXPIRY" | cut -d. -f1)
  DL_MONTH=$(printf '%s' "$DL_EXPIRY" | cut -d. -f2)
  rest=$(printf '%s' "$DL_EXPIRY" | cut -d. -f3)
  DL_DAY=${rest%% *}
  DL_HM=${rest#* }
  DL_HOUR=${DL_HM%%:*}
  DL_MIN=${DL_HM##*:}
  for v in "$DL_YEAR" "$DL_MONTH" "$DL_DAY" "$DL_HOUR" "$DL_MIN"; do
    case "$v" in
      ''|*[!0-9]*)
        DASHBOARD_NOTE="the Agent returned an unreadable expiry ($DL_EXPIRY)."
        return 1
        ;;
    esac
  done
  return 0
}

dashboard_login_write() {
  if ! command -v openssl >/dev/null 2>&1; then
    DASHBOARD_NOTE="openssl is required to build the dashboard login."
    return 1
  fi
  plain="$DL_USER-$DL_PASS-$DL_YEAR-$DL_MONTH-$DL_DAY-$DL_HOUR-$DL_MIN-$DASH_ACTIVE_CODE-$DL_ACCOUNT"
  key=$(printf '%s' "$DASH_AES_KEY" | od -An -tx1 | tr -d ' \n')
  # Zero padding to the block size; the dashboard strips it after decoding.
  pad=$(( (16 - ${#plain} % 16) % 16 ))
  if [ "$pad" -gt 0 ]; then
    hex=$({ printf '%s' "$plain"; dd if=/dev/zero bs=1 count="$pad" 2>/dev/null; } |
      openssl enc -aes-256-ecb -K "$key" -nosalt -nopad 2>/dev/null |
      od -An -tx1 | tr -d ' \n')
  else
    hex=$(printf '%s' "$plain" |
      openssl enc -aes-256-ecb -K "$key" -nosalt -nopad 2>/dev/null |
      od -An -tx1 | tr -d ' \n')
  fi
  if [ -z "$hex" ]; then
    DASHBOARD_NOTE="the dashboard login could not be sealed."
    return 1
  fi
  mkdir -p "$LICENSE_DIR"
  chmod 700 "$LICENSE_DIR" 2>/dev/null || true
  printf '%s\n' "$hex" > "$LICENSE_FILE"
  chmod 600 "$LICENSE_FILE" 2>/dev/null || true
  printf '%s\n%s\n' "$DL_USER" "$DL_PASS" > "$LICENSE_AUTH_FILE"
  chmod 600 "$LICENSE_AUTH_FILE" 2>/dev/null || true
  return 0
}

# The date sealed inside dashboard.license, as yyyy.mm.dd hh:mm, or empty when
# there is no file or the tools to read it. A login built by Agent 2.1 or older
# holds the end of the 72 h lease rather than the end of the licence: the file is
# complete and the dashboard would stop accepting it a year early, so "a file
# exists" is not "the login is right".
dashboard_login_end() {
  [ -s "$LICENSE_FILE" ] || return 0
  command -v openssl >/dev/null 2>&1 || return 0
  key=$(printf '%s' "$DASH_AES_KEY" | od -An -tx1 | tr -d ' \n')
  # The file holds lowercase hex and the Windows menu may write it with CRLF, so
  # the text is unwrapped first and then turned back into bytes: openssl reads
  # raw bytes, and handing it the hex as text decrypts to garbage.
  hex=$(tr -d ' \r\n' < "$LICENSE_FILE")
  [ -n "$hex" ] || return 0
  if command -v xxd >/dev/null 2>&1; then
    plain=$(printf '%s' "$hex" | xxd -r -p |
      openssl enc -d -aes-256-ecb -K "$key" -nosalt -nopad 2>/dev/null |
      tr -d '\000')
  elif command -v perl >/dev/null 2>&1; then
    plain=$(printf '%s' "$hex" | perl -ne 'print pack("H*", $_)' |
      openssl enc -d -aes-256-ecb -K "$key" -nosalt -nopad 2>/dev/null |
      tr -d '\000')
  else
    return 0
  fi
  [ -n "$plain" ] || return 0
  # user-password-yyyy-mm-dd-hh-mm-code-account, counted from the end because
  # the first two fields may themselves contain a dash.
  set -- $(printf '%s' "$plain" | awk -F- 'NF >= 9 { print $(NF-6), $(NF-5), $(NF-4), $(NF-3), $(NF-2) }')
  [ $# -eq 5 ] || return 0
  lend_year=$1
  lend_month=$2
  lend_day=$3
  lend_hour=$4
  lend_min=$5
  for v in "$lend_year" "$lend_month" "$lend_day" "$lend_hour" "$lend_min"; do
    case "$v" in
      ''|*[!0-9]*) return 0 ;;
    esac
  done
  [ ${#lend_year} -eq 4 ] || return 0
  printf '%s.%s.%s %s:%s' "$lend_year" "$lend_month" "$lend_day" "$lend_hour" "$lend_min"
}

# dashboard_login_sync [quiet] - rebuild the login from the active Expert
# licence. Returns 1 and leaves DASHBOARD_NOTE set when the Expert half is not
# ready, so the caller can say why instead of asking for a second licence.
dashboard_login_sync() {
  quiet=""
  [ "${1:-}" = "quiet" ] && quiet="1"
  DASHBOARD_NOTE=""
  if ! agent_install >/dev/null 2>&1; then
    DASHBOARD_NOTE="the licence Agent is not installed."
    [ -z "$quiet" ] && msg_err "$DASHBOARD_NOTE"
    return 1
  fi
  if [ ! -f "$AGENT_LEASE" ]; then
    DASHBOARD_NOTE="no Expert licence is active on this machine yet."
    [ -z "$quiet" ] && echo "$DASHBOARD_NOTE"
    return 1
  fi
  if ! dashboard_login_material; then
    [ -z "$quiet" ] && echo "$DASHBOARD_NOTE"
    return 1
  fi
  if ! dashboard_login_write; then
    [ -z "$quiet" ] && msg_err "$DASHBOARD_NOTE"
    return 1
  fi
  if ! license_saved; then
    DASHBOARD_NOTE="the dashboard login files were not created."
    [ -z "$quiet" ] && msg_err "$DASHBOARD_NOTE"
    return 1
  fi
  if [ -z "$quiet" ]; then
    echo "the dashboard login was prepared from your Expert licence:"
    echo "  login    : $DL_USER"
    echo "  password : $DL_PASS"
    echo "  account  : $DL_ACCOUNT"
    echo "  valid to : $DL_EXPIRY"
    echo "  it renews itself whenever the Expert licence is refreshed."
  fi
  return 0
}

# The folders the Agent already registered, one per line.
agent_recorded_terminals() {
  [ -f "$AGENT_TERMINALS" ] || return 0
  grep -v '^[[:space:]]*$' "$AGENT_TERMINALS" 2>/dev/null || true
}

# What the Agent printed for a successful link: the folders it delivered to.
agent_link_report() {
  printf '%s\n' "$1" | grep -E '^(terminal|mapped|delivered)=' || true
}

# The Agent's own reason for refusing a folder (message= line).
agent_link_reason() {
  printf '%s\n' "$1" | sed -n 's/^message=//p' | head -n 2
}

# The candidate folders the Agent itself can see, in its own order: the folder
# that already holds the lease comes first and the update staging folder last.
# The menu used to run its own `find`, which also offered
# <terminal>/liveupdate/MQL5 - a temporary folder MetaTrader empties on the next
# update - so a customer could register a path the Expert never reads.
agent_terminal_candidates() {
  out=$(agent_invoke terminals 2>/dev/null) || true
  printf '%s\n' "$out" | sed -n 's/^candidate=//p'
}

# Ask the customer for the MQL5 folder: a number from the folded list, or any
# path he can read out of MetaTrader (a Windows path is mapped by the Agent).
# Everything the customer must SEE goes to stderr, so the caller can capture the
# answer alone with $( ... ) - printing the list on stdout would hide it and
# hand the whole screen back as the path.
# Returns 0 with a value on stdout, 1 = back, 2 = search again.
agent_ask_terminal() {
  listf=$(mktemp "${TMPDIR:-/tmp}/mapsim-mt5.XXXXXX") || return 1
  agent_terminal_candidates > "$listf"
  n=$(grep -c . "$listf" 2>/dev/null) || n=0
  case "$n" in ''|*[!0-9]*) n=0 ;; esac
  if [ "$n" -gt 0 ]; then
    echo "MetaTrader 5 folders found on this computer:" >&2
    awk '{printf "  %d) %s\n", NR, $0}' "$listf" >&2
  fi
  case "$OS" in
    Darwin) echo "example: $HOME/Library/Application Support/net.metaquotes.wine.metatrader5/drive_c/Program Files/MetaTrader 5/MQL5" >&2 ;;
    *) echo "example: $HOME/mt5/drive_c/Program Files/MetaTrader 5/MQL5" >&2 ;;
  esac
  printf 'pick a number, or paste the folder (Enter = search again, 0 = back): ' >&2
  IFS= read -r answer || { rm -f "$listf"; return 1; }
  case "$answer" in
    '') rm -f "$listf"; return 2 ;;
  esac
  if wants_back "$answer"; then
    rm -f "$listf"
    return 1
  fi
  case "$answer" in
    *[!0-9]*) : ;;
    *)
      if [ "$n" -gt 0 ] && [ "$answer" -ge 1 ] && [ "$answer" -le "$n" ]; then
        answer=$(sed -n "${answer}p" "$listf")
      fi
      ;;
  esac
  rm -f "$listf"
  printf '%s\n' "$answer"
  return 0
}

# Register the MQL5 folder. Without an entry file the lease has nowhere to go and
# the Expert only ever sees NO_LEASE - it is a missing path, not a bad licence.
#
# 1.3.6: the automatic search is tried first, and when it finds nothing the
# customer names the folder himself - a number from the list this menu builds or
# any path he can copy out of MetaTrader. A path that is not an MQL5 tree is
# refused with the Agent's reason instead of being stored, because a wrong entry
# fails hours later inside the terminal, far from the person who typed it.
agent_link() {
  agent_install || return 1
  echo "the EA reads the licence from <MQL5>/Files/MapsimLive."
  recorded=$(agent_recorded_terminals)
  if [ -n "$recorded" ]; then
    echo "registered now:"
    printf '%s\n' "$recorded" | sed 's/^/  /'
  fi
  attempts=0
  while [ "$attempts" -lt 3 ]; do
    attempts=$((attempts + 1))
    target=""
    if [ -n "$recorded" ] || [ "$attempts" -gt 1 ]; then
      target=$(agent_ask_terminal)
      case "$?" in
        1) echo "back."; return 1 ;;
        2) target="" ;;
      esac
    fi
    if [ -n "$target" ]; then
      out=$(agent_invoke link-terminal --path "$target" 2>&1)
      rc=$?
    else
      echo "looking for the MetaTrader 5 folder ..."
      out=$(agent_invoke link-terminal 2>&1)
      rc=$?
    fi
    AGENT_SUMMARY=""
    if [ "$rc" -eq 0 ]; then
      agent_link_report "$out"
      msg_ok "the MetaTrader folder is registered; the EA will see the licence."
      if [ -z "$target" ]; then
        echo "if that is not your MetaTrader 5, choose 6 again and name the folder."
      fi
      return 0
    fi
    reason=$(agent_link_reason "$out")
    if [ -n "$reason" ]; then
      echo "reason: $reason"
    fi
    [ "$attempts" -ge 3 ] && break
    msg_problem "that folder was not registered - name another one."
  done
  msg_problem "the MetaTrader folder is not registered - without it the EA cannot see the licence."
  echo "hint: open MetaTrader 5 once, then choose 6 again and give the folder that contains MQL5."
  return 1
}

# ------------------------------------------------------------ account gate (1.9.0)
# The Windows menu prints the same sentences; this one may differ only in the item
# numbers it cites, because its own licence submenu is numbered differently. The
# evidence screen is offline on purpose: a technician must be able to read it during
# an outage, and B-124 is exactly what happens when he cannot (brief S7.2).

account_state_note() {
  case "$1" in
    detected)  printf 'the EA reported this account while it was fresh' ;;
    stale)     printf 'the EA here has not reported it recently enough' ;;
    missing)   printf 'no registered folder has written an account file yet' ;;
    ambiguous) printf 'two folders disagree, so neither one is safe to pick' ;;
    unknown)   printf 'the folder named here reports no trading account' ;;
    invalid)   printf 'the account evidence here could not be read' ;;
  esac
}

# account_rows <agent output> - two facts, two rows. What the licence is REGISTERED
# for (lease_account) and what this machine can PROVE right now (account_login) are
# kept apart exactly as the Agent keeps them apart; merged into one line, "register
# your account" and "you chose the wrong folder" become the same screen, and they are
# two different pages of the portal (B-122, B-125).
account_rows() {
  astate=$(license_field "$1" account_state)
  alogin=$(license_field "$1" account_login)
  abound=$(license_field "$1" lease_account)
  abroker=$(license_field "$1" account_broker)
  aage=$(license_field "$1" account_age)
  arule=$(license_field "$1" gate_signed)
  aheld=$(license_field "$1" licences)
  arefusal=$(license_field "$1" refusal)
  arefnote=$(license_field "$1" refusal_message)
  [ "$abound" = "-" ] && abound=""
  [ -z "$astate" ] && astate=unknown
  akind=WARN
  if [ "$astate" = detected ] && [ -n "$alogin" ]; then akind=OK; fi
  case "$astate" in ambiguous|invalid) akind=FAIL ;; esac

  if [ -n "$abound" ]; then
    ui_row "Licence account" "$abound" "${CYAN}$abound${NC}"
  else
    ui_status "Licence account" WARN "not bound yet - this licence names no trading account"
  fi
  if [ -n "$alogin" ]; then
    ui_status "Detected account" "$akind" "$alogin ($astate)"
  else
    ui_status "Detected account" "$akind" "$(account_state_note "$astate")"
  fi
  if [ -n "$abroker" ]; then
    ui_row "Broker" "$abroker" "${CYAN}$abroker${NC}"
  fi
  case "$aage" in
    ''|*[!0-9]*) ;;
    *) [ -n "$alogin" ] && ui_row "Evidence age" "$aage s" "${CYAN}$aage s${NC}" ;;
  esac
  case "$arule" in
    1) ui_row "Account rule" "this lease carries the account binding" "${CYAN}this lease carries the account binding${NC}" ;;
    0) ui_row "Account rule" "the server says this licence is exempt" "${CYAN}the server says this licence is exempt${NC}" ;;
  esac
  case "$aheld" in
    ''|*[!0-9]*) aheld=0 ;;
  esac
  if [ "$aheld" -gt 1 ]; then
    ui_status "Licences here" WARN "$aheld licences are stored on this machine"
  fi
  if [ -n "$arefusal" ]; then
    # The server's answer outlived the process that received it, so an operator
    # opening this screen tomorrow reads the same refusal the customer saw at the till.
    ui_status "Last refusal" FAIL "$arefusal"
    if [ -n "$arefnote" ]; then
      ui_row "Refusal note" "$arefnote" "${YELLOW}$arefnote${NC}"
    fi
  fi
}

# agent_error_code TEXT - the Agent's own name for the refusal behind an exit code. Exit 14 is
# reached both by a stop on this machine and by an answer from the licence server, so the number
# alone cannot say which; every refusal the Agent raises prints `error=` on the same stream
# (B-130). The caller keeps that stream in AGENT_LAST_OUT for this reader to work on.
agent_error_code() {
  printf '%s\n' "$1" | sed -n 's/^error=\(.*\)$/\1/p' | head -n 1 | tr '[:lower:]' '[:upper:]'
}

# account_gate_note CODE - the one place the account answers are written, so activate, refresh
# and the bootstrap retry cannot drift apart. B-125 is the rule: an account problem is never
# described as a device problem. B-130 is the second one: a refusal that came back from the
# licence server is never described as a stop on this machine. Returns 0 when it spoke.
account_gate_note() {
  case "$1" in
    14)
      # B-130: the four codes below are the Agent stopping before it ever opens a socket. A 401
      # or 422 answer of the licence server, and a lease it was handed and refused to write, all
      # end on the same 14 - and telling that customer nothing was sent sends him to the wrong
      # page. A stream naming no token takes the server wording, which never claims a network
      # call did not happen.
      case "$(agent_error_code "${AGENT_LAST_OUT:-}")" in
        ACCOUNT_DECLINED|ACCOUNT_INVALID|TERMINAL_NOT_FOUND|BAD_CONFIG)
          msg_problem "activation stopped on this machine - nothing was sent to the licence server."
          echo "the line above names the account and the reason; the account evidence (item 13) shows what this machine can read."
          ;;
        *)
          msg_problem "the licence server refused this request - no lease was written on this machine."
          echo "the line above is the reason the licence server gave; nothing was written on this machine and the licence itself is unchanged."
          ;;
      esac
      return 0 ;;
    17)
      msg_problem "this licence has no trading account on record, so the server will not sign a lease that can open new trades."
      echo "register the account on your MAPSIM account page, then refresh it here (item 7) - the serial stays on this machine, you do not need it again."
      echo "nothing was spent and nothing was locked: the licence itself is unchanged while it waits."
      return 0 ;;
    18)
      msg_problem "the account this licence is bound to is not the one this MetaTrader is running on."
      echo "check which folder you trade on (item 13); if you really moved to another account, change it yourself on your account page - one change per paid term."
      echo "this is not a device problem, so there is nothing for support to move. The current lease keeps working until its own expiry."
      return 0 ;;
    19)
      msg_problem "two MetaTrader folders on this machine report different accounts, so nothing could be chosen safely."
      echo "register the folder you trade on (item 6), or run the account evidence (item 13) and pick one of them."
      return 0 ;;
  esac
  return 1
}

# account_candidates <agent output> - the folder list, one line each.
account_candidates() {
  printf '%s\n' "$1" | grep '^account_candidate=' || true
}

account_candidate_line() {
  rest=${1#account_candidate=}
  who=$(printf '%s' "$rest" | cut -d'|' -f3)
  [ -z "$who" ] && who="no account"
  printf '   %s) %s  ->  %s  (%s s, %s)\n' \
    "$(printf '%s' "$rest" | cut -d'|' -f1)" \
    "$(printf '%s' "$rest" | cut -d'|' -f2)" \
    "$who" \
    "$(printf '%s' "$rest" | cut -d'|' -f4)" \
    "$(printf '%s' "$rest" | cut -d'|' -f5)"
}

# Item 13: what this machine can prove about the trading account. Nothing is sent and
# nothing is written, so it is safe to open in the middle of an incident.
agent_evidence_show() {
  agent_install || return
  evout=$(agent_invoke account-evidence 2>&1) || true
  if [ -z "$evout" ]; then
    msg_problem "the licence Agent could not read this machine."
    return
  fi
  echo ""
  ui_top
  account_rows "$evout"
  ui_bottom
  anote=$(license_field "$evout" account_note)
  [ -n "$anote" ] && echo "hint: $anote"
  cands=$(account_candidates "$evout")
  if [ -n "$cands" ]; then
    echo ""
    echo "the folders this machine can read an account from:"
    oldifs=$IFS; IFS='
'
    for line in $cands; do
      account_candidate_line "$line"
    done
    IFS=$oldifs
    if [ "$(printf '%s\n' "$cands" | grep -c .)" -gt 1 ]; then
      echo "if two lines disagree, register the folder you trade on (item 6) and pick it here (item 13)."
    fi
  fi
}

# agent_account_ask <account-evidence output> - S7.2 steps 5 and 6 in the menu's own
# window. Sets ACCT_GO / ACCT_LOGIN / ACCT_BROKER / ACCT_TERMINAL. An empty login is
# not "send nothing": it means send what the machine detected and let the server
# decide, because an already registered pair passes even when this machine reports
# nothing (brief S6.1) - blocking here would be this menu answering a server question.
agent_account_ask() {
  ACCT_GO=1
  ACCT_LOGIN=""
  ACCT_BROKER=""
  ACCT_TERMINAL=""
  astate=$(license_field "$1" account_state)
  alogin=$(license_field "$1" account_login)
  abroker=$(license_field "$1" account_broker)
  cands=$(account_candidates "$1")

  if [ "$astate" = ambiguous ]; then
    # The Agent has already refused to pick (that refusal is exit 19). A folder can be
    # named here, and a number typed here outranks every folder - the customer's own
    # word against our evidence is the only thing that resolves a list we cannot read.
    echo ""
    echo "this machine cannot tell which MetaTrader folder to read - name one, or type the account number itself."
    if [ -n "$cands" ]; then
      oldifs=$IFS; IFS='
'
      for line in $cands; do
        account_candidate_line "$line"
      done
      IFS=$oldifs
    fi
    pick=$(ask "folder number from the list above, or the account number (Enter = stop)")
    if wants_back "$pick"; then ACCT_GO=0; return; fi
    if [ -z "$pick" ]; then ACCT_GO=0; return; fi
    # A number that names a row of this list is a folder choice; four digits or more that
    # names nothing is the account he is insisting on with his own hands. Anything else is
    # refused out loud, because a typo sent to the server is bound to the licence for the
    # whole of the paid term (B-122), and the folder index and the account number are both
    # plain digits - the length of the list is the only thing that tells them apart.
    digits=0
    case "$pick" in ''|*[!0-9]*) ;; *) digits=1 ;; esac
    count=$(printf '%s\n' "$cands" | grep -c .)
    if [ "$digits" = 1 ] && [ "${#pick}" -le 3 ] && [ "$pick" -ge 1 ] && [ "$pick" -le "$count" ]; then
      hit=$(printf '%s\n' "$cands" | grep "^account_candidate=$pick|" || true)
      if [ -n "$hit" ]; then
        ACCT_TERMINAL=$(printf '%s' "${hit#account_candidate=}" | cut -d'|' -f2)
        return
      fi
    fi
    if [ "$digits" = 1 ] && [ "${#pick}" -ge 4 ]; then
      ACCT_LOGIN="$pick"
      if [ -z "$abroker" ]; then ACCT_BROKER=$(ask "broker / server name as MetaTrader shows it (Enter = skip)"); fi
      return
    fi
    msg_problem "that is neither a folder number from the list nor an account number - nothing was chosen."
    ACCT_GO=0
  fi

  if [ -z "$alogin" ]; then
    echo ""
    msg_problem "$(account_state_note "$astate")"
    a=$(ask_default "n" "no account was detected on this machine - type the account number yourself? (y/n)")
    if wants_back "$a"; then ACCT_GO=0; return; fi
    if [ "$a" != "y" ] && [ "$a" != "Y" ]; then
      echo "the licence is kept on this machine; the hourly check will activate it as soon as the account is registered."
      return
    fi
    typed=$(ask "trading account number as MetaTrader shows it")
    if [ -z "$typed" ]; then
      msg_problem "no number was typed - the licence server will answer for this machine."
      return
    fi
    ACCT_LOGIN="$typed"
    if [ -z "$abroker" ]; then ACCT_BROKER=$(ask "broker / server name as MetaTrader shows it (Enter = skip)"); fi
    return
  fi

  echo ""
  ok=$(ask_default "y" "this licence will be bound to account $alogin - is that correct? (y/n)")
  if wants_back "$ok"; then ACCT_GO=0; return; fi
  if [ "$ok" = "y" ] || [ "$ok" = "Y" ]; then return; fi
  typed=$(ask "the account number to use instead (Enter = stop, nothing is sent)")
  if [ -z "$typed" ]; then
    ACCT_GO=0
    return
  fi
  ACCT_LOGIN="$typed"
  if [ -z "$abroker" ]; then ACCT_BROKER=$(ask "broker / server name as MetaTrader shows it (Enter = skip)"); fi
}

agent_activate() {
  agent_install || return
  if [ ! -f "$AGENT_LEASE" ]; then
    # Order matters the first time: a lease with no terminal path is a licence
    # the EA cannot see.
    if ! agent_link; then
      a=$(ask_default "n" "continue with the activation anyway? (y/n)")
      if wants_back "$a"; then return; fi
      if [ "$a" != "y" ] && [ "$a" != "Y" ]; then return; fi
    fi
  fi
  serial=$(ask "licence serial (MAPSIM-XXXX-XXXX-XXXX-XXXX)")
  if wants_back "$serial"; then
    echo "back."
    return
  fi
  if [ -z "$serial" ]; then
    echo "no serial was entered."
    return
  fi
  # No --product: the serial decides which product was bought (D-68), so this
  # one menu activates the assistant and the full licence alike.
  #
  # The serial is piped in, never passed as an argument. A command line is not
  # private: every other process on the machine can read /proc/<pid>/cmdline (or
  # ps, or the Windows process-audit and Sysmon logs), and a licence string that
  # reaches them survives the installation that used it. cmd_activate reads
  # standard input whenever --serial is absent, so nothing is lost by asking the
  # way the Agent already answers.
  # Steps 1-4 of S7.2 happen here, before the serial is spent: what this machine can
  # prove about the trading account is read offline, shown, and agreed. Running the
  # activation to find out what the machine would report is precisely how B-123 bound a
  # licence to whichever snapshot.json had been touched last, and B-122 let it through.
  evout=$(agent_invoke account-evidence 2>&1) || true
  if [ -n "$evout" ]; then
    echo ""
    ui_top
    account_rows "$evout"
    ui_bottom
    evnote=$(license_field "$evout" account_note)
    [ -n "$evnote" ] && echo "hint: $evnote"
  fi
  agent_account_ask "$evout"
  if [ "${ACCT_GO:-1}" -ne 1 ]; then
    msg_problem "nothing was sent to the licence server - the licence was not changed."
    return
  fi
  # --yes is not a shortcut around the agreement: the question was just asked in this
  # window, and the Agent skips its console prompt for a piped stdin anyway. Passing it
  # records that a person was asked on the command that carries the consequence.
  #
  # The account number travels as an argument while the serial travels as a pipe, and
  # the difference is deliberate: the serial is the credential every other process on
  # this machine can read out of /proc/<pid>/cmdline, whereas this number was just
  # printed on the screen, is stored in the clear inside the lease, and is what he
  # types into the portal.
  set -- activate --yes
  [ -n "$ACCT_LOGIN" ] && set -- "$@" --login "$ACCT_LOGIN"
  [ -n "$ACCT_BROKER" ] && set -- "$@" --broker "$ACCT_BROKER"
  [ -n "$ACCT_TERMINAL" ] && set -- "$@" --terminal "$ACCT_TERMINAL"
  # The answer is kept as well as printed (B-130): exit 14 alone cannot tell a stop on this
  # machine from a refusal of the licence server, and the stream carries the word that does.
  AGENT_LAST_OUT=$(printf '%s\n' "$serial" | agent_invoke "$@" 2>&1)
  code=$?
  if [ -n "$AGENT_LAST_OUT" ]; then printf '%s\n' "$AGENT_LAST_OUT"; fi
  serial=""
  AGENT_SUMMARY=""
  case "$code" in
    0) echo "activated."
       echo "in MetaTrader 5: attach the Expert to a chart and allow DLL imports."
       # The same serial covers the dashboard: prepare its login right away.
       dashboard_login_sync quiet || true ;;
    10) echo "that serial is not valid." ;;
    11) echo "this serial was already used - ask support to move it to this machine." ;;
    12) echo "this machine could not be identified - send the device identity to support." ;;
    13) echo "the licence server could not be reached - check the internet and try again." ;;
    14) account_gate_note 14 ;;
    15) echo "this licence is revoked or suspended." ;;
    16) echo "this licence belongs to another machine - ask support to move it." ;;
    17) account_gate_note 17 ;;
    18) account_gate_note 18 ;;
    19) account_gate_note 19 ;;
    *) echo "activation failed (code $code)." ;;
  esac
  # S7.4: the hourly check is what turns "register the account on the website" into a
  # licence that works, so a refused activation must not leave the machine with nothing
  # waiting for it. Nothing is installed here that item 10 does not already own - the
  # menu only says out loud whether the schedule exists, and never claims a success it
  # did not read back.
  if agent_timer_installed; then
    echo "this machine checks the licence every hour by itself."
  else
    echo "automatic refresh is not installed on this machine - item 10 turns it on."
  fi
}

agent_refresh() {
  agent_install || return
  AGENT_LAST_OUT=$(agent_invoke refresh --force 2>&1)
  code=$?
  if [ -n "$AGENT_LAST_OUT" ]; then printf '%s\n' "$AGENT_LAST_OUT"; fi
  AGENT_SUMMARY=""
  case "$code" in
    0) echo "the licence was refreshed."
       # Renewal must reach the dashboard too, or it would expire before the EA.
       dashboard_login_sync quiet || true ;;
    13) echo "the licence server could not be reached - check the internet." ;;
    14) account_gate_note 14 ;;
    15) echo "this licence is revoked or suspended." ;;
    16) echo "this licence belongs to another machine." ;;
    17|18|19)
      account_gate_note "$code"
      echo "nothing was lost: fix the account and refresh again (item 7) - the serial is not asked for a second time."
      ;;
    *) echo "refresh failed (code $code)." ;;
  esac
}

agent_verify() {
  agent_install || return
  agent_invoke verify
  if [ $? -eq 0 ]; then
    echo "the local licence is valid."
  else
    msg_problem "the local licence is not valid - see the code above."
  fi
}

agent_device() {
  agent_install || return
  echo ""
  agent_invoke device-info || true
  echo ""
}

# systemd user timer on Linux, launchd agent on macOS: the lease is refreshed
# every hour without the customer opening this menu.
agent_timer_installed() {
  if [ "$OS" = "Darwin" ]; then
    [ -f "$HOME/Library/LaunchAgents/$AGENT_LABEL.plist" ]
  else
    [ -f "$HOME/.config/systemd/user/$AGENT_TIMER.timer" ]
  fi
}

agent_command() {
  if [ -x "$AGENT_BIN" ]; then
    printf '%s\n' "$AGENT_BIN"
  elif [ -f "$AGENT_PY" ]; then
    py=$(agent_python) || return 1
    printf '%s %s\n' "$py" "$AGENT_PY"
  else
    return 1
  fi
}

agent_launchd_install() {
  cmd=$(agent_command) || return 1
  plist="$HOME/Library/LaunchAgents/$AGENT_LABEL.plist"
  mkdir -p "$HOME/Library/LaunchAgents" || return 1
  {
    echo '<?xml version="1.0" encoding="UTF-8"?>'
    echo '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
    echo '<plist version="1.0">'
    echo '<dict>'
    echo "  <key>Label</key><string>$AGENT_LABEL</string>"
    echo '  <key>ProgramArguments</key>'
    echo '  <array>'
    for part in $cmd; do echo "    <string>$part</string>"; done
    echo '    <string>refresh</string>'
    echo '  </array>'
    echo '  <key>StartInterval</key><integer>3600</integer>'
    echo '  <key>RunAtLoad</key><false/>'
    echo '</dict>'
    echo '</plist>'
  } > "$plist"
  launchctl unload "$plist" >/dev/null 2>&1 || true
  launchctl load -w "$plist" >/dev/null 2>&1 || return 1
  return 0
}

agent_systemd_install() {
  cmd=$(agent_command) || return 1
  unit_dir="$HOME/.config/systemd/user"
  mkdir -p "$unit_dir" || return 1
  {
    echo '[Unit]'
    echo 'Description=Mapsim licence refresh'
    echo ''
    echo '[Service]'
    echo 'Type=oneshot'
    echo "ExecStart=$cmd refresh"
  } > "$unit_dir/$AGENT_TIMER.service"
  {
    echo '[Unit]'
    echo 'Description=Refresh the Mapsim licence every hour'
    echo ''
    echo '[Timer]'
    echo 'OnBootSec=5min'
    echo 'OnUnitActiveSec=1h'
    echo ''
    echo '[Install]'
    echo 'WantedBy=timers.target'
  } > "$unit_dir/$AGENT_TIMER.timer"
  systemctl --user daemon-reload >/dev/null 2>&1 || true
  systemctl --user enable --now "$AGENT_TIMER.timer" >/dev/null 2>&1 || return 1
  return 0
}

agent_schedule_remove() {
  if [ "$OS" = "Darwin" ]; then
    plist="$HOME/Library/LaunchAgents/$AGENT_LABEL.plist"
    if [ -f "$plist" ]; then
      launchctl unload "$plist" >/dev/null 2>&1 || true
      rm -f "$plist"
    fi
  else
    systemctl --user disable --now "$AGENT_TIMER.timer" >/dev/null 2>&1 || true
    rm -f "$HOME/.config/systemd/user/$AGENT_TIMER.service" \
          "$HOME/.config/systemd/user/$AGENT_TIMER.timer"
    systemctl --user daemon-reload >/dev/null 2>&1 || true
  fi
}

agent_schedule() {
  if agent_timer_installed; then
    agent_schedule_remove
    echo "automatic licence refresh removed."
    return
  fi
  agent_install || return
  if [ "$OS" = "Darwin" ]; then
    if agent_launchd_install; then
      echo "automatic licence refresh enabled (every hour)."
    else
      msg_problem "the scheduled refresh could not be created."
    fi
  else
    if agent_systemd_install; then
      echo "automatic licence refresh enabled (every hour)."
    else
      msg_problem "the scheduled refresh could not be created (no systemd user session)."
    fi
  fi
}

# 1.7.7: the licence seat is bound on the server to device_id, kept in
# ~/.mapsim/device.json. Agent 2.3.5 deleted that file on `uninstall`, so removing
# the licence and activating the same serial again on the SAME machine minted a fresh
# random id and the server answered DEVICE_MISMATCH ("belongs to another machine").
# Agent 2.3.6 keeps the id, but a machine may still run an older published binary,
# so the menu preserves the identity around every licence removal. device_id is a
# stable installation id, not a credential. The file is rebuilt WITHOUT a BOM so the
# Agent's own read_json (strict utf-8) still parses it.
protect_device_identity() {
  local file="$LICENSE_DIR/device.json"
  local keep="" did="" created="" seat="" fp="" fp_at=""
  if [ -f "$file" ]; then
    did=$(sed -n 's/.*"device_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$file" | head -n1)
    if [ -n "$did" ]; then
      created=$(sed -n 's/.*"created_at"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$file" | head -n1)
      seat=$(sed -n 's/.*"seat"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$file" | head -n1)
      fp=$(sed -n 's/.*"fingerprint"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$file" | head -n1)
      fp_at=$(sed -n 's/.*"fingerprint_at"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$file" | head -n1)
      [ -z "$created" ] && created=0
      [ -z "$seat" ] && seat=1
      keep=1
    fi
  fi
  "$@"
  # Only restore when the Agent actually removed the file. A 2.3.6 Agent keeps it
  # (rewritten without the licence material), so nothing is overwritten there.
  if [ -n "$keep" ] && [ ! -f "$file" ]; then
    mkdir -p "$LICENSE_DIR" 2>/dev/null || true
    if [ -n "$fp" ]; then
      printf '{"device_id":"%s","created_at":%s,"seat":%s,"fingerprint":"%s","fingerprint_at":%s}\n' "$did" "$created" "$seat" "$fp" "${fp_at:-0}" > "$file"
    else
      printf '{"device_id":"%s","created_at":%s,"seat":%s}\n' "$did" "$created" "$seat" > "$file"
    fi
    chmod 600 "$file" 2>/dev/null || true
  fi
}

agent_remove() {
  if [ ! -f "$AGENT_LEASE" ]; then
    echo "this machine has no licence to remove."
    return
  fi
  # S7.5: one uninstall closes every serial stored under this device id, and the
  # customer has to hear that before he agrees - not afterwards. The numbers are read
  # from the Agent, never guessed, and a machine that cannot answer simply says nothing.
  rout=$(agent_quiet status) || true
  rheld=$(license_field "$rout" licences)
  case "$rheld" in ''|*[!0-9]*) rheld=0 ;; esac
  if [ "$rheld" -gt 1 ]; then
    msg_problem "$rheld licences are stored on this machine - this item removes them together."
    echo "the serials are not lost: they are the ones the shop sent you."
  fi
  a=$(ask_default "n" "remove the licence from this machine? the Expert stops trading (y/n)")
  if wants_back "$a"; then
    echo "back."
    return
  fi
  if [ "$a" != "y" ] && [ "$a" != "Y" ]; then
    echo "cancelled."
    return
  fi
  protect_device_identity agent_invoke uninstall || true
  AGENT_SUMMARY=""
  echo "the licence was removed from this machine."
  echo "this computer keeps its identity, so no rebind is spent - item 4 activates it again here."
}

# uninstall_everything calls this: a removed dashboard must not leave a licence
# agent and its hourly refresh behind.
agent_remove_install() {
  agent_schedule_remove
  rm -rf "$AGENT_DIR"
}

menu_license() {
  while true; do
    if [ -t 1 ]; then clear; fi
    show_title
    ui_top
    license_rows
    ui_sep
    ui_head "Dashboard login - same serial, nothing extra to buy"
    ui_item 1 "Build / refresh the dashboard login now"
    ui_item 2 "Show the dashboard login status"
    ui_item 3 "Remove the saved dashboard login"
    ui_head "Expert licence - the serial from the shop"
    ui_item 4 "Activate the Expert with a serial"
    ui_item 5 "Show the Expert licence in detail"
    ui_item 6 "Register the MetaTrader folder (MQL5)"
    ui_item 7 "Refresh the Expert licence now"
    ui_item 8 "Verify the licence locally (no internet)"
    ui_head "Support"
    ui_item 9 "Device identity (send this to support)"
    ui_item 10 "Automatic refresh on / off"
    ui_item 11 "Remove the licence from this machine"
    ui_item 12 "Enter an old dashboard licence (only if support sent one)"
    ui_head "Trading account - what this machine can prove"
    ui_item 13 "Show the trading account this machine sees (offline)"
    ui_sep
    ui_item 0 "Back to the main menu"
    ui_bottom
    printf '\n%s' "${CYAN}choose 0-13 (0 = back):${NC} "
    if ! IFS= read -r c; then
      echo ""
      exit 0
    fi
    case "$c" in
      0|b|B|back|q|Q|quit) return ;;
      1) if dashboard_login_sync; then echo "the dashboard login is ready - start the dashboard from the main menu (2)."; fi ;;
      2) menu_license_status ;;
      3) menu_license_remove ;;
      4) agent_activate ;;
      5) agent_status ;;
      6) agent_link ;;
      7) agent_refresh ;;
      8) agent_verify ;;
      9) agent_device ;;
      10) agent_schedule ;;
      11) agent_remove ;;
      12) menu_license_enter ;;
      13) agent_evidence_show ;;
      *) echo "please choose 0-13." ;;
    esac
    printf '%s' "${CYAN}Press Enter to continue...${NC}"
    IFS= read -r _ || { echo ""; exit 0; }
  done
}

# The five facts the licence screen is allowed to print, each with a verdict,
# plus the one line that says what to do next. The licence end date comes from
# the lease's lic_exp (platform 1.6.2+): before that the signed payload only
# carried the 72 h lease, and a 30-day licence read as 2 days.
license_rows() {
  lstate=""
  lproduct=""
  ldays=""
  lexp=""
  lterms=""
  lend=""
  ldashstale=""
  if [ -f "$AGENT_LEASE" ] && agent_present; then
    lout=$(agent_invoke status 2>&1) || true
    lstate=$(license_field "$lout" status)
    lproduct=$(license_field "$lout" product)
    ldays=$(license_field "$lout" days_left)
    lexp=$(license_field "$lout" license_expiry_utc)
    lterms=$(license_field "$lout" terminals)
  fi
  case "$lterms" in ''|*[!0-9]*) lterms=0 ;; esac

  if [ ! -f "$AGENT_LEASE" ]; then
    ui_status "Licence" WARN "not activated"
  elif [ "$lstate" = ACTIVE ] || [ "$lstate" = GRACE ]; then
    lsum="$lstate"
    [ -n "$lproduct" ] && lsum="$lsum ($lproduct)"
    case "$ldays" in ''|*[!0-9]*) ;; *) lsum="$lsum, $ldays day(s) left" ;; esac
    if [ "$lstate" = ACTIVE ]; then
      ui_status "Licence" OK "$lsum"
    else
      ui_status "Licence" WARN "$lsum - grace period, renew now"
    fi
  else
    [ -z "$lstate" ] && lstate=unknown
    ui_status "Licence" FAIL "$lstate"
  fi

  if [ -z "$lexp" ] || [ "$lexp" = "-" ]; then
    ui_status "Valid to" WARN "not in this lease yet - refresh the licence (item 7)"
  elif [ "$lstate" = ACTIVE ]; then
    ui_status "Valid to" OK "$lexp UTC"
  else
    ui_status "Valid to" WARN "$lexp UTC - expired"
  fi

  if license_saved; then
    lend=$(dashboard_login_end)
  fi
  # Both dates are yyyy-mm-dd once the dots are turned into dashes, so a plain
  # lexicographic compare is a date compare here.
  if [ -n "$lend" ] && [ -n "$lexp" ] && [ "$lexp" != "-" ]; then
    llic_day="${lexp%% *}"
    llogin_day=$(printf '%s' "${lend%% *}" | tr '.' '-')
    if [ "$llogin_day" \< "$llic_day" ]; then
      ldashstale="1"
    fi
  fi

  if ! license_saved; then
    ui_status "Dashboard" WARN "not built yet - item 1 or it builds itself on start"
  elif [ -z "$lend" ]; then
    ui_status "Dashboard" WARN "unreadable - item 1 rebuilds it"
  elif [ -n "$ldashstale" ]; then
    ui_status "Dashboard" WARN "ends $lend - the licence ends later, item 1 rebuilds it"
  else
    ui_status "Dashboard" OK "ready - ends $lend"
  fi

  # 1.8.0: one licence, two verdicts. The agent above answered for the serial; the
  # installed build answers for itself, and it adjudicates with the copy of the agent
  # frozen inside its own bundle. When it refuses what the agent accepts, the build is
  # older than the files on this machine - a thing to update, not a thing to report to
  # support. Only ask when the agent is happy, so a genuinely broken licence costs no
  # extra process start.
  lskew=""
  case "$lstate" in
    ACTIVE|GRACE)
      ldout=$(license_check_saved 2>/dev/null) || true
      ldcode=$(license_field "$ldout" status)
      if [ -n "$ldcode" ] && [ "$(license_field "$ldout" ok)" != "yes" ] &&
         [ "$ldcode" != "$lstate" ]; then
        lskew="$ldcode"
      fi
      ;;
  esac
  if [ -n "$lskew" ]; then
    ui_status "Dashboard" WARN "this build refuses a licence the agent accepts - update it (main menu item 4)"
  fi

  if [ "$lterms" -gt 0 ]; then
    ui_status "Terminal" OK "linked: $lterms MetaTrader folder(s)"
  else
    ui_status "Terminal" WARN "not registered - the Expert cannot read the licence"
  fi

  if agent_timer_installed; then
    ui_status "Refresh" OK "hourly task installed"
  else
    ui_status "Refresh" WARN "not scheduled - item 10 turns it on"
  fi

  # 1.9.0: the two account rows, from the same status answer that produced the state
  # word above. A licence that reads ACTIVE while carrying no account is the exact case
  # B-122 shipped, and until now nothing on this screen said so.
  account_rows "$lout"

  ui_sep
  # A stored refusal outranks everything the lease says. The customer who was refused at
  # the till comes back tomorrow and finds an ACTIVE lease (nothing was spent) and no
  # trace of why - B-124. The Agent keeps the refusal inside device.json and status
  # prints it, so the server's answer survives the process that received it.
  lrefusal=$(license_field "$lout" refusal)
  lrefnote=$(license_field "$lout" refusal_message)
  if [ -n "$lrefusal" ]; then
    case "$lrefusal" in
      ACCOUNT_REQUIRED)
        ui_status "Next step" FAIL "this licence has no trading account on record - register it on your MAPSIM account page, then refresh (item 7); the serial stays on this machine and nothing was spent" ;;
      ACCOUNT_MISMATCH)
        ui_status "Next step" FAIL "the account this licence is bound to is not the one this MetaTrader runs on - check it (item 13) and change it yourself on your account page if you moved; this is not a device problem" ;;
      ACCOUNT_AMBIGUOUS)
        ui_status "Next step" WARN "two MetaTrader folders on this machine report different accounts - pick one (item 13) before activating, or the licence may bind to the wrong number" ;;
    esac
    if [ -n "$lrefnote" ]; then
      ui_row "Refusal note" "$lrefnote" "${YELLOW}$lrefnote${NC}"
    fi
  elif [ ! -f "$AGENT_LEASE" ]; then
    ui_status "Next step" WARN "activate the Expert first - item 4 asks for the serial"
  elif [ "$lstate" = GRACE ]; then
    ui_status "Next step" WARN "the licence has expired - it still works for a few days, renew it now"
  elif [ "$lstate" = DEVICE_MISMATCH ]; then
    ui_status "Next step" FAIL "this computer names a different device than the licence holds - refresh it (item 7) or reactivate (item 4) first, it is usually only the local file. If it keeps saying another machine, the seat was left on an old identity by an earlier build: rebind this computer on your account page (the licence is yours), entering the device id shown under device information"
  elif [ "$lstate" = CLOCK_SKEW ]; then
    ui_status "Next step" FAIL "this computer's clock went backwards since the last licence check - turn on automatic date and time in the operating system, sync the clock, then refresh it (item 7). Nothing on the server is locked"
  elif [ "$lstate" = REVOKED ] || [ "$lstate" = SUSPENDED ] || [ "$lstate" = BANNED_SECURITY ] || [ "$lstate" = BANNED_ADMIN ]; then
    ui_status "Next step" FAIL "the licence server closed this serial (revoked, suspended or banned) - only support can open it again; send the device identity shown under device information"
  elif [ "$lstate" = LEASE_TAMPERED ] || [ "$lstate" = LEASE_MALFORMED ] || [ "$lstate" = UNSUPPORTED_LEASE ] || [ "$lstate" = LEASE_SPAN_VIOLATION ]; then
    ui_status "Next step" FAIL "the licence FILE on this machine is damaged or stale - the licence itself is still active on the website. Refresh it (item 7) to rebuild the local file; this is not a server lock and needs no support"
  elif [ "$lstate" = KEYSTORE_UNREADABLE ]; then
    # Agent 2.3.7's own word: a device key is stored here that this build cannot open,
    # because another build sealed it. Nothing is damaged and nothing is locked.
    ui_status "Next step" WARN "the device key here was sealed by another licence agent build - update the dashboard (main menu item 4), then refresh the licence (item 7); the serial is active on your account page and nothing is locked"
  elif [ "$lstate" != ACTIVE ]; then
    ui_status "Next step" FAIL "the licence is not active - refresh it (item 7), then contact support if it stays red"
  elif [ -n "$lskew" ]; then
    # 1.8.0: agent says ACTIVE, the installed build says otherwise. The build is the
    # older half, so the next step is an update and not a repair of the licence.
    ui_status "Next step" WARN "the installed dashboard answers $lskew while the agent on this machine says ACTIVE - the build is older than the licence files here, so update it (main menu item 4) and start it again; nothing on the licence server is locked"
  elif [ "$lterms" -le 0 ]; then
    ui_status "Next step" WARN "register the MetaTrader folder (item 6) or the Expert reads no licence"
  elif ! license_saved; then
    ui_status "Next step" WARN "build the dashboard login from the same serial (item 1)"
  elif [ -n "$ldashstale" ]; then
    ui_status "Next step" WARN "the dashboard login ends before the licence - rebuild it (item 1)"
  else
    ui_status "Next step" OK "nothing to do - the Expert and the dashboard are ready"
  fi
}


write_wrapper() {
  mkdir -p "$HOME/.local/bin"
  cat > "$WRAPPER" <<EOF
#!/bin/sh
# Mapsim Live Dashboard launcher - loads $ENV_FILE if present.
if [ -f "\$HOME/.config/mapsim-dashboard/mapsim-dashboard.env" ]; then
  set -a
  . "\$HOME/.config/mapsim-dashboard/mapsim-dashboard.env"
  set +a
fi
exec "$BINARY" --bind "\${MAPSIM_DASHBOARD_BIND:-127.0.0.1}" "\$@"
EOF
  chmod +x "$WRAPPER"
}

# Commands live in ~/.local/bin (always writable, no sudo). The PATH block
# below keeps that directory on PATH for future terminals; without it a
# non-root user gets "Mapsim_BOT: command not found".
LOCAL_BIN="$HOME/.local/bin"
PATH_MARKER="# Mapsim BOT: put ~/.local/bin on PATH"

path_has_local_bin() {
  printf '%s' ":$PATH:" | grep -q ":$LOCAL_BIN:"
}

ensure_path() {
  touched=0
  for f in "$HOME/.profile" "$HOME/.bash_profile" "$HOME/.bashrc" "$HOME/.zprofile" "$HOME/.zshrc"; do
    [ -f "$f" ] || continue
    touched=1
    if grep -qF "$PATH_MARKER" "$f" 2>/dev/null; then
      continue
    fi
    {
      echo ""
      echo "$PATH_MARKER"
      echo 'case ":$PATH:" in'
      echo '  *":$HOME/.local/bin:"*) ;;'
      echo '  *) PATH="$HOME/.local/bin:$PATH"; export PATH ;;'
      echo 'esac'
    } >> "$f"
  done
  if [ "$touched" -eq 0 ]; then
    {
      echo "$PATH_MARKER"
      echo 'case ":$PATH:" in'
      echo '  *":$HOME/.local/bin:"*) ;;'
      echo '  *) PATH="$HOME/.local/bin:$PATH"; export PATH ;;'
      echo 'esac'
    } > "$HOME/.profile"
  fi
}

remove_path_block() {
  for f in "$HOME/.profile" "$HOME/.bash_profile" "$HOME/.bashrc" "$HOME/.zprofile" "$HOME/.zshrc"; do
    [ -f "$f" ] || continue
    grep -qF "$PATH_MARKER" "$f" 2>/dev/null || continue
    awk -v m="$PATH_MARKER" '
      $0 == m { skip = 1; next }
      skip == 1 && $0 ~ /^[ \t]*esac[ \t]*$/ { skip = 0; next }
      skip == 1 { next }
      { print }
    ' "$f" > "$f.mapsim-tmp" && mv "$f.mapsim-tmp" "$f"
  done
}

install_command_link() {
  # mapsim-dashboard already lives in ~/.local/bin (write_wrapper); only the
  # Mapsim_BOT command has to be linked there.
  mkdir -p "$LOCAL_BIN"
  ln -sf "$MENU_DEST" "$LOCAL_BIN/$MENU_CMD"
  LINKS=""
  for dir in /usr/local/bin /usr/bin; do
    if [ -d "$dir" ] && [ -w "$dir" ]; then
      ln -sf "$WRAPPER" "$dir/mapsim-dashboard"
      ln -sf "$MENU_DEST" "$dir/$MENU_CMD"
      LINKS="$dir"
      break
    fi
  done
  if [ -z "$LINKS" ]; then
    ensure_path
    if path_has_local_bin; then
      msg_info "commands ready: $MENU_CMD and mapsim-dashboard"
    else
      echo "commands installed in $LOCAL_BIN ($MENU_CMD, mapsim-dashboard)"
      echo "this terminal:  export PATH=\"\$HOME/.local/bin:\$PATH\""
      echo "new terminals already find them."
    fi
  fi
}

remove_command_link() {
  for dir in /usr/local/bin /usr/bin "$LOCAL_BIN"; do
    [ -L "$dir/mapsim-dashboard" ] && rm -f "$dir/mapsim-dashboard"
    [ -L "$dir/$MENU_CMD" ] && rm -f "$dir/$MENU_CMD"
  done
  remove_path_block
}

install_self() {
  # Persist this script outside the app bundle so the Mapsim_BOT symlink
  # survives app updates/reinstalls.
  #
  # The running script is normally the installed copy itself (MENU_DEST, or the
  # Mapsim_BOT symlink to it), so the copy is skipped when both already hold the
  # same bytes: cp answers "are the same file" on GNU, "identical (not copied)"
  # on macOS, and a few implementations truncate the file they are still
  # reading. None of that may look like a failed dashboard update.
  src=$0
  case "$src" in
    */*) : ;;
    *) src=$(command -v "$src" 2>/dev/null || true) ;;
  esac
  mkdir -p "$(dirname "$MENU_DEST")" 2>/dev/null || true
  if [ -n "$src" ] && [ -f "$src" ]; then
    if [ -f "$MENU_DEST" ] && cmp -s "$src" "$MENU_DEST" 2>/dev/null; then
      : # already the installed control center - nothing to copy
    else
      cp -f "$src" "$MENU_DEST" 2>/dev/null || true
      # A truncated or failed copy leaves a broken command behind: check, don't assume.
      if ! cmp -s "$src" "$MENU_DEST" 2>/dev/null; then
        echo "note: the control center could not refresh itself at $MENU_DEST - run install.sh once." >&2
      fi
    fi
  elif [ ! -f "$MENU_DEST" ]; then
    echo "note: no control center copy is available at $MENU_DEST - run install.sh again." >&2
  fi
  chmod +x "$MENU_DEST" 2>/dev/null || true
  if [ "$LEGACY_MENU_DEST" != "$MENU_DEST" ] && [ -f "$LEGACY_MENU_DEST" ]; then
    if [ -n "$src" ] && [ -f "$src" ] && [ "$src" -ef "$LEGACY_MENU_DEST" ] 2>/dev/null; then
      : # running from the old location - leave that file alone
    else
      rm -f "$LEGACY_MENU_DEST" 2>/dev/null || true
    fi
  fi
}

# ---------------------------------------------------------------- dashboard version / updates

normalize_version() {
  v=${1:-}
  v=${v#dashboard-free-v}
  v=${v#dashboard-v}
  printf '%s\n' "$v"
}

# Version of the installed build: the state file written at install time, or the
# binary itself (a windowed Windows build has no stdout, hence the state file).
installed_version() {
  if [ -f "$VERSION_FILE" ]; then
    v=$(tr -d ' \t\r\n' < "$VERSION_FILE" 2>/dev/null || true)
    if [ -n "${v:-}" ]; then
      printf '%s\n' "$v"
      return 0
    fi
  fi
  if [ -x "$BINARY" ]; then
    v=$("$BINARY" --version 2>/dev/null | head -n 1 | grep -o '[0-9][0-9.]*' | head -n 1 || true)
    if [ -n "${v:-}" ]; then
      printf '%s\n' "$v"
      return 0
    fi
  fi
  return 1
}

# Newest licensed release tag, cached so the menu starts fast. --force skips the
# cache: a check the user asked for must see today's release.
latest_version() {
  force=0
  [ "${1:-}" = "--force" ] && force=1
  now=$(date +%s 2>/dev/null || echo 0)
  if [ "$force" -eq 0 ] && [ -f "$UPDATE_CACHE_FILE" ]; then
    ts=$(cut -d' ' -f1 "$UPDATE_CACHE_FILE" 2>/dev/null || true)
    tag=$(cut -d' ' -f2 "$UPDATE_CACHE_FILE" 2>/dev/null || true)
    case "${ts:-}" in ''|*[!0-9]*) ts=0 ;; esac
    age=$((now - ts))
    if [ -n "${tag:-}" ] && [ "$ts" -gt 0 ] && [ "$age" -ge 0 ] && [ "$age" -lt "$UPDATE_CACHE_TTL" ]; then
      normalize_version "$tag"
      return 0
    fi
  fi
  raw=$(curl -fsSL --max-time "$UPDATE_HTTP_TIMEOUT" \
    "https://api.github.com/repos/$REPO/releases?per_page=50" 2>/dev/null || true)
  tag=$(printf '%s\n' "$raw" | grep -o '"tag_name": *"dashboard-v[0-9][^"]*"' | head -n 1 \
    | sed 's/.*"\(dashboard-v[^"]*\)"/\1/' || true)
  if [ -z "${tag:-}" ]; then
    # The network failed: a stale tag is still a better answer than none.
    if [ -f "$UPDATE_CACHE_FILE" ]; then
      stale=$(cut -d' ' -f2 "$UPDATE_CACHE_FILE" 2>/dev/null || true)
      if [ -n "${stale:-}" ]; then
        normalize_version "$stale"
        return 0
      fi
    fi
    return 1
  fi
  mkdir -p "$CONFIG_DIR" 2>/dev/null || true
  printf '%s %s\n' "$now" "$tag" > "$UPDATE_CACHE_FILE" 2>/dev/null || true
  normalize_version "$tag"
}

# True when version A is newer than version B.
version_gt() {
  awk -v a="$1" -v b="$2" 'BEGIN {
    na = split(a, A, "."); nb = split(b, B, ".");
    n = (na > nb ? na : nb);
    for (i = 1; i <= n; i++) {
      x = (i <= na ? A[i] : 0) + 0; y = (i <= nb ? B[i] : 0) + 0;
      if (x > y) exit 0;
      if (x < y) exit 1;
    }
    exit 1;
  }'
}

# ---------------------------------------------------------------- control center self-refresh

# Version of a menu file, or empty when it predates the MENU_VERSION marker.
menu_version_of() {
  sed -n 's/^MENU_VERSION=//p' "$1" 2>/dev/null | head -n 1 | tr -d ' \r' || true
}

# install.sh runs once and a dashboard update never touches this file, so without
# this the control center would stay at whatever version was downloaded the first
# time and every later fix to the menu itself would never reach an existing
# install. The download only replaces the installed copy when it is a complete,
# syntactically valid, strictly newer menu - and it is moved into place, never
# copied over the file this shell is still reading.
refresh_menu_self() {
  [ -n "${MENU_URL:-}" ] || return 0
  dest="$MENU_DEST"
  tmp="$dest.new.$$"
  if ! curl -fsSL --max-time "$UPDATE_HTTP_TIMEOUT" -o "$tmp" "$(pinned_url 'Dashboard_Release/mapsim-menu.sh')" 2>/dev/null; then
    rm -f "$tmp" 2>/dev/null || true
    return 0
  fi
  remote=$(menu_version_of "$tmp")
  # An error page or a half-downloaded file is not a menu.
  if [ -z "${remote:-}" ] || ! grep -q '^install_self()' "$tmp" 2>/dev/null; then
    rm -f "$tmp" 2>/dev/null || true
    return 0
  fi
  # Published, so the Versions block can show it even when this file stays.
  MENU_REMOTE_VERSION="$remote"
  local_v=$(menu_version_of "$dest")
  [ -z "${local_v:-}" ] && local_v=0.0.0
  if ! version_gt "$remote" "$local_v"; then
    rm -f "$tmp" 2>/dev/null || true
    return 0
  fi
  if ! sh -n "$tmp" 2>/dev/null; then
    rm -f "$tmp" 2>/dev/null || true
    return 0
  fi
  mkdir -p "$(dirname "$dest")" 2>/dev/null || true
  if mv -f "$tmp" "$dest" 2>/dev/null; then
    chmod +x "$dest" 2>/dev/null || true
    echo "control center updated to $remote - it is used from the next start."
  else
    rm -f "$tmp" 2>/dev/null || true
  fi
}

update_policy() {
  p=""
  if [ -f "$UPDATE_POLICY_FILE" ]; then
    p=$(tr -d ' \t\r\n' < "$UPDATE_POLICY_FILE" 2>/dev/null || true)
  fi
  case "${p:-}" in
    auto|notify|off) printf '%s\n' "$p" ;;
    *) printf 'notify\n' ;;
  esac
}

set_update_policy() {
  mkdir -p "$CONFIG_DIR"
  printf '%s\n' "$1" > "$UPDATE_POLICY_FILE"
}

update_refresh() {
  force=0
  [ "${1:-}" = "--force" ] && force=1
  UPDATE_INSTALLED=$(installed_version || true)
  if [ "$force" -eq 1 ]; then
    UPDATE_LATEST=$(latest_version --force || true)
  else
    UPDATE_LATEST=$(latest_version || true)
  fi
  UPDATE_AVAILABLE=0
  if [ -n "${UPDATE_LATEST:-}" ] && [ -n "${UPDATE_INSTALLED:-}" ] \
     && version_gt "$UPDATE_LATEST" "$UPDATE_INSTALLED"; then
    UPDATE_AVAILABLE=1
    return 0
  fi
  # "Nothing new" is the one answer the cache cannot be trusted for: it may have
  # been written before the release that is now on GitHub.
  if [ "$force" -eq 0 ] && [ -n "${UPDATE_INSTALLED:-}" ]; then
    fresh=$(latest_version --force || true)
    if [ -n "${fresh:-}" ]; then
      UPDATE_LATEST="$fresh"
      if version_gt "$UPDATE_LATEST" "$UPDATE_INSTALLED"; then UPDATE_AVAILABLE=1; fi
    fi
  fi
}

update_check_now() {
  update_refresh --force
  if [ -z "${UPDATE_LATEST:-}" ]; then
    msg_problem "could not reach GitHub (offline or rate limited)."
  elif [ "$UPDATE_AVAILABLE" -eq 1 ]; then
    msg_warn "update available: $UPDATE_INSTALLED -> $UPDATE_LATEST (menu 4 installs it)"
  elif [ -n "${UPDATE_INSTALLED:-}" ]; then
    msg_ok "dashboard is up to date ($UPDATE_INSTALLED)."
  else
    msg_info "latest release: $UPDATE_LATEST (the dashboard is not installed yet)."
  fi
}

# Runs once per menu session; honours the stored policy.
update_startup() {
  refresh_menu_self
  policy=$(update_policy)
  [ "$policy" = "off" ] && return 0
  # Forced: acting on a cached tag is how a release published minutes ago stays
  # invisible for hours.
  update_refresh --force
  if [ "$policy" = "auto" ]; then
    did=0
    if [ -n "${UPDATE_LATEST:-}" ] && [ "$UPDATE_AVAILABLE" -eq 1 ]; then
      echo ""
      msg_warn "automatic update: $UPDATE_INSTALLED -> $UPDATE_LATEST"
      WANT_VERSION="dashboard-v$UPDATE_LATEST"
      download_and_install
      unset WANT_VERSION
      update_refresh --force
      did=1
    fi
    # The Expert has its own release line, so it is checked even when the
    # dashboard was already current: a build published today must reach the chart
    # without anyone pressing anything.
    ea_before=$(ea_installed_version)
    ea_auto_update || true
    ea_after=$(ea_installed_version)
    if [ "$ea_before" != "$ea_after" ]; then
      did=1
      echo "the Expert was replaced - restart MetaTrader 5 and attach it again (Experts/$EA_SUBFOLDER)."
    fi
    if [ "$did" -eq 1 ] && [ -t 0 ]; then
      printf '%s' "press Enter to open the menu..."
      IFS= read -r _ || true
      echo ""
    fi
    return 0
  fi
  if [ -n "${UPDATE_LATEST:-}" ] && [ "$UPDATE_AVAILABLE" -eq 1 ]; then
    echo ""
    msg_warn "dashboard update available: $UPDATE_INSTALLED -> $UPDATE_LATEST (menu 4 installs it)"
  fi
  ea_cur=$(ea_installed_version)
  ea_latest=$(ea_latest_version --force)
  if [ -n "${ea_latest:-}" ] && [ "$ea_latest" != "$ea_cur" ]; then
    echo ""
    msg_warn "Expert update available: ${ea_cur:-not installed} -> $ea_latest (menu 9 installs it)"
  fi
}

# Append to a small log so an unattended update leaves a trace.
update_log() {
  mkdir -p "$CONFIG_DIR" 2>/dev/null || true
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$UPDATE_LOG_FILE" 2>/dev/null || true
  size=$(wc -c < "$UPDATE_LOG_FILE" 2>/dev/null | tr -d ' ')
  case "${size:-}" in ''|*[!0-9]*) size=0 ;; esac
  if [ "$size" -gt 65536 ]; then
    tail -n 200 "$UPDATE_LOG_FILE" > "$UPDATE_LOG_FILE.tmp" 2>/dev/null \
      && mv -f "$UPDATE_LOG_FILE.tmp" "$UPDATE_LOG_FILE" 2>/dev/null || true
  fi
}

# Non-interactive update pass used by the timer (Mapsim_BOT --auto-update).
# It never asks anything, so it is safe to run from cron/systemd.
auto_update_run() {
  policy=$(update_policy)
  if [ "$policy" != "auto" ]; then
    update_log "policy=$policy - no automatic update."
    return 0
  fi
  # The cached tags would hide a release published since the last check.
  rm -f "$UPDATE_CACHE_FILE" "$EA_CACHE_FILE" 2>/dev/null || true
  refresh_menu_self
  rc=0
  if is_installed; then
    update_refresh
    if [ -z "${UPDATE_LATEST:-}" ]; then
      update_log "check failed (GitHub unreachable or rate limited)."
      rc=1
    elif [ "$UPDATE_AVAILABLE" -eq 1 ]; then
      update_log "update available: $UPDATE_INSTALLED -> $UPDATE_LATEST; installing."
      WANT_VERSION="dashboard-v$UPDATE_LATEST"
      if download_and_install >> "$UPDATE_LOG_FILE" 2>&1; then
        unset WANT_VERSION
        new=$(installed_version || true)
        update_log "installed $UPDATE_LATEST (version file: ${new:-unknown})."
      else
        unset WANT_VERSION
        update_log "install of $UPDATE_LATEST failed - see the lines above."
        rc=1
      fi
    else
      update_log "up to date ($UPDATE_INSTALLED)."
    fi
  else
    update_log "dashboard is not installed - nothing to update."
  fi
  # The Expert is updated on its own line: an unattended machine needs the new
  # build in Experts even when the dashboard had nothing to install.
  ea_auto_update >> "$UPDATE_LOG_FILE" 2>&1 || true
  return $rc
}

# ---------------------------------------------------------------- update timer

update_timer_dir() {
  [ "$OS" = "Linux" ] || return 1
  if [ "$(id -u)" -eq 0 ]; then
    printf '%s\n' "/etc/systemd/system"
  else
    printf '%s\n' "$HOME/.config/systemd/user"
  fi
}

update_timer_installed() {
  if [ "$OS" = "Darwin" ]; then
    [ -f "$HOME/Library/LaunchAgents/$LABEL.update.plist" ]
    return
  fi
  dir=$(update_timer_dir) || return 1
  [ -f "$dir/$UPDATE_TIMER_NAME.timer" ]
}

update_timer_remove() {
  if [ "$OS" = "Darwin" ]; then
    plist="$HOME/Library/LaunchAgents/$LABEL.update.plist"
    [ -f "$plist" ] || return 0
    launchctl bootout "gui/$(id -u)" "$plist" >/dev/null 2>&1 || true
    rm -f "$plist"
    return 0
  fi
  [ "$OS" = "Linux" ] || return 0
  dir=$(update_timer_dir) || return 0
  [ -f "$dir/$UPDATE_TIMER_NAME.timer" ] || return 0
  if [ "$(id -u)" -eq 0 ]; then
    systemctl disable --now "$UPDATE_TIMER_NAME.timer" >/dev/null 2>&1 || true
    rm -f "$dir/$UPDATE_TIMER_NAME.timer" "$dir/$UPDATE_TIMER_NAME.service"
    systemctl daemon-reload >/dev/null 2>&1 || true
  else
    systemctl --user disable --now "$UPDATE_TIMER_NAME.timer" >/dev/null 2>&1 || true
    rm -f "$dir/$UPDATE_TIMER_NAME.timer" "$dir/$UPDATE_TIMER_NAME.service"
    systemctl --user daemon-reload >/dev/null 2>&1 || true
  fi
}

# Policy=auto keeps a background check that runs the update pass every hour, so
# a release is installed even when nobody opens the menu on that machine.
update_timer_sync() {
  policy=$(update_policy)
  if [ "$policy" != "auto" ] || ! is_installed; then
    update_timer_remove
    return 0
  fi
  if [ "$OS" = "Darwin" ]; then
    plist="$HOME/Library/LaunchAgents/$LABEL.update.plist"
    mkdir -p "$HOME/Library/LaunchAgents"
    cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$LABEL.update</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/sh</string>
    <string>$MENU_DEST</string>
    <string>--auto-update</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>HOME</key>
    <string>$HOME</string>
  </dict>
  <key>RunAtLoad</key>
  <false/>
  <key>StartInterval</key>
  <integer>3600</integer>
  <key>StandardOutPath</key>
  <string>$UPDATE_LOG_FILE</string>
  <key>StandardErrorPath</key>
  <string>$UPDATE_LOG_FILE</string>
</dict>
</plist>
EOF
    launchctl bootout "gui/$(id -u)" "$plist" >/dev/null 2>&1 || true
    launchctl bootstrap "gui/$(id -u)" "$plist" >/dev/null 2>&1 || true
    msg_info "automatic update: an hourly launchd check installs new releases."
    msg_info "log: $UPDATE_LOG_FILE"
    return 0
  fi
  if [ "$OS" != "Linux" ]; then
    return 0
  fi
  if ! command -v systemctl >/dev/null 2>&1; then
    msg_problem "systemd is not available here; automatic updates run only when the menu starts."
    return 0
  fi
  dir=$(update_timer_dir) || return 0
  mkdir -p "$dir" 2>/dev/null || return 0
  cat > "$dir/$UPDATE_TIMER_NAME.service" <<EOF
[Unit]
Description=Mapsim dashboard automatic update
After=network-online.target

[Service]
Type=oneshot
ExecStart=/bin/sh "$MENU_DEST" --auto-update
EOF
  cat > "$dir/$UPDATE_TIMER_NAME.timer" <<EOF
[Unit]
Description=Mapsim dashboard update check

[Timer]
OnBootSec=2min
OnUnitActiveSec=1h
Persistent=true

[Install]
WantedBy=timers.target
EOF
  if [ "$(id -u)" -eq 0 ]; then
    systemctl daemon-reload >/dev/null 2>&1 || true
    systemctl enable --now "$UPDATE_TIMER_NAME.timer" >/dev/null 2>&1 || true
  else
    systemctl --user daemon-reload >/dev/null 2>&1 || true
    systemctl --user enable --now "$UPDATE_TIMER_NAME.timer" >/dev/null 2>&1 || true
    linger=$(loginctl show-user "$USER" -p Linger --value 2>/dev/null || true)
    if [ "$linger" != "yes" ]; then
      msg_problem "run 'sudo loginctl enable-linger $USER' so the update timer also runs after logout."
    fi
  fi
  msg_info "automatic update: an hourly timer checks GitHub and installs new releases."
  msg_info "log: $UPDATE_LOG_FILE"
}

menu_update_policy() {
  while true; do
    if [ -t 1 ]; then clear; fi
    cur=$(update_policy)
    echo ""
    echo "Mapsim updates"
    echo "  current policy: $cur"
    echo "  applies to: the dashboard, the Expert Advisor and the menu itself"
    if [ "$cur" = "auto" ]; then
      if update_timer_installed; then
        echo "  hourly background check: installed"
      else
        echo "  hourly background check: not installed"
      fi
    fi
    echo ""
    echo "  1) notify - check when the menu starts and tell me (default)"
    echo "  2) auto   - install a new version automatically, at menu start and every hour"
    echo "  3) off    - never check for updates"
    echo "  4) check now"
    a=$(ask "choose 1-4 (0 = back)")
    if wants_back "$a"; then
      echo "back to the main menu."
      return
    fi
    case "$a" in
      1) set_update_policy notify; update_timer_remove; echo "policy: notify." ;;
      2)
        set_update_policy auto
        echo "policy: auto - new releases install themselves; no menu needs to stay open."
        update_timer_sync
        ;;
      3) set_update_policy off; update_timer_remove; echo "policy: off." ;;
      4) update_check_now ;;
      *) echo "please choose 1-4." ;;
    esac
    printf '%s' "press Enter to continue..."
    IFS= read -r _ || { echo ""; return; }
  done
}

# ---------------------------------------------------------------- install

detect_version() {
  if [ -n "${WANT_VERSION:-}" ]; then
    printf '%s\n' "$WANT_VERSION"
    return
  fi
  latest=$(curl -fsSL "https://api.github.com/repos/$REPO/releases?per_page=50" 2>/dev/null \
    | grep -o '"tag_name": *"dashboard-v[^"]*"' \
    | head -n 1 \
    | sed 's/.*"\(dashboard-v[^"]*\)"/\1/') || true
  if [ -n "${latest:-}" ]; then
    printf '%s\n' "$latest"
  else
    printf '%s\n' "$FALLBACK_VERSION"
  fi
}

asset_name() {
  case "$OS" in
    Darwin)
      case "$ARCH" in
        arm64) echo "MapsimDashboard-macos-arm64.zip" ;;
        x86_64) echo "MapsimDashboard-macos-x64.zip" ;;
        *) echo "" ;;
      esac
      ;;
    Linux)
      case "$ARCH" in
        x86_64|amd64) echo "MapsimDashboard-linux-x64.tar.gz" ;;
        *) echo "" ;;
      esac
      ;;
  esac
}

download_and_install() {
  asset=$(asset_name)
  if [ -z "$asset" ]; then
    echo "error: unsupported system: $OS $ARCH" >&2
    return 1
  fi
  version=$(detect_version)
  # Never replace a newer build with an older one: a failed lookup must not
  # silently downgrade the dashboard.
  plain=$(normalize_version "$version")
  current=$(installed_version || true)
  if [ -n "${current:-}" ] && ! version_gt "$plain" "$current"; then
    if [ ! -t 0 ]; then
      echo "refusing to install $plain over the newer $current." >&2
      return 1
    fi
    msg_warn "version $current is already installed - reinstall $plain anyway? (y/n)"
    answer=""
    IFS= read -r answer || true
    case "$answer" in
      y|Y|yes|Yes|YES|بله|بلی|بلي|آره|اره) ;;
      *) echo "nothing was changed."; return 0 ;;
    esac
  fi
  base="https://github.com/$REPO/releases/download/$version"
  echo "installing $version ($asset) ..."
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' INT TERM
  curl -fsSL --retry 3 --retry-delay 2 -o "$tmp/$asset" "$base/$asset" || { rm -rf "$tmp"; return 1; }
  curl -fsSL --retry 3 --retry-delay 2 -o "$tmp/$asset.sha256" "$base/$asset.sha256" || { rm -rf "$tmp"; return 1; }
  if command -v sha256sum >/dev/null 2>&1; then
    (cd "$tmp" && sha256sum -c "$asset.sha256") || { rm -rf "$tmp"; return 1; }
  else
    (cd "$tmp" && shasum -a 256 -c "$asset.sha256") || { rm -rf "$tmp"; return 1; }
  fi
  # Copy the menu out before APP_ROOT is replaced: on older installs the running
  # script lived inside it and would be gone by the time install_self reads $0.
  install_self
  had_service=0
  if service_installed && service_active; then had_service=1; fi
  # A dashboard started by hand (menu 2) has nothing that brings it back after
  # the stop below, so remember it or the update leaves the user without one.
  was_running=0
  if [ -n "$(dashboard_pid)" ]; then was_running=1; fi
  stop_dashboard --force >/dev/null 2>&1 || true
  if [ "$OS" = "Darwin" ]; then
    mkdir -p "$HOME/Applications"
    rm -rf "$APP_ROOT"
    unzip -q "$tmp/$asset" -d "$HOME/Applications"
    xattr -dr com.apple.quarantine "$APP_ROOT" 2>/dev/null || true
  else
    rm -rf "$APP_ROOT"
    mkdir -p "$APP_ROOT"
    tar -xzf "$tmp/$asset" -C "$APP_ROOT"
    chmod +x "$BINARY"
    mkdir -p "$HOME/.local/share/applications"
    cat > "$HOME/.local/share/applications/mapsim-dashboard.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Mapsim Live Dashboard
Comment=Read-only MetaTrader 5 dashboard
Exec=$WRAPPER
Terminal=false
Categories=Finance;
EOF
  fi
  rm -rf "$tmp"
  trap - INT TERM
  mkdir -p "$CONFIG_DIR"
  normalize_version "$version" > "$VERSION_FILE"
  write_wrapper
  install_command_link
  echo "installed: $APP_ROOT ($(normalize_version "$version"))"
  update_timer_sync
  if [ "$had_service" -eq 1 ]; then
    service_start
    echo "auto-start service restarted with the new version."
  elif [ "$was_running" -eq 1 ]; then
    bind=$(current_bind)
    [ -z "$bind" ] && bind="127.0.0.1"
    echo "starting the updated dashboard again ..."
    start_dashboard "$bind" "$(current_port)" || true
  fi
}

# ---------------------------------------------------------------- service

service_installed() {
  case "$OS" in
    Darwin) [ -f "$HOME/Library/LaunchAgents/$LABEL.plist" ] ;;
    Linux)
      if [ "$(id -u)" -eq 0 ]; then
        [ -f "/etc/systemd/system/$SERVICE_NAME" ]
      else
        [ -f "$HOME/.config/systemd/user/$SERVICE_NAME" ]
      fi
      ;;
  esac
}

service_active() {
  case "$OS" in
    Darwin)
      launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1
      ;;
    Linux)
      unit_cmd is-active --quiet 2>/dev/null
      ;;
  esac
}

# Run a systemctl action against the dashboard unit, as root or as the user.
unit_cmd() {
  if [ "$(id -u)" -eq 0 ]; then
    systemctl "$@" "$SERVICE_NAME"
  else
    systemctl --user "$@" "$SERVICE_NAME"
  fi
}

# True when the service currently has a live process (for display).
service_running() {
  case "$OS" in
    Darwin) launchctl print "gui/$(id -u)/$LABEL" 2>/dev/null | grep -q 'state = running' ;;
    Linux) unit_cmd is-active --quiet 2>/dev/null ;;
  esac
}

# Will the service start by itself at the next boot/login?
service_enabled() {
  case "$OS" in
    Darwin)
      [ -f "$HOME/Library/LaunchAgents/$LABEL.plist" ] || return 1
      if launchctl print-disabled "gui/$(id -u)" 2>/dev/null | grep -q "\"$LABEL\" => disabled"; then
        return 1
      fi
      return 0
      ;;
    Linux)
      unit_cmd is-enabled --quiet 2>/dev/null
      ;;
  esac
}

service_start() {
  case "$OS" in
    Darwin)
      if launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1; then
        launchctl kickstart "gui/$(id -u)/$LABEL" >/dev/null 2>&1
      else
        launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/$LABEL.plist" >/dev/null 2>&1
      fi
      ;;
    Linux)
      unit_cmd start
      ;;
  esac
}

# Stop for now, keep the unit/task/agent installed so it returns at boot/login.
service_stop() {
  case "$OS" in
    Darwin)
      launchctl bootout "gui/$(id -u)" "$HOME/Library/LaunchAgents/$LABEL.plist" >/dev/null 2>&1 || true
      ;;
    Linux)
      unit_cmd stop
      ;;
  esac
}

service_restart() {
  case "$OS" in
    Darwin)
      launchctl kickstart -k "gui/$(id -u)/$LABEL" >/dev/null 2>&1
      ;;
    Linux)
      unit_cmd restart
      ;;
  esac
}

service_enable() {
  case "$OS" in
    Darwin)
      launchctl enable "gui/$(id -u)/$LABEL" >/dev/null 2>&1
      ;;
    Linux)
      unit_cmd enable
      ;;
  esac
}

service_disable() {
  case "$OS" in
    Darwin)
      launchctl disable "gui/$(id -u)/$LABEL" >/dev/null 2>&1
      ;;
    Linux)
      unit_cmd disable
      ;;
  esac
}

service_manager_label() {
  case "$OS" in
    Darwin) echo "launchd LaunchAgent ($HOME/Library/LaunchAgents/$LABEL.plist), restarts on failure" ;;
    Linux)
      if [ "$(id -u)" -eq 0 ]; then
        echo "systemd unit /etc/systemd/system/$SERVICE_NAME, restarts on failure (5s)"
      else
        echo "systemd user unit ~/.config/systemd/user/$SERVICE_NAME, restarts on failure (5s)"
      fi
      ;;
  esac
}

service_install() {
  # One dashboard only: the unit/task starts immediately, so a manually started
  # instance would fight for the port.
  if [ -n "$(dashboard_pid)" ] && ! service_active; then
    echo "stopping the manually started dashboard - the service will run it."
    stop_dashboard --force >/dev/null 2>&1 || true
  fi
  svc_port=$(current_port)
  case "$OS" in
    Darwin)
      plist="$HOME/Library/LaunchAgents/$LABEL.plist"
      mkdir -p "$HOME/Library/LaunchAgents"
      cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>$WRAPPER</string>
    <string>--no-browser</string>
    <string>--port</string>
    <string>$svc_port</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>HOME</key>
    <string>$HOME</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <dict>
    <key>SuccessfulExit</key>
    <false/>
  </dict>
  <key>ThrottleInterval</key>
  <integer>10</integer>
  <key>StandardOutPath</key>
  <string>$LOG_FILE</string>
  <key>StandardErrorPath</key>
  <string>$LOG_FILE</string>
  <key>WorkingDirectory</key>
  <string>$HOME</string>
</dict>
</plist>
EOF
      launchctl bootout "gui/$(id -u)" "$plist" 2>/dev/null || true
      launchctl enable "gui/$(id -u)/$LABEL" 2>/dev/null || true
      launchctl bootstrap "gui/$(id -u)" "$plist"
      ;;
    Linux)
      unit_head="[Unit]
Description=Mapsim Live Dashboard (read-only MT5 dashboard)
After=network-online.target
Wants=network-online.target
# Automatic restarts are capped; the service never spins forever.
StartLimitIntervalSec=60
StartLimitBurst=5

[Service]
Type=simple
EnvironmentFile=-$ENV_FILE
ExecStart=$WRAPPER --no-browser --port $svc_port
Restart=on-failure
RestartSec=5

[Install]"
      if [ "$(id -u)" -eq 0 ]; then
        unit="/etc/systemd/system/$SERVICE_NAME"
        printf '%s\nWantedBy=multi-user.target\n' "$unit_head" > "$unit"
        systemctl daemon-reload
        systemctl enable --now "$SERVICE_NAME"
      else
        unit="$HOME/.config/systemd/user/$SERVICE_NAME"
        mkdir -p "$HOME/.config/systemd/user"
        printf '%s\nWantedBy=default.target\n' "$unit_head" > "$unit"
        systemctl --user daemon-reload
        systemctl --user enable --now "$SERVICE_NAME"
        loginctl enable-linger "$USER" >/dev/null 2>&1 || \
          echo "note: run 'sudo loginctl enable-linger $USER' so the service survives logout"
      fi
      ;;
  esac
  mkdir -p "$CONFIG_DIR"
  echo "$svc_port" > "$PORT_FILE"
  update_timer_sync
}

service_remove() {
  update_timer_remove
  case "$OS" in
    Darwin)
      plist="$HOME/Library/LaunchAgents/$LABEL.plist"
      launchctl bootout "gui/$(id -u)" "$plist" 2>/dev/null || true
      rm -f "$plist"
      ;;
    Linux)
      if [ "$(id -u)" -eq 0 ]; then
        if [ -f "/etc/systemd/system/$SERVICE_NAME" ]; then
          systemctl disable --now "$SERVICE_NAME" 2>/dev/null || true
          rm -f "/etc/systemd/system/$SERVICE_NAME"
          systemctl daemon-reload
        fi
      else
        unit="$HOME/.config/systemd/user/$SERVICE_NAME"
        if [ -f "$unit" ]; then
          systemctl --user disable --now "$SERVICE_NAME" 2>/dev/null || true
          rm -f "$unit"
          systemctl --user daemon-reload
        fi
      fi
      ;;
  esac
}

# ---------------------------------------------------------------- dashboard

# stop_dashboard [ask|--force]
# Stops every process of the dashboard (bootloader parent and child). When the
# auto-start service is running it is stopped too, otherwise systemd/launchd
# would start the dashboard again seconds later. "ask" (the menu 3 default)
# asks first; --force is used by --stop, updates and restarts.
stop_dashboard() {
  mode=${1:-ask}
  managed=0
  if service_installed && service_active; then managed=1; fi
  if [ "$managed" -eq 1 ] && [ "$mode" != "--force" ]; then
    a=$(ask_default "y" "the dashboard runs from the auto-start service - stop the service too? (y/n)")
    if [ "$a" != "y" ] && [ "$a" != "Y" ]; then
      echo "cancelled - the dashboard was not stopped."
      return 1
    fi
  fi
  if [ "$managed" -eq 1 ]; then
    service_stop
    echo "auto-start service stopped (it starts again at the next boot/login; menu 6 removes it)."
  fi
  pids=$(dashboard_pids)
  if [ -z "$pids" ]; then
    rm -f "$PID_FILE"
    [ "$managed" -eq 0 ] && echo "the dashboard is not running."
    trim_logs
    return 0
  fi
  pid_list=""
  for p in $pids; do
    pid_list="$pid_list $p"
    kill "$p" 2>/dev/null || true
  done
  i=0
  while [ "$i" -lt 10 ]; do
    alive=""
    for p in $pids; do
      process_alive "$p" && alive="$alive $p"
    done
    [ -z "$alive" ] && break
    sleep 1
    i=$((i + 1))
  done
  # Escalate, and re-scan in case the bootloader left a fresh child behind.
  for p in $pids $(dashboard_pids); do
    process_alive "$p" && kill -9 "$p" 2>/dev/null || true
  done
  rm -f "$PID_FILE"
  port=$(current_port)
  i=0
  while port_listening "$port" && [ "$i" -lt 5 ]; do
    sleep 1
    i=$((i + 1))
  done
  echo "dashboard stopped (pids:$pid_list)."
  if port_listening "$port"; then
    echo "note: port $port is still used by another program."
  fi
  trim_logs
  return 0
}

# start_dashboard <bind> <port>
start_dashboard() {
  bind="$1"
  port="$2"
  if [ -n "$(dashboard_pid)" ]; then
    echo "the dashboard is already running (pid $(dashboard_pid))."
    return 0
  fi
  if ! license_ready; then
    echo "error: a valid Mapsim license is required - the dashboard was not started." >&2
    echo "open menu 13 (License) and enter or fix the license." >&2
    return 1
  fi
  if service_installed; then
    if service_active; then
      # A loaded service whose process is gone: stop it so it cannot race us.
      service_stop
      echo "note: the auto-start service was stopped for this manual start (it starts again at the next boot/login)."
    else
      echo "note: the auto-start service is installed and will start the dashboard again at the next boot/login (menu 6 removes it)."
    fi
  fi
  if port_listening "$port"; then
    echo "error: port $port is already used by another program." >&2
    return 1
  fi
  write_env_file "$bind"
  snap=$(current_snapshot)
  if [ -z "$snap" ] || [ ! -f "$snap" ]; then
    echo "warning: no Mapsim snapshot was found in any MT5 folder."
    echo "         start MT5 with the Expert loaded, or set the file in menu 12."
  fi
  mkdir -p "$CONFIG_DIR"
  # Keep the log small: only the newest startup lines are worth keeping.
  trim_logs
  nohup "$WRAPPER" --no-browser --port "$port" >>"$LOG_FILE" 2>&1 &
  echo $! > "$PID_FILE"
  i=0
  while [ "$i" -lt 20 ]; do
    if [ -n "$(dashboard_pid)" ] && dashboard_up "$port"; then
      echo "$port" > "$PORT_FILE"
      echo "dashboard is up:"
      echo "  local   : http://127.0.0.1:$port/"
      if [ "$bind" = "0.0.0.0" ]; then
        echo "  remote  : $(access_url)"
        echo "  access  : the link above already carries the access key - open it as it is."
        echo "  firewall: allow TCP $port first, or the link will not open."
      fi
      return 0
    fi
    sleep 1
    i=$((i + 1))
  done
  echo "error: the dashboard did not answer on port $port; see $LOG_FILE" >&2
  tail -n 5 "$LOG_FILE" 2>/dev/null | sed 's/^/  /' >&2
  return 1
}

show_status() {
  echo "system    : $OS $ARCH"
  if is_installed; then
    echo "app       : installed ($APP_ROOT)"
  else
    echo "app       : not installed"
  fi
  ver=$(installed_version || true)
  latest=$(latest_version || true)
  # The three parts of the product answer one question, so they are printed as one
  # block: what is installed and what GitHub publishes for each of them.
  upd=0
  version_row "$ver" "$latest"
  echo "versions  : dashboard  $VR_TEXT"
  [ "$VR_KIND" = "update" ] && upd=$((upd + 1))
  version_row "$MENU_VERSION" "${MENU_REMOTE_VERSION:-}"
  echo "            menu       $VR_TEXT"
  [ "$VR_KIND" = "update" ] && upd=$((upd + 1))
  version_row "$(ea_installed_version)" "$(ea_latest_version)"
  echo "            expert     $VR_TEXT"
  [ "$VR_KIND" = "update" ] && upd=$((upd + 1))
  if [ "$upd" -gt 0 ]; then
    echo "            $upd part(s) can be updated - open the menu and press U"
  fi
  echo "policy    : $(update_policy) (hourly timer: $(if update_timer_installed; then echo installed; else echo 'not installed'; fi))"
  pid=$(dashboard_pid)
  if [ -n "$pid" ]; then
    echo "dashboard : RUNNING (pid $pid)"
  else
    echo "dashboard : stopped"
  fi
  p=$(current_port)
  if dashboard_up "$p"; then
    echo "port $p   : dashboard answering (HTTP $(http_code "$p"))"
  elif port_listening "$p"; then
    echo "port $p   : busy (another program)"
  else
    echo "port $p   : free"
  fi
  bind=$(current_bind)
  [ -n "$bind" ] && echo "bind      : $bind" || echo "bind      : 127.0.0.1 (default)"
  echo "url       : $(access_url)"
  if service_installed; then
    if service_enabled; then sen="enabled"; else sen="disabled"; fi
    if service_running; then
      echo "service   : installed, $sen, RUNNING"
    else
      echo "service   : installed, $sen, stopped"
    fi
  else
    echo "service   : not installed"
  fi
  echo "disk      : $(disk_summary)"
  snap=$(current_snapshot)
  [ -z "$snap" ] && snap=$(find_snapshot)
  if [ -n "$snap" ]; then
    if [ -f "$snap" ]; then
      echo "snapshot  : $snap ($(file_age "$snap"))"
    else
      echo "snapshot  : $snap (MISSING - menu 12 to change)"
    fi
  else
    echo "snapshot  : not found (no MQL5/Files/MapsimLive/snapshot.json - menu 12)"
  fi
  if ! license_saved; then
    echo "license   : not set (menu 13 - required to start)"
  elif ! license_supported; then
    echo "license   : saved (the installed build is too old - menu 4)"
  else
    out=$(license_check_saved)
    lstatus=$(license_field "$out" status)
    luser=$(license_field "$out" user)
    lexp=$(license_field "$out" expiry)
    if [ "$lstatus" = "ACTIVE" ]; then
      echo "license   : ACTIVE - $luser, expires $lexp"
    else
      echo "license   : $lstatus ($(license_field "$out" message)) - dashboard will not start"
    fi
  fi
  echo "expert    : $(agent_summary) (menu 13)"
}

ask_default() {
  # ask_default <default> <prompt>
  d="$1"; p="$2"
  a=$(ask "$p [$d]")
  [ -n "$a" ] && echo "$a" || echo "$d"
}

# Every submenu prompt accepts 0 (or b/back/q) to leave the submenu and go
# back to the main menu without changing anything.
wants_back() {
  case "$1" in
    0|0\)|b|B|back|BACK|Back|q|Q|quit|QUIT) return 0 ;;
  esac
  return 1
}

# ---------------------------------------------------------------- expert advisor

EA_STATE="$CONFIG_DIR/ea-state.env"
# The Expert lives in a folder of its own under Experts, so it cannot be
# confused with anything else in that flat directory and its own include files
# stay together. The Windows menu uses the identical name.
EA_SUBFOLDER="Mapsim_Assistance_Bot"

# Newest published Expert tag. --force skips the cache, because an explicit
# check must see today's release; without it the cached answer is used, since
# the menu now prints this line on every repaint.
ea_latest_version() {
  force=0
  [ "${1:-}" = "--force" ] && force=1
  now=$(date +%s 2>/dev/null || echo 0)
  if [ "$force" -eq 0 ] && [ -f "$EA_CACHE_FILE" ]; then
    ts=$(cut -d' ' -f1 "$EA_CACHE_FILE" 2>/dev/null || true)
    tag=$(cut -d' ' -f2 "$EA_CACHE_FILE" 2>/dev/null || true)
    case "${ts:-}" in ''|*[!0-9]*) ts=0 ;; esac
    age=$((now - ts))
    if [ -n "${tag:-}" ] && [ -n "$(ea_release_field "$tag" 3)" ] && [ "$ts" -gt 0 ] && [ "$age" -ge 0 ] && [ "$age" -lt "$UPDATE_CACHE_TTL" ]; then
      printf '%s\n' "$tag"
      return 0
    fi
  fi
  catalogue_url=$(pinned_url 'Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/targets.env')
  revision=$(printf '%s\n' "$catalogue_url" | sed -n 's|.*/\([0-9a-f]\{40\}\)/Expert/.*|\1|p')
  [ -n "$revision" ] || return 0
  mkdir -p "$CONFIG_DIR" || return 0
  catalogue_file=$(mktemp "$CONFIG_DIR/ea-catalogue.XXXXXX") || return 0
  if ! curl -fsSL --max-time "$UPDATE_HTTP_TIMEOUT" -o "$catalogue_file" "$catalogue_url"; then
    rm -f "$catalogue_file"
    return 0
  fi
  code_version=$(awk -F'|' '$1=="expert_version" {gsub(/\r/, "", $2); print $2}' "$catalogue_file")
  if [ "$(tr -d '\r' < "$catalogue_file" | grep -c '^schema|1$')" != 1 ] || [ "$(printf '%s\n' "$code_version" | wc -l | tr -d ' ')" != 1 ] || ! printf '%s\n' "$code_version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
    rm -f "$catalogue_file"
    return 0
  fi
  catalogue_sha=$(ea_file_sha256 "$catalogue_file")
  printf '%s %s %s %s\n' "$now" "v$code_version" "$revision" "$catalogue_sha" > "$catalogue_file"
  mv -f "$catalogue_file" "$EA_CACHE_FILE" || return 0
  printf 'v%s\n' "$code_version"
}

ea_release_field() {
  [ -f "$EA_CACHE_FILE" ] || return 0
  awk -v version="$1" -v field="$2" 'NF==4 && $2==version && $2 ~ /^v[0-9]+\.[0-9]+\.[0-9]+$/ && length($3)==40 && $3 !~ /[^a-f0-9]/ && length($4)==64 && $4 !~ /[^a-f0-9]/ {print $field}' "$EA_CACHE_FILE"
}

ea_installed_version() {
  [ -f "$EA_STATE" ] && grep -E '^EA_VERSION=' "$EA_STATE" | tail -n 1 | cut -d= -f2- || true
}

ea_installed_path() {
  [ -f "$EA_STATE" ] && grep -E '^EA_MQL5=' "$EA_STATE" | tail -n 1 | cut -d= -f2- || true
}

# ------------------------------------------------------------- published builds
#
# MetaEditor compiles an Expert for one instruction set at a time. X64 Regular runs
# on every 64-bit CPU; AVX, AVX2 and AVX512 run only on machines that carry those
# units, and a machine without them does not run the file more slowly - the terminal
# refuses it. The repository therefore publishes one build per target and lists them
# in Expert/Builds/targets.env, written from the real files by Tools/ea-builds.ps1:
#
#   schema|1
#   default|x64-regular
#   packaged|Expert/Meta_trader_5/Experts/.../Mapsim_Assistance_Bot.ex5
#   id|present|rank|requires|sha256|bytes|install_as|path
#
# Both menus read the same format without requiring a JSON parser. Each platform
# probes usable CPU capabilities; unknown capabilities select the portable build.
# The chosen file is checked against the digest and size recorded in the catalogue.
EA_BUILD_REQUEST="${MAPSIM_EA_BUILD:-}"

# ea_state_value KEY -> the last value written for KEY in the install state.
ea_state_value() {
  [ -f "$EA_STATE" ] || return 0
  grep -E "^$1=" "$EA_STATE" 2>/dev/null | tail -n 1 | cut -d= -f2- || true
}

ea_installed_target() { ea_state_value EA_TARGET; }

ea_installed_at() { ea_state_value EA_INSTALLED_AT; }

# What this CPU offers, as a space separated flag list. EA_CPU_DETECTABLE=0 means the
# system told us nothing, which is different from telling us nothing is available.
ea_cpu_profile() {
  EA_CPU_FLAGS=""
  EA_CPU_DETECTABLE=1
  EA_CPU_WHY=""
  case "$ARCH" in
    aarch64|arm64|armv7*|ppc64*|riscv64|sun4*)
      # Native host flags do not prove the instruction set of an x64 emulator.
      EA_CPU_WHY="non-x86 emulation uses the portable build conservatively"
      return 0
      ;;
  esac
  if [ "$OS" = "Linux" ]; then
    if [ -r /proc/cpuinfo ]; then
      # Only instructions available on every logical CPU are safe for migration.
      EA_CPU_FLAGS=$(awk '/^flags[[:space:]]*:/ { n++; for(i=3;i<=NF;i++) count[$i]++ }
        END { for(f in count) if(count[f]==n) printf "%s ", f }' /proc/cpuinfo 2>/dev/null)
    fi
    if [ -z "$EA_CPU_FLAGS" ] && command -v lscpu >/dev/null 2>&1; then
      EA_CPU_FLAGS=$(LC_ALL=C lscpu 2>/dev/null | sed -n 's/^Flags:[[:space:]]*//p' | head -n 1)
    fi
  elif [ "$OS" = "Darwin" ] && command -v sysctl >/dev/null 2>&1; then
    for pair in avx:hw.optional.avx1_0 avx2:hw.optional.avx2_0 fma:hw.optional.fma avx512f:hw.optional.avx512f; do
      if [ "$(sysctl -n "${pair##*:}" 2>/dev/null || true)" = "1" ]; then
        EA_CPU_FLAGS="$EA_CPU_FLAGS ${pair%%:*}"
      fi
    done
    # Missing sysctl keys never imply support; in particular AVX2 does not prove FMA.
  else
    EA_CPU_DETECTABLE=0
    EA_CPU_WHY="this system publishes no CPU instruction flags"
    return 0
  fi
  if [ -z "$EA_CPU_FLAGS" ]; then
    EA_CPU_WHY="this CPU reports no accelerated instruction set"
  fi
  return 0
}

# ea_has_flags "avx2+fma" -> is every one of those flags present?
ea_has_flags() {
  for f in $(printf '%s' "${1:-}" | tr '+' ' '); do
    case " $EA_CPU_FLAGS " in
      *" $f "*) : ;;
      *) return 1 ;;
    esac
  done
  return 0
}

# The rows of a published build: id|rank|requires|sha256|bytes|install_as|path
ea_targets_rows() {
  [ -f "${1:-}" ] || return 0
  sed -n 's/^\([a-z0-9][a-z0-9-]*\)|1|\([0-9]\{1,4\}\)|\([^|]*\)|\([^|]*\)|\([^|]*\)|\([^|]*\)|\(.*\)$/\1|\2|\3|\4|\5|\6|\7/p' "$1"
}

ea_targets_default() {
  [ -f "${1:-}" ] || return 0
  sed -n 's/^default|//p' "$1" | head -n 1
}

# portable | best | pin:<target>. An explicit request wins over the environment, and
# the environment over the default, so an unattended run can be steered without
# editing anything and a typed command still beats both.
ea_build_policy() {
  r="${1:-$EA_BUILD_REQUEST}"
  r=$(printf '%s' "$r" | tr 'A-Z' 'a-z' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
  EA_POLICY_MODE="best"
  EA_POLICY_PIN=""
  [ -z "$r" ] && return 0
  case "$r" in
    portable|default|regular|safe) EA_POLICY_MODE="portable"; return 0 ;;
    best|auto|fastest|maximum) EA_POLICY_MODE="best"; return 0 ;;
    pin:*) EA_POLICY_MODE="pin"; EA_POLICY_PIN="${r#pin:}"; return 0 ;;
  esac
  EA_POLICY_MODE="pin"
  EA_POLICY_PIN="$r"
  return 0
}

# ea_build_select <targets.env> -> prints the chosen row (empty for none) and sets
# EA_SELECT_KIND / EA_SELECT_WHY, because a customer told 'avx2' without a reason has
# no way to ask whether the menu was clever or lucky.
ea_build_select() {
  file="${1:-}"
  rows=$(ea_targets_rows "$file")
  EA_SELECT_KIND="$EA_POLICY_MODE"
  EA_SELECT_WHY=""
  if [ -z "$rows" ]; then
    EA_SELECT_WHY="the catalogue lists no published build"
    echo ""
    return 0
  fi
  default=$(ea_targets_default "$file")
  if [ "$EA_POLICY_MODE" = "pin" ]; then
    row=$(printf '%s\n' "$rows" | awk -F'|' -v id="$EA_POLICY_PIN" '$1==id {print; exit}')
    if [ -n "$row" ]; then
      required=$(printf '%s' "$row" | cut -d'|' -f3)
      if [ -n "$required" ] && { [ "$EA_CPU_DETECTABLE" -ne 1 ] || ! ea_has_flags "$required"; }; then
        EA_SELECT_WHY="the $EA_POLICY_PIN requirements are not verified on this machine"
        echo ""
        return 0
      fi
      EA_SELECT_WHY="asked for the $EA_POLICY_PIN build"
      printf '%s\n' "$row"
      return 0
    fi
    listed=$(printf '%s\n' "$rows" | cut -d'|' -f1 | tr '\n' ' ' | sed 's/[[:space:]]*$//')
    EA_SELECT_WHY="no published build called '$EA_POLICY_PIN' (published: $listed)"
    echo ""
    return 0
  fi
  if [ "$EA_POLICY_MODE" = "portable" ]; then
    row=$(printf '%s\n' "$rows" | awk -F'|' -v id="$default" '$1==id && $3=="" {print; exit}')
    if [ -n "$row" ]; then
      EA_SELECT_WHY="the default build runs on every 64-bit CPU"
      printf '%s\n' "$row"
      return 0
    fi
    EA_SELECT_WHY="the portable build is missing; no accelerated build can substitute for it"
    echo ""
    return 0
  fi
  if [ "$EA_CPU_DETECTABLE" -eq 1 ]; then
    best=""
    bestrank=-1
    while IFS= read -r row; do
      [ -n "$row" ] || continue
      rank=$(printf '%s' "$row" | cut -d'|' -f2)
      if ea_has_flags "$(printf '%s' "$row" | cut -d'|' -f3)"; then
        if [ "$rank" -gt "$bestrank" ]; then
          bestrank="$rank"
          best="$row"
        fi
      fi
    done <<EOF
$rows
EOF
    if [ -n "$best" ]; then
      EA_SELECT_WHY="this CPU reports $(printf '%s' "$best" | cut -d'|' -f3), and no published build asks for more"
      printf '%s\n' "$best"
      return 0
    fi
    row=$(printf '%s\n' "$rows" | awk -F'|' -v id="$default" '$1==id && $3=="" {print; exit}')
    if [ -n "$row" ]; then
      EA_SELECT_WHY="this CPU reports no accelerated instruction set, so the portable build is the only one it can run"
      printf '%s\n' "$row"
      return 0
    fi
  fi
  row=$(printf '%s\n' "$rows" | awk -F'|' -v id="$default" '$1==id && $3=="" {print; exit}')
  if [ -n "$row" ]; then
    EA_SELECT_KIND="portable"
    EA_SELECT_WHY="CPU instruction-set detection unavailable; using the portable build"
  else
    EA_SELECT_WHY="no published build has verified support on this machine"
  fi
  printf '%s\n' "$row"
}

ea_validate_build() {
  (
    root=$1; row=$2
    id=$(printf '%s' "$row" | cut -d'|' -f1)
    sha=$(printf '%s' "$row" | cut -d'|' -f4)
    bytes=$(printf '%s' "$row" | cut -d'|' -f5)
    name=$(printf '%s' "$row" | cut -d'|' -f6)
    path=$(printf '%s' "$row" | cut -d'|' -f7)
    case "$id" in ''|*[!a-z0-9-]*) return 1 ;; esac
    case "$sha" in ''|*[!a-f0-9]*) return 1 ;; esac
    case "$bytes" in ''|*[!0-9]*) return 1 ;; esac
    [ ${#sha} -eq 64 ] && [ "$bytes" -gt 0 ] || return 1
    [ "$name" = 'Mapsim_Assistance_Bot.ex5' ] || return 1
    case "$path" in
      "Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/$id/$name"|"Expert/Builds/$id/$name") : ;;
      *) return 1 ;;
    esac
    [ -f "$root/$path" ] && [ "$(ea_file_sha256 "$root/$path")" = "$sha" ] &&
      [ "$(wc -c < "$root/$path" | tr -d ' ')" = "$bytes" ]
  )
}

ea_install_file() {
  (
    source=$1; mql5=$2; sha=$3; bytes=$4
    case "$sha" in ''|*[!a-f0-9]*) return 1 ;; esac
    [ ${#sha} -eq 64 ] && [ "$(ea_file_sha256 "$source")" = "$sha" ] &&
      [ "$(wc -c < "$source" | tr -d ' ')" = "$bytes" ] || return 1
    dir="$mql5/Experts/$EA_SUBFOLDER"
    mkdir -p "$dir" "$CONFIG_DIR/ea-backups" || return 1
    dest="$dir/Mapsim_Assistance_Bot.ex5"
    stage=$(mktemp "$dir/.mapsim-stage.XXXXXXXX") || return 1
    trap 'rm -f "$stage"' EXIT
    cp "$source" "$stage" && [ "$(ea_file_sha256 "$stage")" = "$sha" ] || return 1
    backup=$(mktemp -d "$CONFIG_DIR/ea-backups/install.XXXXXXXX") || return 1
    if [ -f "$dest" ]; then cp "$dest" "$backup/previous.ex5" || return 1; fi
    mv -f "$stage" "$dest" && [ "$(ea_file_sha256 "$dest")" = "$sha" ] || return 1
    find "$dir" -type f -name '*.ex5' > "$backup/stale.txt" || return 1
    for old in "$mql5/Experts"/Mapsim_Assistance_Bot*.ex5; do
      [ ! -f "$old" ] || printf '%s\n' "$old" >> "$backup/stale.txt"
    done
    while IFS= read -r old; do
      [ "$old" != "$dest" ] || continue
      relative=${old#"$mql5/Experts/"}
      saved="$backup/$relative"
      mkdir -p "$(dirname "$saved")" && mv "$old" "$saved" || return 1
    done < "$backup/stale.txt"
  )
}

ea_file_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" 2>/dev/null | cut -d' ' -f1
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" 2>/dev/null | cut -d' ' -f1
  else
    echo ""
  fi
}

# The instruction set the terminal asked for, read out of its own words. The log
# writes 'AVX2 required, you have X64 only': the comma becomes a space, and a space
# is appended so a line that stops right after 'required' still matches.
ea_required_arch() {
  printf '%s ' "${1:-}" | tr ',' ' ' |
    sed -n 's/.*[[:space:]]\([A-Za-z0-9]*\)[[:space:]]required[[:space:]].*/\1/p' |
    head -n 1 | tr 'a-z' 'A-Z'
}

# MetaTrader writes the refusal of an unrunnable build only to its own log, and
# writes it in UTF-16, so the NUL bytes are stripped before grep looks. Sets
# EA_FAULT_LINE (empty when the log says nothing) and EA_FAULT_FRESH (1 when the
# refusal came after this install rather than being history).
ea_load_fault() {
  EA_FAULT_LINE=""
  EA_FAULT_FRESH=0
  since=$(ea_installed_at)
  case "${since:-}" in ''|*[!0-9]*) since=0 ;; esac
  today=$(date +%Y%m%d)
  yday=$(date -d yesterday +%Y%m%d 2>/dev/null || date -v-1d +%Y%m%d 2>/dev/null || echo "")
  mql5=$(ea_find_mql5)
  if [ -s "$CONFIG_DIR/ea-terminals.txt" ]; then
    mql5=$(printf '%s\n' "$mql5" | grep -Fx -f "$CONFIG_DIR/ea-terminals.txt" || true)
  fi
  [ -z "$mql5" ] && return 0
  stale=""
  while IFS= read -r base; do
    [ -n "$base" ] || continue
    [ -d "$base/Logs" ] || continue
    for f in "$base"/Logs/*.log; do
      [ -f "$f" ] || continue
      case "$(basename "$f" .log)" in
        "$today"|"$yday") : ;;
        *) continue ;;
      esac
      line=$(tr -d '\000' < "$f" 2>/dev/null | grep -i 'CPU architecture does not allow' | grep -i 'Mapsim_Assistance_Bot.*\.ex5' | tail -n 1 || true)
      [ -n "$line" ] || continue
      fresh=0
      if [ "$since" -gt 0 ]; then
        clock=$(printf '%s\n' "$line" | sed -n 's/.*\([0-9][0-9]:[0-9][0-9]:[0-9][0-9]\).*/\1/p')
        day=$(basename "$f" .log | sed 's/^\([0-9]\{4\}\)\([0-9]\{2\}\)\([0-9]\{2\}\)$/\1-\2-\3/')
        stamp=""
        if [ -n "$clock" ]; then
          stamp=$(date -d "$day $clock" +%s 2>/dev/null || date -j -f '%Y-%m-%d %H:%M:%S' "$day $clock" +%s 2>/dev/null || true)
        fi
        case "${stamp:-}" in
          ''|*[!0-9]*) : ;;
          *) [ "$stamp" -lt "$since" ] || fresh=1 ;;
        esac
      fi
      if [ "$fresh" -eq 1 ]; then
        EA_FAULT_LINE="$line"
        EA_FAULT_FRESH=1
        return 0
      fi
      [ -z "$stale" ] && stale="$line"
    done
  done <<EOF
$mql5
EOF
  EA_FAULT_LINE="$stale"
  EA_FAULT_FRESH=0
  return 0
}

# The usual order of events: the menu installs an accelerated build, closes, and the
# customer restarts MetaTrader afterwards - which is when the terminal decides it
# cannot run the file. Nothing is printed at that moment, so the refusal is read on
# the next run and answered there by installing the portable build of the same
# version. It is not done silently: the line above the install says what was refused.
ea_repair_build() {
  version=$(ea_installed_version)
  [ -z "$version" ] && return 1
  target=$(ea_installed_target)
  case "$target" in
    ''|unlabelled|x64-regular) return 1 ;;
  esac
  ea_load_fault
  [ "$EA_FAULT_FRESH" -eq 1 ] || return 1
  echo "MetaTrader refused the $target Expert on this machine - installing the portable build of $version."
  ea_install "$version" --auto --build portable
  return 0
}

# Print detected MT5 MQL5 folders, one per line.
ea_find_mql5() {
  mt5_bases | while IFS= read -r base; do
    [ -d "$base" ] || continue
    find "$base" -maxdepth 9 -type d -name MQL5 2>/dev/null
  done | awk '!seen[$0]++'
}

# Pick the .ex5 to install from a package that carries no build catalogue - a tag
# published before Expert/Builds existed. Names are matched only to narrow the list
# for this OS; an earlier revision read the missing '64' in
# Mapsim_Assistance_Bot.ex5 as proof of a 32-bit Windows build, and no file name can
# state an instruction set. That claim sent customers chasing a problem that did not
# exist, so this function makes no claim at all: it returns a file and says which one
# it returned. Whether the machine can run it is answered from MetaTrader's log.
ea_pick_expert() {
  src="$1"
  case "$OS" in
    Darwin) pref="mcos" ;;
    *) pref="win" ;;
  esac
  all=$(find "$src" -name '*.ex5' 2>/dev/null | LC_ALL=C sort)
  if [ -z "$all" ]; then
    echo ""
    return
  fi
  builds=$(printf '%s\n' "$all" | grep -i "$pref" || true)
  if [ -z "$builds" ]; then
    builds="$all"
    if [ "$(printf '%s\n' "$all" | wc -l | tr -d ' ')" -gt 1 ]; then
      echo "note: no '$pref' file in this package - every published Expert was considered" >&2
    fi
  fi
  # The canonical name this product publishes; anything else is listed so the user
  # can see what was chosen from.
  picked=$(printf '%s\n' "$builds" | grep "/$EA_SUBFOLDER.ex5$" | head -n 1 || true)
  if [ -z "$picked" ]; then
    if [ "$(printf '%s\n' "$builds" | wc -l | tr -d ' ')" -gt 1 ]; then
      echo "Expert files in this package:"
      printf '%s\n' "$builds" | while IFS= read -r b; do
        echo "  $(basename "$b")  ($(wc -c < "$b" | tr -d ' ') bytes)"
      done
    fi
    picked=$(printf '%s\n' "$builds" | while IFS= read -r b; do
      printf '%s\t%s\n' "$(basename "$b")" "$b"
    done | LC_ALL=C sort | tail -n 1 | cut -f 2-)
  fi
  echo "$picked"
}

# The tag is what an install downloads, main is what the maintainer pushed. Two
# different blobs mean the published tag no longer holds the newest build, which is
# the one thing a customer cannot fix from their side. A rate limit returns nothing,
# exactly like no drift.
ea_tag_drift() {
  version="${1:-}"
  [ -z "$version" ] && return 0
  api="https://api.github.com/repos/$REPO/contents/Expert/Meta_trader_5/Experts/$EA_SUBFOLDER/$EA_SUBFOLDER.ex5"
  tag_sha=$(curl -fsSL --max-time "$UPDATE_HTTP_TIMEOUT" "$api?ref=$version" 2>/dev/null | grep -o '"sha": *"[0-9a-f]\{40\}"' | head -n 1 | sed 's/.*"\([0-9a-f]\{40\}\)"/\1/' || true)
  head_sha=$(curl -fsSL --max-time "$UPDATE_HTTP_TIMEOUT" "$api?ref=main" 2>/dev/null | grep -o '"sha": *"[0-9a-f]\{40\}"' | head -n 1 | sed 's/.*"\([0-9a-f]\{40\}\)"/\1/' || true)
  if [ -n "$tag_sha" ] && [ -n "$head_sha" ] && [ "$tag_sha" != "$head_sha" ]; then
    echo "the tag $version is not the newest Expert build"
  fi
  return 0
}

# ea_install <version> [--auto] [--build portable|best|<target>]
# --auto is the unattended path used by the update pass. It never prompts and
# revisits saved terminal selections only; newly discovered terminals are excluded.
# --build chooses which published CPU target lands here, for this run only;
# MAPSIM_EA_BUILD is the unattended equivalent. The default selects the best
# verified build, or the portable build when capabilities cannot be established.
ea_install() {
  if ! command -v unzip >/dev/null 2>&1; then
    echo "error: 'unzip' is required but was not found." >&2
    return 1
  fi
  ea_auto=0
  version=""
  want_build=""
  ea_next_build=0
  for ea_arg in "$@"; do
    if [ "$ea_next_build" -eq 1 ]; then
      want_build="$ea_arg"
      ea_next_build=0
      continue
    fi
    case "$ea_arg" in
      --auto) ea_auto=1 ;;
      --build|--expert-build) ea_next_build=1 ;;
      *) [ -z "$version" ] && version="$ea_arg" ;;
    esac
  done
  if [ -z "$version" ]; then
    version=$(ea_latest_version --force)
  fi
  if [ -z "$version" ]; then
    echo "error: could not determine the latest Expert version - check your internet connection." >&2
    return 1
  fi

  current=$(ea_installed_version)
  mql5_list=$(ea_find_mql5)
  if [ -z "$mql5_list" ]; then
    echo "error: no MetaTrader 5 data folder (MQL5) was found." >&2
    case "$OS" in
      Darwin) echo "hint: install MT5 for macOS, run it once, then retry." >&2 ;;
      Linux) echo "hint: install MT5 under Wine (default: ~/.wine/drive_c/Program Files/MetaTrader 5), run it once, then retry." >&2 ;;
    esac
    return 1
  fi

  echo "latest Expert version: $version"
  # Checked before anything is downloaded, because the answer changes what the
  # customer should expect to land on this machine.
  source_ref=$(ea_release_field "$version" 3)
  catalogue_digest=$(ea_release_field "$version" 4)
  drift=""
  [ -n "$source_ref" ] || drift=$(ea_tag_drift "$version")
  if [ -n "$drift" ]; then
    msg_warn "$drift."
    echo "hint: the Expert is downloaded from the tag, not from the newest commit - ask the seller to publish a new tag." >&2
  fi
  [ -n "$current" ] && echo "installed version    : $current"
  echo "MQL5 folders found:"
  n=1
  old_ifs=$IFS
  IFS='
'
  for d in $mql5_list; do
    echo "  $n) $d"
    n=$((n + 1))
  done
  IFS=$old_ifs
  total=$((n - 1))
  if [ "$ea_auto" -eq 1 ]; then
    # Revisit only previously selected terminals; never spread to new installs.
    if [ ! -s "$CONFIG_DIR/ea-terminals.txt" ]; then
      echo 'error: select MT5 folders once in the Expert menu before automatic updates.' >&2
      return 1
    fi
    mql5_list=$(printf '%s\n' "$mql5_list" | grep -Fx -f "$CONFIG_DIR/ea-terminals.txt" || true)
    [ -n "$mql5_list" ] || return 1
    sel="a"
  elif [ "$total" -gt 1 ]; then
    while true; do
      sel=$(ask_default "1" "choose 1-$total (or 'a' for all, 0 = back)")
      if wants_back "$sel"; then
        echo "back to the main menu."
        return 1
      fi
      case "$sel" in
        a|A) break ;;
        ''|*[!0-9]*)
          echo "error: choose a number between 1 and $total (or 'a')." >&2
          ;;
        *)
          if [ "$sel" -ge 1 ] && [ "$sel" -le "$total" ]; then
            break
          fi
          echo "error: choose a number between 1 and $total (or 'a')." >&2
          ;;
      esac
    done
  else
    sel="1"
  fi

  echo "downloading Expert $version ..."
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' INT TERM
  archive_url="https://github.com/$REPO/archive/refs/tags/$version.zip"
  [ -z "$source_ref" ] || archive_url="https://github.com/$REPO/archive/$source_ref.zip"
  if ! curl -fsSL --retry 3 --retry-delay 2 -o "$tmp/ea.zip" "$archive_url"; then
    rm -rf "$tmp"
    echo "error: download failed." >&2
    return 1
  fi
  unzip -q "$tmp/ea.zip" -d "$tmp/src"
  root=$(find "$tmp/src" -maxdepth 1 -mindepth 1 -type d | head -n 1)
  pkg="$root/Expert/Meta_trader_5"
  if [ ! -d "$pkg" ]; then
    rm -rf "$tmp"
    echo "error: the $version package has no Expert folder." >&2
    return 1
  fi
  # Which file belongs on this machine is answered from the published build
  # catalogue when the tag carries one, and only from a file name when it does not.
  ea_cpu_profile
  ea_build_policy "${want_build:-}"
  targets="$pkg/Experts/Mapsim_Assistance_Bot/targets.env"
  [ -f "$targets" ] || targets="$root/Expert/Builds/targets.env"
  if [ -n "$source_ref" ] && { [ ! -f "$targets" ] || [ "$(ea_file_sha256 "$targets")" != "$catalogue_digest" ]; }; then
    echo 'error: downloaded Expert catalogue does not match the pinned revision.' >&2
    rm -rf "$tmp"
    return 1
  fi
  if [ -f "$targets" ]; then
    actual_version=$(awk -F'|' '$1=="expert_version" {gsub(/\r/, "", $2); print $2}' "$targets")
    if [ -n "$actual_version" ]; then
      if ! printf '%s\n' "$actual_version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then rm -rf "$tmp"; return 1; fi
      version="v$actual_version"
    fi
  fi
  ex5=""
  build_id=""
  build_source="package"
  build_sha=""
  build_bytes=""
  install_as=""
  fallback=""
  fallback_id=""
  fallback_as=""
  if [ -f "$targets" ]; then
    ea_build_select "$targets" > "$tmp/selected-row"
    row=$(cat "$tmp/selected-row")
    if [ -z "$row" ]; then
      rm -rf "$tmp"
      echo "error: cannot choose an Expert build - $EA_SELECT_WHY." >&2
      return 1
    fi
    if ! ea_validate_build "$root" "$row"; then
      echo 'error: Expert build metadata or integrity verification failed.' >&2
      rm -rf "$tmp"
      return 1
    fi
    build_id=$(printf '%s' "$row" | cut -d'|' -f1)
    build_rank=$(printf '%s' "$row" | cut -d'|' -f2)
    want_sha=$(printf '%s' "$row" | cut -d'|' -f4)
    want_bytes=$(printf '%s' "$row" | cut -d'|' -f5)
    install_as=$(printf '%s' "$row" | cut -d'|' -f6)
    rel=$(printf '%s' "$row" | cut -d'|' -f7)
    candidate="$root/$rel"
    if [ ! -f "$candidate" ]; then
      rm -rf "$tmp"
      echo "error: the catalogue names $rel, which the $version package does not contain." >&2
      return 1
    fi
    # The catalogue is written from the file that was committed, so a digest that
    # disagrees here means the archive does not hold what the manifest promises.
    build_sha=$(ea_file_sha256 "$candidate")
    if [ -n "$want_sha" ] && [ -n "$build_sha" ] && [ "$build_sha" != "$want_sha" ]; then
      rm -rf "$tmp"
      echo "error: the $build_id build is not the file that was published - digest $build_sha, recorded $want_sha." >&2
      return 1
    fi
    build_bytes=$(wc -c < "$candidate" | tr -d ' ')
    if [ -n "$want_bytes" ] && [ "$build_bytes" != "$want_bytes" ]; then
      rm -rf "$tmp"
      echo "error: the $build_id build is $build_bytes bytes, the catalogue recorded $want_bytes." >&2
      return 1
    fi
    ex5="$candidate"
    build_source="catalogue"
    echo "published builds   : $(ea_targets_rows "$targets" | cut -d'|' -f1 | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
    echo "chosen build       : $build_id ($build_bytes bytes)"
    echo "why this build     : $EA_SELECT_WHY"
    if [ "$EA_SELECT_KIND" = "portable" ]; then
      faster=$(ea_targets_rows "$targets" | awk -F'|' -v r="$build_rank" '$2 + 0 > r + 0 { printf "%s ", $1 }')
      if [ -n "$faster" ]; then
        echo "note: an instruction-set build is published too - the portable one was chosen."
        echo "hint: $MENU_CMD --expert-build best installs the most capable build this CPU can run."
      fi
    fi
    # The portable build stays inside the downloaded archive until the terminal's
    # own log has been read, so a refusal can be answered in this run instead of
    # waiting for the next install.
    build_default=$(ea_targets_default "$targets")
    if [ -n "$build_default" ] && [ "$build_id" != "$build_default" ]; then
      frow=$(ea_targets_rows "$targets" | awk -F'|' -v id="$build_default" '$1==id && $3=="" {print; exit}')
      if [ -n "$frow" ]; then
        if ! ea_validate_build "$root" "$frow"; then
          echo 'error: portable fallback integrity verification failed.' >&2
          rm -rf "$tmp"
          return 1
        fi
        fallback_sha=$(printf '%s' "$frow" | cut -d'|' -f4)
        fallback_bytes=$(printf '%s' "$frow" | cut -d'|' -f5)
        candidate_f="$root/$(printf '%s' "$frow" | cut -d'|' -f7)"
        if [ -f "$candidate_f" ]; then
          fallback="$candidate_f"
          fallback_id="$build_default"
          fallback_as=$(printf '%s' "$frow" | cut -d'|' -f6)
          echo "portable fallback  : available ($(wc -c < "$fallback" | tr -d ' ') bytes)"
          echo "hint: if MetaTrader still refuses this build, the portable one replaces it on the next run."
        fi
      fi
    fi
  fi
  if [ -z "$build_id" ]; then
    # No catalogue: this tag predates the build folders, or the seller has not
    # generated one yet. One Expert is published at the packaged path, and it is
    # installed as it is, with no claim about what it was compiled for.
    ex5=$(ea_pick_expert "$pkg")
    if [ -z "$ex5" ]; then
      rm -rf "$tmp"
      echo "error: no .ex5 Expert file in the $version package." >&2
      return 1
    fi
    build_id="unlabelled"
    install_as=$(basename "$ex5")
    build_bytes=$(wc -c < "$ex5" | tr -d ' ')
    build_sha=$(ea_file_sha256 "$ex5")
    echo "chosen build       : $install_as  ($build_bytes bytes)"
    echo "hint: this version carries no build catalogue - the packaged Expert is installed as it is."
  fi
  install_as='Mapsim_Assistance_Bot.ex5'
  include_zip=$(find "$pkg" -path '*/Include/*' -name '*.zip' | head -n 1 || true)
  # Never overwrite an Expert silently: the user may have it on open charts.
  replacing=""
  n=1
  old_ifs=$IFS
  IFS='
'
  for d in $mql5_list; do
    if [ "$sel" != "a" ] && [ "$sel" != "A" ] && [ "$sel" != "$n" ]; then
      n=$((n + 1))
      continue
    fi
    n=$((n + 1))
    f="$d/Experts/$EA_SUBFOLDER/$install_as"
    g="$d/Experts/$install_as"
    if [ -f "$f" ] || [ -f "$g" ]; then
      [ -z "$replacing" ] && echo "this replaces an Expert that is already installed ($install_as):"
      [ -f "$f" ] && echo "  $f"
      [ -f "$g" ] && echo "  $g"
      replacing=1
    fi
  done
  IFS=$old_ifs
  if [ -n "$replacing" ] && [ "$ea_auto" -eq 1 ]; then
    echo "automatic update: replacing the installed Expert without asking."
  elif [ -n "$replacing" ]; then
    a=$(ask_default "n" "replace it? (y/n, 0 = back)")
    if wants_back "$a"; then
      rm -rf "$tmp"
      trap - INT TERM
      echo "back to the main menu."
      return 1
    fi
    if [ "$a" != "y" ] && [ "$a" != "Y" ]; then
      rm -rf "$tmp"
      trap - INT TERM
      echo "nothing was changed."
      return 0
    fi
  fi

  installed_to=""
  installed_list=""
  n=1
  old_ifs=$IFS
  IFS='
'
  for d in $mql5_list; do
    if [ "$sel" != "a" ] && [ "$sel" != "A" ] && [ "$sel" != "$n" ]; then
      n=$((n + 1))
      continue
    fi
    n=$((n + 1))
    mkdir -p "$d/Experts/$EA_SUBFOLDER" "$d/Libraries" "$d/Include" "$d/Files/Mapsim_Assistance_Bot/Sounds"
    # Every CPU target arrives under the one name MetaTrader lists in its
    # Navigator, so choosing a build never changes what the user has to click.
    if ! ea_install_file "$ex5" "$d" "$build_sha" "$build_bytes"; then
      IFS=$old_ifs
      echo 'error: Expert installation failed; success state was not recorded.' >&2
      rm -rf "$tmp"
      return 1
    fi
    [ -f "$pkg/Libraries/sqlite3.dll" ] && cp -f "$pkg/Libraries/sqlite3.dll" "$d/Libraries/"
    if [ -n "$include_zip" ]; then
      unzip -o -q "$include_zip" -d "$d/Include/"
    fi
    if [ -d "$pkg/Sounds/Mapsim_Assistance_Bot/Sounds" ]; then
      cp -f "$pkg/Sounds/Mapsim_Assistance_Bot/Sounds/"*.wav "$d/Files/Mapsim_Assistance_Bot/Sounds/" 2>/dev/null || true
    fi
    installed_to="$installed_to $d"
    installed_list="$installed_list$d
"
  done
  IFS=$old_ifs

  mkdir -p "$CONFIG_DIR"
  printf '%s' "$installed_list" > "$CONFIG_DIR/ea-terminals.txt"
  {
    echo "EA_VERSION=$version"
    echo "EA_SOURCE_REF=${source_ref:-$version}"
    echo "EA_CATALOG_SHA=$catalogue_digest"
    echo "EA_FILE=$install_as"
    echo "EA_TARGET=$build_id"
    echo "EA_BUILD_SOURCE=$build_source"
    echo "EA_BUILD_POLICY=$EA_POLICY_MODE"
    echo "EA_SHA256=$build_sha"
    echo "EA_BYTES=$build_bytes"
    echo "EA_INSTALLED_AT=$(date +%s)"
    echo "EA_SUBFOLDER=$EA_SUBFOLDER"
    echo "EA_MQL5=$installed_to"
    echo "EA_UPDATED=$(date +%F)"
  } > "$EA_STATE"
  # The published version just changed on this machine's record: drop the cache so
  # the next look reports the truth instead of the tag seen an hour ago.
  rm -f "$EA_CACHE_FILE" 2>/dev/null || true
  echo "installed: $install_as ($version, $build_id) ->$installed_to"
  if [ -n "$build_sha" ]; then
    echo "build digest     : $(printf '%s' "$build_sha" | cut -c1-12)  ($build_bytes bytes)"
  fi
  echo "the Expert is now in its own folder: Experts/$EA_SUBFOLDER"
  echo "next steps in MetaTrader 5:"
  echo "  1) restart MetaTrader 5"
  echo "  2) allow DLL imports in the EA options"
  echo "  3) attach the Mapsim Assistance Bot Expert to your chart (Navigator - Experts - $EA_SUBFOLDER)"
  echo "  4) activate your serial in the License menu (item 4)"
  echo "  5) the same serial opens the dashboard (main menu - 2)"
  # The one check no installer can skip: a running terminal has already said whether
  # the file it was given can load. A refusal is answered here by putting the
  # portable build of the same version in its place, and it is not done silently.
  ea_load_fault
  if [ "$EA_FAULT_FRESH" -eq 1 ]; then
    arch=$(ea_required_arch "$EA_FAULT_LINE")
    if [ -n "$arch" ]; then
      msg_err "this CPU cannot run the $build_id build - it needs $arch."
    else
      msg_err "MetaTrader refused the installed Expert on this machine."
    fi
    if [ -n "$fallback" ] && [ -f "$fallback" ] && [ "$build_id" != "$fallback_id" ]; then
      echo "falling back to the portable build ($fallback_id) ..."
      old_ifs=$IFS
      IFS='
'
      for d in $installed_list; do
        [ -n "$d" ] || continue
        mkdir -p "$d/Experts/$EA_SUBFOLDER"
        if ! ea_install_file "$fallback" "$d" "$fallback_sha" "$fallback_bytes"; then
          IFS=$old_ifs
          echo 'error: portable fallback installation failed.' >&2
          rm -rf "$tmp"
          return 1
        fi
        echo "  replaced in $d"
      done
      IFS=$old_ifs
      build_id="$fallback_id"
      build_sha=$(ea_file_sha256 "$fallback")
      build_bytes="$fallback_bytes"
      sed -e "s|^EA_TARGET=.*|EA_TARGET=$build_id|" -e "s|^EA_SHA256=.*|EA_SHA256=$build_sha|" -e "s|^EA_BYTES=.*|EA_BYTES=$build_bytes|" "$EA_STATE" > "$EA_STATE.new" &&
        mv -f "$EA_STATE.new" "$EA_STATE"
      msg_ok "the portable build is installed instead ($build_id)."
      echo "hint: restart MetaTrader 5 and attach the Expert again."
    else
      echo "hint: the published Expert must be compiled as X64 Regular to run on every 64-bit CPU." >&2
    fi
  elif [ -n "$EA_FAULT_LINE" ]; then
    echo "hint: an earlier Expert build was refused by this CPU - the log still shows that attempt."
  fi
  rm -rf "$tmp"
  trap - INT TERM
}

menu_ea_install() {
  latest=$(ea_latest_version --force)
  if [ -z "$latest" ]; then
    echo "error: could not reach GitHub to find the latest Expert version." >&2
    return
  fi
  cur=$(ea_installed_version)
  if [ -n "$cur" ] && [ "$cur" = "$latest" ]; then
    a=$(ask_default "y" "version $cur is already installed - reinstall? (y/n, 0 = back)")
    if wants_back "$a"; then
      echo "back to the main menu."
      return
    fi
    [ "$a" != "y" ] && [ "$a" != "Y" ] && return
  fi
  ea_install "$latest"
}

menu_ea_status() {
  ea_repair_build
  cur=$(ea_installed_version)
  latest=$(ea_latest_version --force)
  if [ -z "$cur" ]; then
    echo "Expert Advisor: not installed through $MENU_CMD"
  else
    echo "installed version : $cur"
    tgt=$(ea_installed_target)
    [ -n "$tgt" ] && echo "installed build   : $tgt"
    p=$(ea_installed_path)
    [ -n "$p" ] && echo "installed into    :$p"
    [ -f "$EA_STATE" ] && grep -E '^EA_UPDATED=' "$EA_STATE" | sed 's/^EA_/last /'
  fi
  if [ -n "$latest" ]; then
    echo "latest version    : $latest"
    # What the seller has published for this version, and which of those files this
    # machine would be given. Read from the tag itself, so the answer costs a few
    # hundred bytes and never a repository archive.
    cat_ref=$(ea_release_field "$latest" 3)
    cat_url="https://raw.githubusercontent.com/$REPO/${cat_ref:-$latest}/Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/targets.env"
    cat_file=$(mktemp 2>/dev/null || echo "")
    if [ -n "$cat_file" ] && curl -fsSL --max-time "$UPDATE_HTTP_TIMEOUT" -o "$cat_file" "$cat_url" 2>/dev/null; then
      :
    else
      cat_file=""
    fi
    if [ -n "$cat_file" ] && [ -s "$cat_file" ]; then
      echo "published Expert builds:"
      ea_targets_rows "$cat_file" | while IFS='|' read -r rid rrank rreq rsha rbytes ras rpath; do
        echo "  $(printf '%-12s %9s B  %s  needs %s' "$rid" "$rbytes" "$(printf '%s' "$rsha" | cut -c1-12)" "$rreq")"
      done
      ea_cpu_profile
      ea_build_policy "${EA_BUILD_REQUEST:-}"
      row=$(ea_build_select "$cat_file")
      if [ -n "$row" ]; then
        echo "this machine gets : $(printf '%s' "$row" | cut -d'|' -f1)"
        echo "hint: $EA_SELECT_WHY"
      fi
      if [ "$EA_CPU_DETECTABLE" -eq 0 ]; then
        echo "hint: $EA_CPU_WHY - the portable build is the safe choice here."
      fi
    fi
    [ -n "$cat_file" ] && rm -f "$cat_file" 2>/dev/null || true
    if [ -n "$cur" ] && [ "$cur" != "$latest" ]; then
      a=$(ask_default "y" "a newer version is available - install it now? (y/n, 0 = back)")
      if wants_back "$a"; then
        echo "back to the main menu."
        return
      fi
      if [ "$a" = "y" ] || [ "$a" = "Y" ]; then
        ea_install "$latest"
      fi
    fi
  else
    echo "latest version    : (could not check - no internet?)"
  fi
}

# Unattended Expert pass: the published build replaces the installed one without
# asking anything. A new release in the repository has to end up on the chart on
# its own, so this is called from the menu start (policy auto) and from the
# hourly background check, exactly like the dashboard update.
ea_auto_update() {
  latest=$(ea_latest_version --force)
  if [ -z "$latest" ]; then
    update_log "expert check failed (GitHub unreachable or rate limited)."
    return 1
  fi
  cur=$(ea_installed_version)
  latest_digest=$(ea_release_field "$latest" 4)
  if [ -n "$cur" ] && [ "$cur" = "$latest" ] && [ -n "$latest_digest" ] && [ "$(ea_state_value EA_CATALOG_SHA)" = "$latest_digest" ]; then
    return 0
  fi
  if [ -z "$(ea_find_mql5)" ]; then
    update_log "no MetaTrader 5 folder found - the Expert was not updated."
    return 1
  fi
  echo "automatic Expert update: ${cur:-none} -> $latest"
  update_log "expert update available: ${cur:-none} -> $latest; installing."
  if ! ea_install "$latest" --auto; then
    update_log "expert install of $latest failed."
    return 1
  fi
  if [ "$(ea_installed_version)" = "$latest" ]; then
    update_log "expert installed $latest."
  else
    update_log "expert is still $(ea_installed_version) - the install of $latest did not finish."
  fi
  return 0
}

# ---------------------------------------------------------------- versions block

# version_row <installed> <latest>  ->  sets VR_TEXT (installed -> published) and
# VR_KIND (ok / update / unknown). A leading 'v' is ignored so the Expert's
# v24.x tags and the dashboard's plain numbers are compared the same way.
version_row() {
  inst=${1:-}
  lat=${2:-}
  [ -z "$inst" ] && inst="not installed"
  if [ -z "$lat" ]; then
    VR_TEXT="$inst"
    VR_KIND="unknown"
    return 0
  fi
  if [ "$inst" = "not installed" ]; then
    VR_TEXT="$inst -> $lat"
    VR_KIND="update"
    return 0
  fi
  VR_TEXT="$inst -> $lat"
  if version_gt "${lat#v}" "${inst#v}"; then
    VR_KIND="update"
  else
    VR_KIND="ok"
  fi
  return 0
}

version_color() {
  case "$1" in
    update) printf '%s' "$YELLOW" ;;
    unknown) printf '%s' "$CYAN" ;;
    *) printf '%s' "$GREEN" ;;
  esac
}

# One press for every part of the product: the menu replaces itself, the
# dashboard installs the published release and the Expert is refreshed. The same
# work the hourly timer does, only started by hand and shown on screen.
update_all_now() {
  echo ""
  echo "the update pass is running, please wait ..."
  refresh_menu_self
  rm -f "$UPDATE_CACHE_FILE" "$EA_CACHE_FILE" 2>/dev/null || true
  update_refresh --force
  changed=0
  if [ -n "${MENU_REMOTE_VERSION:-}" ] && version_gt "$MENU_REMOTE_VERSION" "$MENU_VERSION"; then
    changed=1
  fi
  if [ -z "${UPDATE_LATEST:-}" ]; then
    msg_problem "could not reach GitHub - the versions above may be old."
  elif [ "$UPDATE_AVAILABLE" -eq 1 ]; then
    msg_warn "automatic update: $UPDATE_INSTALLED -> $UPDATE_LATEST"
    WANT_VERSION="dashboard-v$UPDATE_LATEST"
    if download_and_install; then changed=1; fi
    unset WANT_VERSION
  else
    msg_ok "dashboard is up to date (${UPDATE_INSTALLED:-not installed})."
  fi
  ea_before=$(ea_installed_version)
  ea_auto_update || true
  ea_after=$(ea_installed_version)
  if [ "$ea_before" != "$ea_after" ]; then
    changed=1
    echo "the Expert was replaced - restart MetaTrader 5 and attach it again (Experts/$EA_SUBFOLDER)."
  fi
  echo ""
  if [ "$changed" -eq 1 ]; then
    msg_ok "new versions installed - reopen the dashboard to use them."
  else
    msg_info "nothing new on GitHub - everything is up to date."
  fi
  update_log "update requested from the menu (dashboard $(installed_version || true), expert ${ea_after:-none})."
}

# ---------------------------------------------------------------- uninstall

# ---------------------------------------------------------------- uninstall model
# Kept in lockstep with the Windows menu. A professional uninstall never silently
# destroys what a customer cannot get back, so two things are treated as the
# customer's own data:
#   - the analysis database   (<app data>/MapsimReports/analyzer_history.db)
#   - the licence / device identity  (~/.mapsim)
# Removing one component, or the ordinary uninstall, KEEPS both, so a reinstall
# reuses the same device and spends no new licence rebind. Only the explicitly
# confirmed clean uninstall deletes them, and even then a timestamped archive is
# written first and its path is reported. MetaTrader itself is never touched -
# only the Mapsim-named Expert artefacts, and only with MT5 closed.

# The app's per-user data folder, exactly where the frozen dashboard looks for
# snapshot.json and the analysis database when started with no arguments.
app_data_dir() {
  case "$OS" in
    Darwin) printf '%s\n' "$HOME/Library/Application Support/MapsimDashboard" ;;
    *)      printf '%s\n' "$HOME/.local/share/MapsimDashboard" ;;
  esac
}

# The three paths a clean uninstall backs up before it deletes them.
user_data_paths() {
  printf '%s\n' "$(app_data_dir)/MapsimReports" "$CONFIG_DIR" "$LICENSE_DIR"
}

# Writes ~/Documents (or ~/)/mapsim-uninstall-<ts>.tar.gz from whatever user data
# exists, prints its path, or '' when there is nothing to keep or tar failed.
backup_user_data() {
  list=$(mktemp 2>/dev/null) || { printf ''; return; }
  found=0
  old_ifs=$IFS
  IFS='
'
  for p in $(user_data_paths); do
    [ -e "$p" ] || continue
    printf '%s\n' "${p#"$HOME"/}" >> "$list"
    found=1
  done
  IFS=$old_ifs
  if [ "$found" -eq 0 ]; then rm -f "$list"; printf ''; return; fi
  dest="$HOME/Documents"; [ -d "$dest" ] || dest="$HOME"
  out="$dest/mapsim-uninstall-$(date +%Y%m%d-%H%M%S).tar.gz"
  # -C "$HOME" -T list keeps relative names in the archive and survives paths
  # with spaces (GNU tar and macOS bsdtar both read -T one name per line).
  if tar -czf "$out" -C "$HOME" -T "$list" 2>/dev/null; then
    rm -f "$list"; printf '%s\n' "$out"
  else
    rm -f "$out" "$list" 2>/dev/null || true
    printf ''
  fi
}

# Deletes everything inside a data folder except the MapsimReports database dir,
# so the analysis history survives an ordinary uninstall in place.
_wipe_app_keep_reports() {
  d=$1
  [ -d "$d" ] || return 0
  for e in "$d"/* "$d"/.[!.]*; do
    [ -e "$e" ] || continue
    [ "$(basename "$e")" = "MapsimReports" ] && continue
    rm -rf "$e"
  done
}

# Is MetaTrader 5 running under Wine? Only its Windows process name is matched,
# so this never fires on the menu's own command line.
mt5_running() {
  ps -eo args 2>/dev/null | grep -iE 'terminal64\.exe|terminal\.exe' | grep -v grep >/dev/null 2>&1
}

# The Expert half, no prompt (used by the all-in-one paths). Leaves the shared,
# generically-named files (Libraries/sqlite3.dll, Include headers) in place, and
# refuses to run while MetaTrader is open, because MT5 locks the .ex5.
uninstall_ea_silent() {
  if [ ! -f "$EA_STATE" ]; then rm -f "$EA_CACHE_FILE" 2>/dev/null || true; return; fi
  if mt5_running; then
    msg_warn "MetaTrader 5 is running; the Expert was left in place. Close MT5 and use item 3."
    return
  fi
  folders=$(ea_state_value EA_MQL5)
  if [ -z "$folders" ] && [ -f "$CONFIG_DIR/ea-terminals.txt" ]; then
    folders=$(tr '\n' ' ' < "$CONFIG_DIR/ea-terminals.txt")
  fi
  [ -z "$folders" ] && folders=$(ea_find_mql5 2>/dev/null | tr '\n' ' ')
  old_ifs=$IFS
  IFS=' '
  for d in $folders; do
    [ -n "$d" ] || continue
    rm -rf "$d/Experts/$EA_SUBFOLDER" "$d/Files/Mapsim_Assistance_Bot"
    rm -f "$d/Experts/$EA_SUBFOLDER.ex5"
  done
  IFS=$old_ifs
  rm -f "$EA_STATE" "$CONFIG_DIR/ea-terminals.txt" "$EA_CACHE_FILE" 2>/dev/null || true
}

# The work behind both "all" paths and the --uninstall switch, with no prompt so
# it is safe to call from a script. Keeps the analysis database, the licence and
# the settings so a later reinstall reuses this exact device.
remove_all_keep_data() {
  agent_remove_install
  update_timer_remove
  service_remove
  stop_dashboard --force >/dev/null 2>&1 || true
  uninstall_ea_silent
  remove_command_link
  _wipe_app_keep_reports "$APP_ROOT"
  if [ "$OS" = Darwin ]; then
    _wipe_app_keep_reports "$HOME/Library/Application Support/MapsimDashboard"
  fi
  case "$OS" in
    Linux) rm -f "$HOME/.local/share/applications/mapsim-dashboard.desktop" ;;
  esac
  rm -f "$WRAPPER"
  rm -f "$MENU_DEST" "$LEGACY_MENU_DEST"
  rmdir "$HOME/.local/share/MapsimBOT" 2>/dev/null || true
}

uninstall_everything() {
  # CLI --uninstall: full removal that never destroys data silently.
  remove_all_keep_data
  echo "Mapsim uninstalled. Your licence (~/.mapsim) and analysis database were kept, so a reinstall reuses this device."
  echo "use the clean option in the menu (item 7) to also remove them (a backup is written first). MT5 and your charts were not touched."
}

uninstall_dashboard() {
  if [ ! -d "$APP_ROOT" ] && ! service_installed; then
    msg_info "the dashboard is not installed."
    return
  fi
  stop_dashboard --force >/dev/null 2>&1 || true
  service_remove
  update_timer_remove
  _wipe_app_keep_reports "$APP_ROOT"
  if [ "$OS" = Darwin ]; then _wipe_app_keep_reports "$HOME/Library/Application Support/MapsimDashboard"; fi
  case "$OS" in
    Linux) rm -f "$HOME/.local/share/applications/mapsim-dashboard.desktop" ;;
  esac
  msg_ok "dashboard removed (your analysis database and licence were kept)."
  echo "hint: item 4 installs it again; nothing was lost."
}

uninstall_agent() {
  if [ ! -d "$AGENT_DIR" ] && [ ! -f "$AGENT_LEASE" ]; then
    msg_info "the Agent is not installed."
    return
  fi
  revoke=$(ask_default "n" "revoke this device licence (lease) too? type n to keep it so a quick reinstall reactivates for free (y/n)")
  if wants_back "$revoke"; then echo "back to the main menu."; return; fi
  if [ "$revoke" = "y" ] || [ "$revoke" = "Y" ]; then protect_device_identity agent_invoke uninstall || true; fi
  agent_remove_install
  msg_ok "Agent and its renewal task removed."
  if [ "$revoke" = "y" ] || [ "$revoke" = "Y" ]; then
    echo "the licence lease was revoked on this machine."
  else
    echo "hint: the licence was kept in ~/.mapsim, so the Agent reinstalls and reactivates without a new serial."
  fi
}

uninstall_ea() {
  if [ ! -f "$EA_STATE" ]; then
    msg_info "no Expert is recorded as installed on this machine."
    rm -f "$EA_CACHE_FILE" 2>/dev/null || true
    return
  fi
  if mt5_running; then
    msg_warn "MetaTrader 5 is running and locks the Expert files."
    echo "hint: close MetaTrader 5 completely, then choose this again. Nothing was changed."
    return
  fi
  folders=$(ea_state_value EA_MQL5)
  [ -z "$folders" ] && folders=$(ea_find_mql5 2>/dev/null | tr '\n' ' ')
  echo "Expert will be removed from these MetaTrader folders:"
  old_ifs=$IFS
  IFS=' '
  for d in $folders; do [ -n "$d" ] && echo "  $d"; done
  IFS=$old_ifs
  a=$(ask_default "n" "remove the Expert Advisor? your charts and settings are kept (y/n, 0 = back)")
  if wants_back "$a"; then echo "back to the main menu."; return; fi
  if [ "$a" != "y" ] && [ "$a" != "Y" ]; then echo "cancelled."; return; fi
  uninstall_ea_silent
  msg_ok "Expert Advisor removed from MetaTrader."
  echo "hint: shared files were left on purpose: Libraries/sqlite3.dll and any Include headers other tools may use."
  echo "hint: restart MetaTrader 5 to refresh its Navigator list."
}

uninstall_menu() {
  a=$(ask_default "n" "remove the Mapsim_BOT control center itself (its file and command)? (y/n, 0 = back)")
  if wants_back "$a"; then echo "back to the main menu."; return; fi
  if [ "$a" != "y" ] && [ "$a" != "Y" ]; then echo "cancelled."; return; fi
  remove_command_link
  rm -f "$MENU_DEST" "$LEGACY_MENU_DEST"
  if [ ! -d "$AGENT_DIR" ]; then rmdir "$HOME/.local/share/MapsimBOT" 2>/dev/null || true; fi
  msg_ok "the control center was removed; you can now close this window."
  echo "hint: install it again from the dashboard website at any time."
  MENU_REMOVED=1
}

clear_logs_caches() {
  n=0
  for t in "$UPDATE_LOG_FILE" "$LOG_FILE" "$LOG_FILE.err" "$UPDATE_CACHE_FILE" "$EA_CACHE_FILE" \
           "$LICENSE_DIR/agent.log" "$AGENT_DIR/__pycache__"; do
    if [ -e "$t" ]; then rm -rf "$t" 2>/dev/null || true; n=$((n + 1)); fi
  done
  for j in "$LICENSE_DIR"/snapshot.before-*.json; do
    [ -e "$j" ] || continue
    rm -f "$j" 2>/dev/null || true
    n=$((n + 1))
  done
  msg_ok "cleared $n log/cache item(s); everything keeps working."
}

uninstall_keep_data() {
  a=$(ask_default "n" "uninstall the dashboard, Agent, menu and Expert but KEEP your licence and database? (y/n, 0 = back)")
  if wants_back "$a"; then echo "back to the main menu."; return; fi
  if [ "$a" != "y" ] && [ "$a" != "Y" ]; then echo "cancelled."; return; fi
  remove_all_keep_data
  msg_ok "Mapsim uninstalled. Licence and analysis database were kept."
  echo "hint: install again from the website and the same licence is reused (no new rebind)."
}

uninstall_clean() {
  a=$(ask_default "n" "the clean uninstall removes EVERYTHING including your licence and analysis database (a backup is written first). Continue? (y/n, 0 = back)")
  if wants_back "$a"; then echo "back to the main menu."; return; fi
  if [ "$a" != "y" ] && [ "$a" != "Y" ]; then echo "cancelled."; return; fi
  zip=$(backup_user_data)
  if [ -n "$zip" ]; then msg_ok "backup written: $zip"; else echo "no user data was found to back up."; fi
  if [ -f "$AGENT_BIN" ] || [ -f "$AGENT_PY" ]; then agent_invoke uninstall || true; fi
  remove_all_keep_data
  rm -rf "$APP_ROOT" 2>/dev/null || true
  if [ "$OS" = Darwin ]; then rm -rf "$HOME/Library/Application Support/MapsimDashboard" 2>/dev/null || true; fi
  rm -rf "$CONFIG_DIR" "$LICENSE_DIR" 2>/dev/null || true
  msg_ok "Mapsim removed completely (MT5 itself and your charts were not touched)."
  MENU_REMOVED=1
}

# ---------------------------------------------------------------- interactive

choose_port() {
  p=$(ask_default "8765" "port (0 = back)")
  while true; do
    if wants_back "$p"; then
      return 1
    fi
    case "$p" in
      ''|*[!0-9]*)
        echo "error: port must be a number between 1 and 65535." >&2
        p=$(ask_default "8765" "port (0 = back)")
        continue
        ;;
    esac
    if [ "$p" -lt 1 ] || [ "$p" -gt 65535 ]; then
      echo "error: port must be between 1 and 65535." >&2
      p=$(ask_default "8765" "port (0 = back)")
      continue
    fi
    # Our own running dashboard already owns its port; switching to it needs
    # no "busy" complaint.
    if [ "$p" = "$(current_port)" ] && [ -n "$(dashboard_pid)" ]; then
      echo "$p"
      return 0
    fi
    if ! port_listening "$p"; then
      echo "$p"
      return 0
    fi
    echo "port $p is busy." >&2
    p=$(ask_default "$((p + 1))" "choose another port (0 = back)")
  done
}

menu_start() {
  if ! is_installed; then
    echo "the dashboard is not installed yet - install it first (menu 4)."
    return
  fi
  if ! license_prepare; then
    return
  fi
  echo "how should the dashboard be reachable?"
  echo "  1) local only   (this computer, http://127.0.0.1)"
  echo "  2) internet     (any device + this computer, sign in with the license)"
  m=$(ask_default "1" "choose 1 or 2 (0 = back)")
  if wants_back "$m"; then
    echo "back to the main menu."
    return
  fi
  if [ "$m" = "2" ]; then
    bind="0.0.0.0"
  else
    bind="127.0.0.1"
  fi
  if ! port=$(choose_port); then
    echo "back to the main menu."
    return
  fi
  old_pid=$(dashboard_pid)
  if [ -n "$old_pid" ]; then
    echo "the dashboard is already running (pid $old_pid, port $(current_port), bind $(current_bind || echo 127.0.0.1))."
    a=$(ask_default "y" "stop it and restart with the new settings? (y/n, 0 = back)")
    if wants_back "$a"; then
      echo "back to the main menu."
      return
    fi
    if [ "$a" != "y" ] && [ "$a" != "Y" ]; then
      echo "cancelled - the running dashboard was not changed."
      return
    fi
    stop_dashboard --force
  fi
  start_dashboard "$bind" "$port"
}

menu_disk() {
  echo "server disk usage:"
  df -h / "$HOME" 2>/dev/null | awk 'NR==1 || !seen[$1]++'
  echo ""
  echo "dashboard folders:"
  for d in "$APP_ROOT" "$CONFIG_DIR"; do
    if [ -e "$d" ]; then
      du -sh "$d" 2>/dev/null || true
    fi
  done
  for f in "$LOG_FILE" "$LOG_FILE.err" "$(app_log_file)"; do
    if [ -f "$f" ]; then
      echo "log file: $(du -h "$f" 2>/dev/null | awk '{print $1}') ($f)"
    fi
  done
  echo "logs are trimmed automatically above 256 KB (the newest lines are kept)."
  bases=$(mt5_bases 2>/dev/null || true)
  if [ -n "$bases" ]; then
    echo ""
    echo "MetaTrader (Wine) drives:"
    old_ifs=$IFS
    IFS='
'
    for d in $bases; do
      echo "  $(du -sh "$d" 2>/dev/null | awk '{print $1}')  $d"
    done
    IFS=$old_ifs
  fi
}

menu_snapshot() {
  if ! is_installed; then
    echo "the dashboard is not installed yet - install it first (menu 4)."
    return
  fi
  cur=$(current_snapshot)
  det=$(find_snapshot)
  if [ -n "$cur" ]; then
    if [ -f "$cur" ]; then
      echo "saved snapshot : $cur ($(file_age "$cur"))"
    else
      echo "saved snapshot : $cur (missing)"
    fi
  else
    echo "saved snapshot : not set (auto-detect is used)"
  fi
  if [ -n "$det" ]; then
    echo "detected       : $det ($(file_age "$det"))"
  else
    echo "detected       : nothing (no MQL5/Files/MapsimLive/snapshot.json yet)"
  fi
  echo "  1) use the detected file"
  printf '  2) enter a path (snapshot.json, MT5 folder, or C:\\Program Files\\MetaTrader 5)\n'
  echo "  3) clear (let the dashboard search by itself)"
  m=$(ask_default "1" "choose 1, 2 or 3 (0 = back)")
  if wants_back "$m"; then
    echo "back to the main menu."
    return
  fi
  case "$m" in
    1)
      if [ -z "$det" ]; then
        echo "nothing was detected - the saved value was not changed."
        return
      fi
      new="$det"
      ;;
    2)
      printf '%s' 'path (0 = back): ' >&2
      IFS= read -r typed || typed=""
      if wants_back "$typed"; then
        echo "back to the main menu."
        return
      fi
      if [ -z "$typed" ]; then
        echo "cancelled."
        return
      fi
      new=$(resolve_snapshot_input "$typed")
      if [ -z "$new" ]; then
        echo "cancelled."
        return
      fi
      if [ ! -f "$new" ]; then
        echo "not found yet: $new"
        a=$(ask_default "y" "save this path anyway? (y/n, 0 = back)")
        if wants_back "$a"; then
          echo "back to the main menu."
          return
        fi
        if [ "$a" != "y" ] && [ "$a" != "Y" ]; then
          echo "cancelled."
          return
        fi
      fi
      ;;
    3)
      new=""
      ;;
    *)
      echo "cancelled."
      return
      ;;
  esac
  bind=$(current_bind); [ -z "$bind" ] && bind="127.0.0.1"
  write_env_file "$bind" "$new"
  if [ -n "$new" ]; then
    echo "saved: snapshot = $new"
  else
    echo "saved: snapshot = auto-detect"
  fi
  if [ -n "$(dashboard_pid)" ]; then
    a=$(ask_default "y" "restart the dashboard now? (y/n, 0 = back)")
    if wants_back "$a"; then
      echo "back to the main menu."
      return
    fi
    if [ "$a" = "y" ] || [ "$a" = "Y" ]; then
      if ! port=$(choose_port); then
        echo "the dashboard was not restarted (menu 2 to start it later)."
        return
      fi
      if ! license_prepare; then
        echo "the dashboard was not restarted."
        return
      fi
      stop_dashboard --force
      start_dashboard "$bind" "$port"
    fi
  fi
}

menu_configure() {
  if ! is_installed; then
    echo "the dashboard is not installed yet - install it first (menu 4)."
    return
  fi
  echo "current bind: $(current_bind || echo 127.0.0.1)"
  echo "internet access is protected by an access key this menu creates once and"
  echo "keeps in ~/.mapsim/dashboard.access; the ready link below carries it."
  echo "  1) local only"
  echo "  2) internet (any device on your network / the internet)"
  m=$(ask_default "1" "choose 1 or 2 (0 = back)")
  if wants_back "$m"; then
    echo "back to the main menu."
    return
  fi
  running=""
  [ -n "$(dashboard_pid)" ] && running=1
  if [ "$m" = "2" ]; then
    write_env_file "0.0.0.0"
    if [ -n "$(stored_access_key)" ]; then
      echo "saved: internet access on 0.0.0.0."
      echo "ready link: $(access_url)"
      echo "the key is inside that link - do not post it in a public place."
    else
      msg_problem "the access key could not be created, so internet access cannot start."
      echo "hint: check that $LICENSE_DIR is writable, then choose this again."
      return
    fi
  else
    write_env_file "127.0.0.1"
    echo "saved: local only."
  fi
  if [ -n "$running" ]; then
    a=$(ask_default "y" "restart the dashboard now? (y/n, 0 = back)")
    if wants_back "$a"; then
      echo "back to the main menu."
      return
    fi
    if [ "$a" = "y" ] || [ "$a" = "Y" ]; then
      if ! port=$(choose_port); then
        echo "the dashboard was not restarted (menu 2 to start it later)."
        return
      fi
      if ! license_prepare; then
        echo "the dashboard was not restarted."
        return
      fi
      stop_dashboard --force
      start_dashboard "$(current_bind)" "$port"
    fi
  fi
}

menu_service_install() {
  if ! is_installed; then
    echo "the dashboard is not installed yet - install it first (menu 4)."
    return
  fi
  if ! license_prepare; then
    echo "the service was not installed."
    return
  fi
  # The unit starts the dashboard at every boot, so the key has to exist before
  # it does: a non-loopback bind without one refuses to start, and systemd would
  # retry a process that can never come up.
  if ! ensure_access_key "$(current_bind)"; then
    msg_problem "the access key could not be created - the service may not start."
  fi
  service_install
  echo "service installed and enabled: the dashboard starts now and at every boot/login."
}

service_log_hint() {
  case "$OS" in
    Darwin) echo "$LOG_FILE and the macOS unified log (log show --last 1h --predicate 'process == \"MapsimDashboard\"')" ;;
    Linux)
      if [ "$(id -u)" -eq 0 ]; then
        echo "$LOG_FILE and journalctl -u $SERVICE_NAME -n 50"
      else
        echo "$LOG_FILE and journalctl --user -u $SERVICE_NAME -n 50"
      fi
      ;;
  esac
}

service_status() {
  echo "auto-start service:"
  if service_installed; then
    echo "  installed : yes"
    echo "  manager   : $(service_manager_label)"
    if service_enabled; then
      echo "  enabled   : yes (starts at the next boot/login)"
    else
      echo "  enabled   : no (choose 6 to enable it)"
    fi
    if service_running; then
      echo "  running   : yes (pid $(dashboard_pid || echo '?'))"
    else
      echo "  running   : no"
    fi
  else
    echo "  installed : no (choose 2 to install it)"
    echo "  enabled   : -"
    echo "  running   : -"
  fi
  pid=$(dashboard_pid)
  port=$(current_port)
  if [ -n "$pid" ]; then
    echo "  dashboard : pid $pid, port $port"
    echo "  url       : $(access_url)"
  else
    echo "  dashboard : not running"
  fi
  echo "  logs      : $(service_log_hint)"
}

# One service action from the submenu; asks nothing, prints what it did.
menu_service_action() {
  action=$1
  if ! is_installed; then
    echo "the dashboard is not installed yet - install it first (menu 4)."
    return
  fi
  if ! service_installed; then
    echo "the auto-start service is not installed - choose 2 first."
    return
  fi
  port=$(current_port)
  case "$action" in
    start|restart)
      if [ "$OS" = "Darwin" ] && ! service_enabled; then
        echo "the service is disabled - choose 6 to enable it first."
        return
      fi
      if ! license_prepare; then
        echo "the service was not $action-ed."
        return
      fi
      ;;
  esac
  case "$action" in
    start)
      service_start
      echo "start requested."
      if wait_dashboard "$port" 15; then
        echo "dashboard is up: $(access_url)"
      else
        echo "it did not answer on port $port - see status (1) and the service logs."
      fi
      ;;
    stop)
      service_stop
      # Kill anything the manager left behind (bootloader child, manual copy).
      stop_dashboard --force >/dev/null 2>&1 || true
      echo "service stopped. It starts again at the next boot/login while it is enabled."
      ;;
    restart)
      service_restart
      echo "restart requested."
      if wait_dashboard "$port" 15; then
        echo "dashboard is up: $(access_url)"
      else
        echo "it did not answer on port $port - see status (1) and the service logs."
      fi
      ;;
    enable)
      service_enable
      echo "enabled: the dashboard starts automatically at the next boot/login."
      ;;
    disable)
      service_disable
      echo "disabled: it will not start automatically any more. The running dashboard keeps running until you stop it (4)."
      ;;
  esac
}

menu_service() {
  while true; do
    if [ -t 1 ]; then clear; fi
    echo ""
    echo "auto-start service"
    if service_installed; then
      if service_enabled; then se="enabled"; else se="disabled"; fi
      if service_running; then sr="running"; else sr="stopped"; fi
      echo "  installed, $se, $sr (port $(current_port))"
    else
      echo "  not installed"
    fi
    echo ""
    echo "  1) Status / details"
    echo "  2) Install and enable (start now and at every boot/login)"
    echo "  3) Start now"
    echo "  4) Stop now"
    echo "  5) Restart now"
    echo "  6) Enable at boot/login"
    echo "  7) Disable at boot/login"
    m=$(ask_default "1" "choose 1-7 (0 = back)")
    if wants_back "$m"; then
      echo "back to the main menu."
      return
    fi
    case "$m" in
      1) service_status ;;
      2) menu_service_install ;;
      3) menu_service_action start ;;
      4) menu_service_action stop ;;
      5) menu_service_action restart ;;
      6) menu_service_action enable ;;
      7) menu_service_action disable ;;
      *) echo "please choose 1-7." ;;
    esac
    printf '%s' "press Enter to continue..."
    IFS= read -r _ || { echo ""; return; }
  done
}

menu_service_remove() {
  if ! service_installed; then
    echo "no service is installed."
    return
  fi
  a=$(ask_default "y" "remove the auto-start service? (y/n, 0 = back)")
  if wants_back "$a"; then
    echo "back to the main menu."
    return
  fi
  if [ "$a" = "y" ] || [ "$a" = "Y" ]; then
    service_remove
    echo "service removed (the app itself stays installed)."
  fi
}

menu_uninstall() {
  while true; do
    if [ -t 1 ]; then clear; fi
    show_title
    ui_top
    ui_head "Uninstall - what stays and what goes"
    if [ -d "$(app_data_dir)/MapsimReports" ]; then
      db_row="present (kept unless clean uninstall)"
    else
      db_row="none yet"
    fi
    if [ -f "$AGENT_LEASE" ]; then
      lic_row="active (kept unless clean uninstall)"
    else
      lic_row="none"
    fi
    ui_row "Database" "$db_row"
    ui_row "Licence" "$lic_row"
    ui_sep
    ui_item 1 "Uninstall the dashboard (keeps licence and database)"
    ui_item 2 "Uninstall the License Agent"
    ui_item 3 "Uninstall the Expert Advisor (from MetaTrader 5)"
    ui_item 4 "Uninstall the control center menu"
    ui_item 5 "Remove logs and caches only (safe housekeeping)"
    ui_sep
    ui_item 6 "Uninstall everything - KEEP licence and database"
    ui_item 7 "Clean uninstall - BACK UP, then remove everything"
    ui_sep
    ui_item 0 "Back to the main menu"
    ui_bottom
    printf '\n%s' "${CYAN}Enter Number Of List:${NC} "
    if ! IFS= read -r c; then echo ""; exit 0; fi
    case "$c" in
      0) return ;;
      1) uninstall_dashboard ;;
      2) uninstall_agent ;;
      3) uninstall_ea ;;
      4) uninstall_menu ;;
      5) clear_logs_caches ;;
      6) uninstall_keep_data ;;
      7) uninstall_clean ;;
      *) msg_warn "please choose 0-7." ;;
    esac
    if [ "${MENU_REMOVED:-0}" = "1" ]; then
      echo "the control center was removed; you can close this window."
      return
    fi
    printf '%s' "${CYAN}Press Enter to continue...${NC}"
    IFS= read -r _ || { echo ""; exit 0; }
  done
}

menu_main() {
  update_startup
  if [ "$(update_policy)" = "auto" ] && ! update_timer_installed; then
    update_timer_sync
  fi
  while true; do
    if [ -t 1 ]; then clear; fi
    pid=$(dashboard_pid)
    if [ -n "$pid" ]; then
      st_plain="running (pid $pid)"
      st="${GREEN}$st_plain${NC}"
    else
      st_plain="stopped"
      st="${RED}$st_plain${NC}"
    fi
    if is_installed; then
      app_plain="installed"
      app="${GREEN}$app_plain${NC}"
    else
      app_plain="not installed"
      app="${RED}$app_plain${NC}"
    fi
    bind=$(current_bind)
    port=$(current_port)
    if [ "$bind" = "0.0.0.0" ]; then
      acc="internet (0.0.0.0) - port $port"
    else
      acc="local only - port $port"
    fi
    disk=$(disk_summary)
    [ -z "$disk" ] && disk="unknown"
    pct=$(disk_usage_pct)
    case "$pct" in
      ''|*[!0-9]*) pct=0 ;;
    esac
    if [ "$pct" -ge 90 ]; then
      disk_col="$RED"
    elif [ "$pct" -ge 75 ]; then
      disk_col="$YELLOW"
    else
      disk_col="$GREEN"
    fi
    snap=$(current_snapshot)
    [ -z "$snap" ] && snap=$(find_snapshot)
    if [ -n "$snap" ] && [ -f "$snap" ]; then
      snap_plain="ok ($(file_age "$snap"))"
      snap_col="${GREEN}$snap_plain${NC}"
    elif [ -n "$snap" ]; then
      snap_plain="missing"
      snap_col="${RED}$snap_plain${NC}"
    else
      snap_plain="not found"
      snap_col="${RED}$snap_plain${NC}"
    fi
    if license_saved; then
      lic_plain="ready"
      lic_col="${GREEN}$lic_plain${NC}"
    else
      lic_plain="not built"
      lic_col="${RED}$lic_plain${NC}"
    fi
    # The Expert's own licence: taken from the Agent, which reads it locally.
    agent_plain=$(agent_summary)
    case "$agent_plain" in
      ACTIVE*) agent_col="${GREEN}$agent_plain${NC}" ;;
      "not activated") agent_col="${YELLOW}$agent_plain${NC}" ;;
      *) agent_col="${RED}$agent_plain${NC}" ;;
    esac
    if service_installed; then
      if service_enabled; then svc_state="enabled"; else svc_state="disabled"; fi
      if service_running; then svc_run="running"; else svc_run="stopped"; fi
      svc_plain="installed, $svc_state, $svc_run"
      if [ "$svc_run" = "running" ]; then
        svc_col="${GREEN}$svc_plain${NC}"
      else
        svc_col="${YELLOW}$svc_plain${NC}"
      fi
    else
      svc_plain="not installed"
      svc_col="${YELLOW}$svc_plain${NC}"
    fi

    show_title
    ui_top
    ui_row "Dashboard" "$st_plain" "$st"
    ui_row "App" "$app_plain" "$app"
    ui_row "Service" "$svc_plain" "$svc_col"
    ui_row "Dashboard login" "$lic_plain" "$lic_col"
    ui_row "Expert lic" "$agent_plain" "$agent_col"
    ui_row "Access" "$acc" "${CYAN}$acc${NC}"
    ui_row "URL" "$(access_url)"
    ui_row "Snapshot" "$snap_plain" "$snap_col"
    ui_row "Disk" "$disk" "${disk_col}$disk${NC}"
    # ---------------------------------------------------------------- versions
    # The three parts of the product are shown together, with the version that is
    # installed next to the one GitHub publishes, so "am I current?" is answered by
    # one look instead of by three different menus.
    ui_sep
    ui_head "Versions & updates"
    dash_latest="${UPDATE_LATEST:-}"
    [ -z "$dash_latest" ] && dash_latest=$(latest_version || true)
    version_row "$(installed_version || true)" "$dash_latest"
    ui_row "Dashboard version" "$VR_TEXT" "$(version_color "$VR_KIND")$VR_TEXT${NC}"
    d_kind="$VR_KIND"
    version_row "$MENU_VERSION" "${MENU_REMOTE_VERSION:-}"
    ui_row "Menu version" "$VR_TEXT" "$(version_color "$VR_KIND")$VR_TEXT${NC}"
    m_kind="$VR_KIND"
    ea_ver=$(ea_installed_version)
    # A version number says which tag was installed; the build beside it says which of
    # the published CPU targets landed here, and the digest proves it is the file the
    # catalogue recorded rather than a copy of something else.
    ea_note=""
    ea_tg=$(ea_installed_target)
    [ -n "$ea_tg" ] && ea_note=" [$ea_tg]"
    ea_dg=$(ea_state_value EA_SHA256)
    [ -n "$ea_dg" ] && ea_note="$ea_note ($(printf '%s' "$ea_dg" | cut -c1-8))"
    version_row "$ea_ver" "$(ea_latest_version)"
    [ -n "$ea_ver" ] && VR_TEXT="$VR_TEXT$ea_note"
    ui_row "Expert version" "$VR_TEXT" "$(version_color "$VR_KIND")$VR_TEXT${NC}"
    e_kind="$VR_KIND"
    pol=$(update_policy)
    ui_row "Policy" "$pol" "${CYAN}$pol${NC}"
    upd=0
    for k in $d_kind $m_kind $e_kind; do
      [ "$k" = "update" ] && upd=$((upd + 1))
    done
    if [ "$upd" -gt 0 ]; then
      if [ "$upd" -eq 1 ]; then
        upd_text="1 part can be updated - press U"
      else
        upd_text="$upd parts can be updated - press U"
      fi
      ui_row "Update" "$upd_text" "${YELLOW}$upd_text${NC}"
    else
      upd_text="everything is up to date"
      ui_row "Update" "$upd_text" "${GREEN}$upd_text${NC}"
    fi
    ui_sep
    ui_item "1" "Status"
    ui_item "2" "Start dashboard"
    ui_item "3" "Stop dashboard"
    ui_item "4" "Install / update dashboard"
    ui_item "5" "Service management (start/stop/restart/enable/disable)"
    ui_item "6" "Remove auto-start service"
    ui_item "7" "Access mode (local / internet)"
    ui_item "8" "Uninstall / remove (menu, dashboard, agent, Expert)"
    ui_item "9" "Expert Advisor: install / update"
    ui_item "10" "Expert Advisor: version check"
    ui_item "11" "Disk space / server storage"
    ui_item "12" "Snapshot file / data source"
    ui_item "13" "License (one serial: Expert + dashboard)"
    ui_item "14" "Update policy (notify / auto / off)"
    ui_item "U" "Update everything now (menu + dashboard + Expert)"
    ui_item "15" "Exit"
    ui_bottom
    printf '%s\n' "${CYAN}tip: type 0 inside any option to return to this menu.${NC}"
    printf '\n%s' "${CYAN}Enter Number Of List:${NC} "
    if ! IFS= read -r c; then
      echo ""
      echo "bye."
      exit 0
    fi
    case "$c" in
      1) show_status ;;
      2) menu_start ;;
      3) stop_dashboard ;;
      4) download_and_install ;;
      5) menu_service ;;
      6) menu_service_remove ;;
      7) menu_configure ;;
      8) menu_uninstall ;;
      9) menu_ea_install ;;
      10) menu_ea_status ;;
      11) menu_disk ;;
      12) menu_snapshot ;;
      13) menu_license ;;
      14) menu_update_policy ;;
      U|u) update_all_now ;;
      15) echo "bye."; exit 0 ;;
      *) msg_warn "please choose 1-15 or U." ;;
    esac
    if [ "${MENU_REMOVED:-0}" = "1" ]; then
      echo "the control center was removed; you can close this window."
      break
    fi
    printf '%s' "${CYAN}Press Enter to continue...${NC}"
    IFS= read -r _ || { echo ""; exit 0; }
  done
}

# ---------------------------------------------------------------- bootstrap

bootstrap() {
  public=0
  service=0
  launch=1
  for arg in "$@"; do
    case "$arg" in
      --public) public=1 ;;
      --service) service=1 ;;
      --no-launch) launch=0 ;;
      --version=*) WANT_VERSION="${arg#--version=}" ;;
      --remove-service) service_remove; echo "service removed."; exit 0 ;;
      --uninstall) uninstall_everything; exit 0 ;;
      *) echo "error: unknown option: $arg" >&2; exit 2 ;;
    esac
  done

  need curl
  need uname
  if ! is_installed; then
    download_and_install || exit 1
  else
    write_wrapper
    install_self
    install_command_link
  fi
  # Re-running install.sh refreshes the menu itself; applying the stored policy
  # here means 'auto' gets its hourly check without anyone opening the menu.
  update_timer_sync

  if [ "$public" -eq 1 ]; then
    write_env_file "0.0.0.0"
    echo "public access: reachable from other devices on 0.0.0.0."
    echo "  ready link: $(access_url)"
    echo "  the link carries the access key - open it as it is."
  fi

  if [ "$service" -eq 1 ]; then
    service_install
    echo "service installed: starts automatically at boot/login."
    if ! license_ready; then
      echo "note: the dashboard needs a valid Mapsim license before it runs."
      echo "      open $MENU_CMD and choose 13 (License)."
    fi
  elif [ "$launch" -eq 1 ]; then
    if [ -z "$(dashboard_pid)" ]; then
      echo ""
      if ! license_ready; then
        echo "the dashboard was not started: a valid Mapsim license is required."
        echo "open the control center and choose 13 (License):  $MENU_CMD"
      else
        echo "starting the dashboard (local mode) ..."
        port=8765
        if port_listening "$port" && ! dashboard_up "$port"; then
          port=8766
          echo "note: port 8765 is busy, using $port."
        fi
        bind=$(current_bind); [ -z "$bind" ] && bind="127.0.0.1"
        start_dashboard "$bind" "$port"
      fi
    else
      echo "the dashboard is already running (pid $(dashboard_pid))."
    fi
  fi

  echo ""
  if path_has_local_bin; then
    echo "done. From now on manage everything with:  $MENU_CMD"
  else
    echo "done. Manage everything with:  $LOCAL_BIN/$MENU_CMD"
    echo "this terminal needs:  export PATH=\"\$HOME/.local/bin:\$PATH\""
    echo "new terminals find $MENU_CMD automatically."
  fi
}

# ---------------------------------------------------------------- entrypoint

case "${1:-}" in
  --bootstrap)
    shift
    bootstrap "$@"
    ;;
  --status)
    show_status
    ;;
  --stop)
    stop_dashboard --force
    ;;
  --auto-update)
    auto_update_run
    ;;
  # Which published Expert build this machine should be given: portable (default),
  # best (the deepest instruction set this CPU proves it has) or a target name. The
  # value lives for the whole run, so item 9 installs that build and the menu can be
  # opened straight from the command line with the choice already made.
  --expert-build|--build)
    shift
    EA_BUILD_REQUEST="${1:-}"
    if [ -z "$EA_BUILD_REQUEST" ]; then
      echo "error: --expert-build needs portable, best or a published target name." >&2
      exit 2
    fi
    trim_logs
    menu_main
    ;;
  # The dashboard's update button lands here. It is the same work the menu's U key
  # does - pressed by a person who asked for it - so it ignores the stored policy:
  # 'notify' must not talk back to someone who just clicked Update.
  --update-now)
    update_all_now
    ;;
  ""|-i|--menu)
    trim_logs
    menu_main
    ;;
  *)
    echo "usage: $MENU_CMD [--bootstrap ...] [--status] [--stop] [--auto-update] [--update-now] [--expert-build portable|best|<target>]" >&2
    exit 2
    ;;
esac
