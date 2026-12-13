#!/usr/bin/env bash
# FortiClient VPN / split tunnel diagnostics for macOS (works fully offline)
#
# Usage:
#   sudo ./vpn-diagnose.sh auto               # recommended, see flow below
#   sudo ./vpn-diagnose.sh snapshot [label]   # one-off capture + tests
#
# auto flow:
#   1. pre-vpn     : baseline capture + tests (run this BEFORE connecting VPN)
#   2. waits until FortiClient brings up a new VPN interface
#   3. vpn-full    : capture + tests with FortiClient's own routes
#   4. runs forticlient-split-tunnel.sh on
#   5. split-on    : capture + tests after split
#   6. monitor     : watches whether FortiClient re-pushes full-tunnel routes
#
# Env overrides:
#   TARGETS="10.1.2.3 10.1.2.4:443"   internal hosts (host or host:port)
#   NAMES="intranet.corp.local"        internal DNS names
#   NO_SPLIT=1                         auto mode without applying split
#   VPN_WAIT_TIMEOUT=600               seconds to wait for VPN in auto mode
#   MONITOR_SECS=60                    route stability monitor duration
#
# Output: logs/vpn-diag/<timestamp>/{full.log,summary.txt}
# Logs contain IPs / DNS servers; mask them before sharing if needed.

set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SPLIT_SCRIPT="${SCRIPT_DIR}/forticlient-split-tunnel.sh"
LOG_ROOT="${LOG_ROOT:-$(cd "${SCRIPT_DIR}/.." && pwd)/logs/vpn-diag}"

# ---------------------------------------------------------------------------
# Customize: internal resources to test (host or host:port)
# ---------------------------------------------------------------------------
INTERNAL_TARGETS=(
  # "10.1.2.3"
  # "10.1.2.3:443"
)
INTERNAL_DNS_NAMES=(
  # "intranet.example.local"
)

PUBLIC_IPS=("1.1.1.1" "8.8.8.8")
PUBLIC_NAMES=("www.google.com" "github.com")

VPN_WAIT_TIMEOUT="${VPN_WAIT_TIMEOUT:-600}"
MONITOR_SECS="${MONITOR_SECS:-60}"

[[ -n "${TARGETS:-}" ]] && read -r -a INTERNAL_TARGETS <<<"$TARGETS"
[[ -n "${NAMES:-}" ]] && read -r -a INTERNAL_DNS_NAMES <<<"$NAMES"

RUN_DIR="${LOG_ROOT}/$(date '+%Y%m%d-%H%M%S')"
LOG="${RUN_DIR}/full.log"
SUMMARY="${RUN_DIR}/summary.txt"
PHASE="init"

IPV4_RE='^([0-9]{1,3}\.){3}[0-9]{1,3}$'

# ---------------------------------------------------------------------------
# Logging helpers
# ---------------------------------------------------------------------------
fix_log_owner() {
  local owner="${SUDO_USER:-}"
  if [[ -z "$owner" || "$owner" == "root" ]]; then
    owner="$(stat -f %Su /dev/console 2>/dev/null || true)"
  fi
  if [[ -n "$owner" && "$owner" != "root" && -d "$LOG_ROOT" ]]; then
    chown -R "$owner" "$(dirname "$LOG_ROOT")" 2>/dev/null || true
  fi
}

init_logs() {
  if ! mkdir -p "$RUN_DIR" 2>/dev/null || ! : >"$LOG" 2>/dev/null; then
    echo "Cannot write to $RUN_DIR (owned by root from an earlier sudo run?)."
    echo "Fix with: sudo chown -R \"\$USER\" \"$(dirname "$LOG_ROOT")\""
    exit 1
  fi
  : >"$SUMMARY"
  trap fix_log_owner EXIT
  trap 'echo; say "Interrupted."; exit 130' INT TERM
}

finish_logs() {
  fix_log_owner
  echo
  echo "Logs saved:"
  echo "  $SUMMARY"
  echo "  $LOG"
}

say() {
  printf '[%s] %s\n' "$(date '+%H:%M:%S')" "$*" | tee -a "$LOG"
}

section() {
  {
    echo
    echo "=================================================================="
    echo "== $* ($(date '+%Y-%m-%d %H:%M:%S'))"
    echo "=================================================================="
  } >>"$LOG"
  say "---- $* ----"
}

# Run a command and append its output to the full log only.
capture() {
  {
    echo
    echo "\$ $*"
    "$@" 2>&1
    echo "(exit $?)"
  } >>"$LOG"
}

# Run a test; PASS/FAIL goes to screen + summary, output to full log.
check() {
  local name="$1"; shift
  local out rc status
  out="$("$@" 2>&1)"
  rc=$?
  {
    echo
    echo "### CHECK [$PHASE] $name"
    echo "\$ $*"
    echo "$out"
    echo "(exit $rc)"
  } >>"$LOG"
  status=PASS
  [[ $rc -eq 0 ]] || status=FAIL
  printf '[%-10s] %-4s %s\n' "$PHASE" "$status" "$name" | tee -a "$SUMMARY"
  return $rc
}

info() {
  printf '[%-10s] INFO %s\n' "$PHASE" "$*" | tee -a "$SUMMARY" >>"$LOG"
  printf '[%-10s] INFO %s\n' "$PHASE" "$*"
}

# ---------------------------------------------------------------------------
# Network helpers
# ---------------------------------------------------------------------------
route_iface() {
  route -n get "$1" 2>/dev/null | awk '/interface:/{print $2}'
}

route_gw() {
  route -n get "$1" 2>/dev/null | awk '/gateway:/{print $2}'
}

# Prints "<device> <router>" for the first physical service with a router.
physical_gateway() {
  local service device router
  while IFS= read -r service; do
    [[ -z "$service" || "$service" == \** ]] && continue
    device="$(networksetup -listallhardwareports | awk -v sport="$service" '
      $0 == "Hardware Port: " sport {want=1; next}
      want && /^Device: / {print $2; exit}
      /^Hardware Port: / {want=0}
    ')"
    case "$device" in en*|bridge*) ;; *) continue ;; esac
    router="$(networksetup -getinfo "$service" 2>/dev/null | awk -F': ' '/^Router/{print $2; exit}')"
    if [[ "$router" =~ $IPV4_RE ]]; then
      echo "$device $router"
      return 0
    fi
  done < <(networksetup -listallnetworkservices | sed '1d')
  return 1
}

vpn_ifaces_with_ipv4() {
  local i
  for i in $(ifconfig -l); do
    case "$i" in
      utun*|ppp*|ipsec*)
        ifconfig "$i" 2>/dev/null | grep -q 'inet ' && echo "$i"
        ;;
    esac
  done
}

vpn_already_up() {
  case "$(route_iface default)" in
    utun*|ppp*|ipsec*) return 0 ;;
  esac
  full_tunnel_routes_present && return 0
  # Split already applied: default is local, but VPN DNS is still bound to a utun
  [[ -n "$(vpn_dns_servers)" ]]
}

# Prints "<ip> <iface>" for DNS servers bound to a VPN interface.
vpn_dns_servers() {
  scutil --dns 2>/dev/null | awk '
    /^resolver #/ {n=0; delete ns}
    /nameserver\[[0-9]+\]/ {ns[n++]=$3}
    /if_index/ && $4 ~ /^\((utun|ppp|ipsec)/ {
      iface=$4; gsub(/[()]/, "", iface)
      for (i=0; i<n; i++) print ns[i], iface
    }
  ' | sort -u
}

full_tunnel_routes_present() {
  netstat -rn -f inet | awk '$1=="0/1" || $1=="128.0/1" || $1=="0.0.0.0/1" || $1=="128.0.0.0/1" {f=1} END{exit f?0:1}'
}

dns_resolves() {
  local out
  out="$(dig +time=2 +tries=1 +short "$@")"
  echo "$out"
  grep -Eq "$IPV4_RE" <<<"$out"
}

https_ok() {
  curl -sS -o /dev/null -m 8 \
    -w 'http=%{http_code} ip=%{remote_ip} connect=%{time_connect}s total=%{time_total}s\n' \
    "https://$1"
}

ping_ok() {
  ping -c 2 -t 4 "$1"
}

tcp_ok() {
  nc -v -z -G 3 -w 3 "$1" "$2"
}

# ---------------------------------------------------------------------------
# Capture system state
# ---------------------------------------------------------------------------
collect_header() {
  section "HEADER"
  capture sw_vers
  capture uname -a
  capture id
  local plist="/Applications/FortiClient.app/Contents/Info.plist"
  if [[ -f "$plist" ]]; then
    capture defaults read "$plist" CFBundleShortVersionString
  fi
  {
    echo
    echo "INTERNAL_TARGETS: ${INTERNAL_TARGETS[*]:-(none)}"
    echo "INTERNAL_DNS_NAMES: ${INTERNAL_DNS_NAMES[*]:-(none)}"
    echo
    echo "--- INTERNAL_CIDRS from forticlient-split-tunnel.sh ---"
    sed -n '/^INTERNAL_CIDRS=(/,/^)/p' "$SPLIT_SCRIPT" 2>/dev/null
    if [[ -n "${CONFIG_PATH:-}" ]]; then
      echo
      echo "--- CONFIG_PATH=$CONFIG_PATH ---"
      plutil -p "$CONFIG_PATH" 2>&1 || echo "(failed to read config)"
    fi
  } >>"$LOG"
}

collect_state() {
  section "STATE [$PHASE]"
  capture route -n get default
  capture netstat -rn -f inet
  capture netstat -rn -f inet6
  capture ifconfig
  capture scutil --dns
  capture scutil --proxy
  capture networksetup -listnetworkserviceorder

  local service
  while IFS= read -r service; do
    [[ -z "$service" || "$service" == \** ]] && continue
    capture networksetup -getinfo "$service"
    capture networksetup -getdnsservers "$service"
  done < <(networksetup -listallnetworkservices | sed '1d')

  capture pgrep -lif forti
  if [[ $EUID -eq 0 ]]; then
    capture pfctl -s info
    capture pfctl -s rules
    capture pfctl -s nat
  fi

  local state
  for state in "${TMPDIR:-/tmp}/forticlient-split-tunnel/state.env" /tmp/forticlient-split-tunnel/state.env; do
    [[ -f "$state" ]] && capture cat "$state"
  done
}

# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------
run_tests() {
  section "TESTS [$PHASE]"

  info "default route -> gw=$(route_gw default) iface=$(route_iface default)"
  if full_tunnel_routes_present; then
    info "full-tunnel routes (0/1, 128.0/1) PRESENT"
  else
    info "full-tunnel routes (0/1, 128.0/1) absent"
  fi
  info "VPN interfaces with IPv4: $(vpn_ifaces_with_ipv4 | tr '\n' ' ')"

  local pg dev gw
  if pg="$(physical_gateway)"; then
    dev="${pg% *}"
    gw="${pg#* }"
    info "physical: iface=$dev router=$gw"
    check "ping local router $gw" ping_ok "$gw"
  else
    info "physical gateway not detected"
  fi

  local ip
  for ip in "${PUBLIC_IPS[@]}"; do
    info "route $ip -> iface=$(route_iface "$ip") gw=$(route_gw "$ip")"
    check "ping internet $ip" ping_ok "$ip"
  done

  local name
  for name in "${PUBLIC_NAMES[@]}"; do
    check "dns (system) $name" dns_resolves "$name"
    check "dns (@1.1.1.1) $name" dns_resolves @1.1.1.1 "$name"
    check "https $name" https_ok "$name"
  done

  local dns_ip dns_if pg_net
  pg_net=""
  [[ -n "${gw:-}" ]] && pg_net="${gw%.*}."
  while read -r dns_ip dns_if; do
    [[ -z "$dns_ip" ]] && continue
    info "VPN DNS $dns_ip (bound to $dns_if) -> route iface=$(route_iface "$dns_ip")"
    if [[ -n "$pg_net" && "$dns_ip" == "$pg_net"* ]]; then
      info "WARNING: VPN DNS $dns_ip is inside local LAN ${pg_net}0/24 (subnet overlap)"
    fi
    check "dns (@$dns_ip) ${PUBLIC_NAMES[0]}" dns_resolves "@$dns_ip" "${PUBLIC_NAMES[0]}"
    for name in "${INTERNAL_DNS_NAMES[@]}"; do
      [[ -z "$name" ]] && continue
      check "dns (@$dns_ip) $name" dns_resolves "@$dns_ip" "$name"
    done
  done < <(vpn_dns_servers)

  local pub
  pub="$(curl -4 -sS -m 6 https://api.ipify.org 2>>"$LOG")"
  info "public IPv4: ${pub:-(failed)}"

  capture traceroute -n -w 1 -q 1 -m 6 1.1.1.1

  local t host port
  for t in "${INTERNAL_TARGETS[@]}"; do
    [[ -z "$t" ]] && continue
    host="${t%%:*}"
    port=""
    [[ "$t" == *:* ]] && port="${t##*:}"
    info "route $host -> iface=$(route_iface "$host") gw=$(route_gw "$host")"
    check "ping internal $host" ping_ok "$host"
    [[ -n "$port" ]] && check "tcp internal $host:$port" tcp_ok "$host" "$port"
  done

  for name in "${INTERNAL_DNS_NAMES[@]}"; do
    [[ -z "$name" ]] && continue
    check "dns internal $name" dns_resolves "$name"
  done
}

snapshot() {
  PHASE="$1"
  collect_state
  run_tests
}

# ---------------------------------------------------------------------------
# Auto mode
# ---------------------------------------------------------------------------
wait_for_vpn() {
  local baseline="$1" waited=0 i
  say "Now connect FortiClient VPN. Waiting up to ${VPN_WAIT_TIMEOUT}s..."
  say "(Baseline VPN-like interfaces: ${baseline:-none})"
  while (( waited < VPN_WAIT_TIMEOUT )); do
    for i in $(vpn_ifaces_with_ipv4); do
      if [[ " $baseline " != *" $i "* ]]; then
        say "VPN interface detected: $i"
        return 0
      fi
    done
    if full_tunnel_routes_present; then
      say "Full-tunnel routes detected"
      return 0
    fi
    sleep 2
    (( waited += 2 ))
  done
  return 1
}

monitor_routes() {
  PHASE="monitor"
  section "ROUTE MONITOR (${MONITOR_SECS}s)"
  local elapsed=0 repushed=0
  while (( elapsed < MONITOR_SECS )); do
    sleep 10
    (( elapsed += 10 ))
    local ft="absent"
    if full_tunnel_routes_present; then
      ft="PRESENT"
      repushed=1
    fi
    say "t+${elapsed}s default=$(route_gw default)/$(route_iface default) full-tunnel=$ft 1.1.1.1->$(route_iface 1.1.1.1)"
  done
  if (( repushed )); then
    info "FortiClient RE-PUSHED full-tunnel routes; use: sudo ./forticlient-split-tunnel.sh watch"
  else
    info "routes stayed split for ${MONITOR_SECS}s"
  fi
}

cmd_auto() {
  [[ $EUID -eq 0 ]] || { echo "auto mode needs sudo (route changes + pfctl)."; exit 1; }

  init_logs
  say "Run dir: $RUN_DIR"
  collect_header

  if vpn_already_up; then
    say "VPN already connected (default route on $(route_iface default)); skipping pre-vpn baseline."
    case "$(route_iface default)" in
      utun*|ppp*|ipsec*) ;;
      *) say "NOTE: split already applied, so 'vpn-full' below is NOT FortiClient's original state." ;;
    esac
  else
    local baseline
    baseline="$(vpn_ifaces_with_ipv4 | tr '\n' ' ')"
    snapshot "pre-vpn"

    if ! wait_for_vpn "$baseline"; then
      say "Timed out waiting for VPN."
      finish_logs
      exit 1
    fi
    say "Waiting 8s for FortiClient to finish routes/DNS..."
    sleep 8
  fi
  snapshot "vpn-full"

  if [[ "${NO_SPLIT:-}" == "1" ]]; then
    say "NO_SPLIT=1, skipping split tunnel."
  elif [[ -x "$SPLIT_SCRIPT" ]]; then
    section "APPLY SPLIT"
    capture "$SPLIT_SCRIPT" on
    sleep 3
    snapshot "split-on"
    monitor_routes
  else
    say "Split script not found/executable: $SPLIT_SCRIPT"
  fi

  echo
  echo "===================== SUMMARY ====================="
  cat "$SUMMARY"
  finish_logs
  echo
  echo "To undo split: sudo $SPLIT_SCRIPT off  (or reconnect FortiClient)"
}

cmd_snapshot() {
  init_logs
  say "Run dir: $RUN_DIR"
  [[ $EUID -eq 0 ]] || say "Not root: pfctl info will be skipped."
  collect_header
  snapshot "${1:-manual}"
  echo
  echo "===================== SUMMARY ====================="
  cat "$SUMMARY"
  finish_logs
}

case "${1:-}" in
  auto) cmd_auto ;;
  snapshot) cmd_snapshot "${2:-}" ;;
  *)
    sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'
    exit 1
    ;;
esac
