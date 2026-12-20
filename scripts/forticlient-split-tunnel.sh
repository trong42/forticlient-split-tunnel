#!/usr/bin/env bash
# FortiClient VPN split tunnel helper for macOS
#
# Goal:
#   - Keep company/internal routes on the VPN interface
#   - Force default internet traffic back to the local gateway (Wi-Fi/Ethernet)
#
# Usage:
#   sudo ./forticlient-split-tunnel.sh on [--config /path/config.json]
#   sudo ./forticlient-split-tunnel.sh off [--config /path/config.json]
#   sudo ./forticlient-split-tunnel.sh status [--config /path/config.json]
#   sudo ./forticlient-split-tunnel.sh watch [--config /path/config.json]
#
# Workflow:
#   1. Edit INTERNAL_CIDRS below to match the remote private networks you need.
#   2. Connect FortiClient VPN.
#   3. Immediately run: sudo ./forticlient-split-tunnel.sh on
#   4. When done, disconnect VPN or run: sudo ./forticlient-split-tunnel.sh off
#
# Notes:
#   - FortiClient often pushes 0.0.0.0/1 + 128.0.0.0/1 to override the default
#     route. This script removes those and restores the local default gateway.
#   - If your home LAN overlaps a listed INTERNAL_CIDR (e.g. both use
#     192.168.0.0/16), narrow INTERNAL_CIDRS to the exact remote prefixes.
#   - DNS may still point at corporate resolvers; see DNS section below.
#   - Company policy may periodically re-push routes; use "watch" if that happens.

set -euo pipefail

STATE_DIR="${TMPDIR:-/tmp}/forticlient-split-tunnel"
STATE_FILE="${STATE_DIR}/state.env"
CONFIG_PATH=""
# 1 = pin FortiClient DNS servers to the VPN interface (host routes)
PIN_VPN_DNS=1

# ---------------------------------------------------------------------------
# Remote networks that MUST go through VPN.
# Empty by default. Pass --config, or fill this list before running the script.
# ---------------------------------------------------------------------------
INTERNAL_CIDRS=()

# Optional: force these DNS servers while split is ON (empty = do not touch DNS)
# Example corporate DNS: SPLIT_DNS_SERVERS=("10.1.1.10" "10.1.1.11")
SPLIT_DNS_SERVERS=()

# How often "watch" re-applies (seconds)
WATCH_INTERVAL=5

log() { printf '[%s] %s\n' "$(date '+%H:%M:%S')" "$*"; }
die() { log "ERROR: $*"; exit 1; }

need_root() {
  if [[ ${EUID} -ne 0 ]]; then
    die "Please run with sudo."
  fi
}

valid_cidr() {
  [[ "$1" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}(/([0-9]|[1-2][0-9]|3[0-2]))?$ ]] || return 1
  local ip="${1%%/*}" oct o1 o2 o3 o4
  IFS=. read -r o1 o2 o3 o4 <<<"$ip"
  for oct in "$o1" "$o2" "$o3" "$o4"; do
    [[ "$oct" -le 255 ]] || return 1
  done
}

load_config() {
  [[ -n "$CONFIG_PATH" ]] || return 0
  [[ -f "$CONFIG_PATH" ]] || die "Config not found: $CONFIG_PATH"
  command -v plutil >/dev/null 2>&1 || die "plutil is required to read $CONFIG_PATH"
  local i=0 cidr pin
  INTERNAL_CIDRS=()
  while cidr="$(plutil -extract "internalCidrs.$i" raw -o - "$CONFIG_PATH" 2>/dev/null)"; do
    valid_cidr "$cidr" || die "Invalid CIDR in config: $cidr"
    INTERNAL_CIDRS+=("$cidr")
    i=$((i + 1))
  done
  # 空清單可以讀進來。真正改路由前再要求至少一個網段。
  pin="$(plutil -extract pinVpnDns raw -o - "$CONFIG_PATH" 2>/dev/null || true)"
  case "$pin" in
    false|0|no|NO) PIN_VPN_DNS=0 ;;
    *) PIN_VPN_DNS=1 ;;
  esac
  log "Config: pinVpnDns=$PIN_VPN_DNS cidrs=${INTERNAL_CIDRS[*]:-}"
}

require_cidrs() {
  if [[ ${#INTERNAL_CIDRS[@]} -eq 0 ]]; then
    die "No internal CIDRs configured. Pass --config with at least one internalCidrs entry."
  fi
}

detect_local_iface_and_gw() {
  LOCAL_IFACE=""
  LOCAL_GW=""

  # 1) If current default is still a physical iface, use it.
  local gw iface
  gw="$(route -n get default 2>/dev/null | awk '/gateway:/{print $2}')"
  iface="$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')"
  case "${iface:-}" in
    en*|bridge*|eth*)
      if [[ "${gw:-}" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        LOCAL_IFACE="$iface"
        LOCAL_GW="$gw"
        return 0
      fi
      ;;
  esac

  # 2) After full-tunnel, default may already be utun — recover from networksetup.
  local service device router
  while IFS= read -r service; do
    [[ -z "$service" || "$service" == \** ]] && continue
    device="$(networksetup -listallhardwareports | awk -v sport="$service" '
      $0 == "Hardware Port: " sport {want=1; next}
      want && /^Device: / {print $2; exit}
      /^Hardware Port: / {want=0}
    ')"
    [[ -z "$device" ]] && continue
    case "$device" in
      en*|bridge*|eth*) ;;
      *) continue ;;
    esac
    router="$(networksetup -getinfo "$service" 2>/dev/null | awk -F': ' '/^Router/{print $2; exit}')"
    if [[ "$router" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
      LOCAL_IFACE="$device"
      LOCAL_GW="$router"
      return 0
    fi
  done < <(networksetup -listallnetworkservices | sed '1d')

  # 3) Last resort: first default line in netstat that is not utun/ipsec/ppp
  local dest flags
  while read -r dest gw flags iface _; do
    [[ "$dest" == "default" ]] || continue
    case "$iface" in
      utun*|ipsec*|ppp*|fct*) continue ;;
    esac
    if [[ "$gw" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
      LOCAL_IFACE="$iface"
      LOCAL_GW="$gw"
      return 0
    fi
  done < <(netstat -rn -f inet | awk 'NR>3 {print $1,$2,$3,$4}')

  return 1
}

detect_vpn_iface_and_gw() {
  VPN_IFACE=""
  VPN_GW=""

  local dest gw flags iface

  # 1) FortiClient full-tunnel usually installs 0/1 or 128/1 via VPN gw
  while read -r dest gw flags iface _; do
    case "$dest" in
      0/1|128.0/1|0.0.0.0/1|128.0.0.0/1)
        if [[ "$gw" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
          VPN_IFACE="$iface"
          VPN_GW="$gw"
          return 0
        fi
        ;;
    esac
  done < <(netstat -rn -f inet | awk 'NR>3 {print $1,$2,$3,$4}')

  # 2) Default route already hijacked onto utun (FortiClient Network Extension
  #    installs "default link#N utunX" with no gateway IP)
  gw="$(route -n get default 2>/dev/null | awk '/gateway:/{print $2}')"
  iface="$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')"
  case "${iface:-}" in
    utun*|ipsec*|ppp*)
      if [[ ! "$gw" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        gw="$(ifconfig "$iface" 2>/dev/null | awk '/inet /{print $2; exit}')"
      fi
      if [[ -n "$gw" ]]; then
        VPN_IFACE="$iface"
        VPN_GW="$gw"
        return 0
      fi
      ;;
  esac

  # 3) Private RFC1918 routes already pointing at a utun
  while read -r dest gw flags iface _; do
    case "$iface" in
      utun*|ipsec*|ppp*) ;;
      *) continue ;;
    esac
    case "$dest" in
      10.*|172.1[6-9].*|172.2[0-9].*|172.3[0-1].*|192.168.*)
        if [[ "$gw" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
          VPN_IFACE="$iface"
          VPN_GW="$gw"
          return 0
        fi
        ;;
    esac
  done < <(netstat -rn -f inet | awk 'NR>3 {print $1,$2,$3,$4}')

  # 4) Fallback: utun with IPv4 + peer
  local utun addr
  for utun in $(ifconfig -l | tr ' ' '\n' | grep '^utun'); do
    addr="$(ifconfig "$utun" 2>/dev/null | awk '/inet /{print $2; exit}')"
    [[ -n "$addr" ]] || continue
    VPN_IFACE="$utun"
    VPN_GW="$(ifconfig "$utun" 2>/dev/null | awk -F'--> ' '/inet /{print $2; exit}' | awk '{print $1}')"
    if [[ -z "$VPN_GW" ]]; then
      VPN_GW="$(netstat -rn -f inet | awk -v i="$utun" '$4==i && $2 ~ /^[0-9]+\./ {print $2; exit}')"
    fi
    [[ -n "$VPN_GW" ]] && return 0
  done

  return 1
}

save_state() {
  mkdir -p "$STATE_DIR"
  cat >"$STATE_FILE" <<EOF
LOCAL_IFACE='${LOCAL_IFACE}'
LOCAL_GW='${LOCAL_GW}'
VPN_IFACE='${VPN_IFACE}'
VPN_GW='${VPN_GW}'
FULL_TUNNEL_STYLE='${FULL_TUNNEL_STYLE:-}'
VPN_DNS_ROUTES='${VPN_DNS_ROUTES:-}'
APPLIED_CIDRS='${INTERNAL_CIDRS[*]}'
PIN_VPN_DNS='${PIN_VPN_DNS}'
APPLIED_AT='$(date '+%Y-%m-%dT%H:%M:%S%z')'
EOF
  chmod 600 "$STATE_FILE"
}

load_state() {
  [[ -f "$STATE_FILE" ]] || return 1
  # shellcheck disable=SC1090
  source "$STATE_FILE"
}

delete_route_quiet() {
  route -n delete "$@" >/dev/null 2>&1 || true
}

add_route_quiet() {
  route -n add "$@" >/dev/null 2>&1 || route -n change "$@" >/dev/null 2>&1 || true
}

remove_full_tunnel_overrides() {
  local detected=""
  # Style 1: 0/1 + 128.0/1 via VPN gateway
  if netstat -rn -f inet | awk '$1=="0/1" || $1=="128.0/1" {f=1} END{exit f?0:1}'; then
    detected="halves"
    delete_route_quiet -net 0.0.0.0/1
    delete_route_quiet -net 128.0.0.0/1
  fi

  # Style 2: unscoped default on the VPN interface (FortiClient Network Extension)
  local cur_iface
  cur_iface="$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')"
  case "${cur_iface:-}" in
    utun*|ipsec*|ppp*)
      detected="default"
      delete_route_quiet default
      ;;
  esac

  # Re-applying "on" after split is already in place does not see the original
  # full-tunnel routes. Keep the style recorded by the previous run.
  if [[ -n "$detected" ]]; then
    FULL_TUNNEL_STYLE="$detected"
  fi
}

ensure_local_default() {
  [[ -n "${LOCAL_GW:-}" && -n "${LOCAL_IFACE:-}" ]] || die "Local gateway not detected."
  local cur_iface
  cur_iface="$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')"
  [[ "$cur_iface" == "$LOCAL_IFACE" ]] && return 0
  delete_route_quiet default
  route -n add default "$LOCAL_GW" >/dev/null 2>&1 \
    || die "Failed to add default route via $LOCAL_GW"
  log "Default route -> $LOCAL_GW ($LOCAL_IFACE)"
}

# DNS servers FortiClient pushed onto the VPN interface (from scutil --dns)
vpn_dns_servers() {
  scutil --dns 2>/dev/null | awk -v want="(${VPN_IFACE})" '
    /^resolver #/ {n=0; delete ns}
    /nameserver\[[0-9]+\]/ {ns[n++]=$3}
    /if_index/ && $4==want { for (i=0; i<n; i++) print ns[i] }
  ' | grep -E '^([0-9]{1,3}\.){3}[0-9]{1,3}$' | sort -u
}

# Pin VPN DNS servers to the tunnel; they may overlap the local LAN subnet.
ensure_vpn_dns_routes() {
  local ip added=""
  for ip in $(vpn_dns_servers); do
    delete_route_quiet -host "$ip"
    if route -n add -host "$ip" -interface "$VPN_IFACE" >/dev/null 2>&1; then
      log "VPN DNS route: $ip -> $VPN_IFACE"
      added="${added:+$added }$ip"
    else
      log "WARN: failed to pin VPN DNS $ip to $VPN_IFACE"
    fi
  done
  VPN_DNS_ROUTES="$added"
  return 0
}

clear_vpn_dns_routes() {
  local ip
  for ip in $(vpn_dns_servers); do
    delete_route_quiet -host "$ip"
    log "VPN DNS route removed (pin disabled): $ip"
  done
  VPN_DNS_ROUTES=""
}

vpn_iface_is_up() {
  [[ -n "${VPN_IFACE:-}" && -n "${VPN_GW:-}" ]] || return 1
  ifconfig "$VPN_IFACE" 2>/dev/null | grep -qE "inet .*${VPN_GW//./\\.}"
}

ensure_internal_routes() {
  local cidr kind
  [[ -n "${VPN_IFACE:-}" ]] || die "VPN interface not detected. Connect FortiClient first."
  for cidr in "${INTERNAL_CIDRS[@]}"; do
    kind="-net"
    if [[ "$cidr" == */32 || "$cidr" != */* ]]; then
      kind="-host"
      cidr="${cidr%/32}"
    fi
    delete_route_quiet "$kind" "$cidr"
    if route -n add "$kind" "$cidr" -interface "$VPN_IFACE" >/dev/null 2>&1; then
      log "Internal route: $cidr -> $VPN_IFACE"
    else
      log "WARN: failed to add route $cidr via $VPN_IFACE"
    fi
  done
}

apply_dns_if_configured() {
  [[ ${#SPLIT_DNS_SERVERS[@]} -gt 0 ]] || return 0
  local service
  # Resolve service name for LOCAL_IFACE
  service="$(networksetup -listallhardwareports | awk -v d="$LOCAL_IFACE" '
    /^Hardware Port: / {port=substr($0,16)}
    /^Device: / { if ($2==d) { print port; exit } }
  ')"
  [[ -n "$service" ]] || return 0
  networksetup -setdnsservers "$service" "${SPLIT_DNS_SERVERS[@]}"
  log "DNS on $service set to: ${SPLIT_DNS_SERVERS[*]}"
}

clear_dns_override() {
  [[ ${#SPLIT_DNS_SERVERS[@]} -gt 0 ]] || return 0
  local service
  service="$(networksetup -listallhardwareports | awk -v d="${LOCAL_IFACE:-}" '
    /^Hardware Port: / {port=substr($0,16)}
    /^Device: / { if ($2==d) { print port; exit } }
  ')"
  [[ -n "$service" ]] || return 0
  networksetup -setdnsservers "$service" Empty
  log "DNS on $service restored to DHCP/automatic"
}

cmd_status() {
  echo "=== Config ==="
  echo "pinVpnDns=$PIN_VPN_DNS"
  echo "config=${CONFIG_PATH:-"(script defaults)"}"
  if [[ ${#INTERNAL_CIDRS[@]} -gt 0 ]]; then
    printf 'cidr %s\n' "${INTERNAL_CIDRS[@]}"
  else
    echo "cidr (none)"
  fi
  echo
  echo "=== Default route ==="
  route -n get default 2>/dev/null || echo "(none)"
  echo
  echo "=== IPv4 routing table (head) ==="
  netstat -rn -f inet | head -40
  echo
  echo "=== utun interfaces ==="
  for i in $(ifconfig -l | tr ' ' '\n' | grep '^utun' || true); do
    echo "--- $i ---"
    ifconfig "$i" 2>/dev/null | sed -n '1,8p'
  done
  echo
  if [[ -f "$STATE_FILE" ]]; then
    echo "=== Saved state ==="
    cat "$STATE_FILE"
  else
    echo "=== Saved state: (none) ==="
  fi
  echo
  echo "=== Quick checks ==="
  echo -n "Public IP: "
  curl -4 -m 5 -s ifconfig.me 2>/dev/null || echo "(failed)"
  echo
}

cmd_on() {
  need_root
  log "Detecting local gateway..."
  detect_local_iface_and_gw || die "Could not detect local interface/gateway. Are you online on Wi-Fi/Ethernet?"
  log "Local: iface=$LOCAL_IFACE gw=$LOCAL_GW"

  log "Detecting FortiClient VPN..."
  detect_vpn_iface_and_gw || die "Could not detect VPN utun. Connect FortiClient first, then re-run."
  log "VPN: iface=$VPN_IFACE gw=$VPN_GW"

  local previous_style=""
  if [[ -f "$STATE_FILE" ]]; then
    previous_style="$(sed -n "s/^FULL_TUNNEL_STYLE='\\(.*\\)'/\\1/p" "$STATE_FILE" | head -1)"
  fi

  log "Removing full-tunnel overrides..."
  remove_full_tunnel_overrides
  if [[ -z "${FULL_TUNNEL_STYLE:-}" && -n "$previous_style" ]]; then
    FULL_TUNNEL_STYLE="$previous_style"
    log "Kept previous full-tunnel style: $FULL_TUNNEL_STYLE"
  fi

  log "Restoring local default route..."
  ensure_local_default

  log "Ensuring internal routes via VPN..."
  ensure_internal_routes
  if [[ "$PIN_VPN_DNS" == "1" ]]; then
    ensure_vpn_dns_routes
  else
    clear_vpn_dns_routes
  fi

  apply_dns_if_configured
  save_state

  log "Split tunnel ON."
  log "Verify: curl -4 ifconfig.me  (should be your home/ISP IP)"
  log "Verify internal: ping <internal-host>"
}

# Put general internet back on the VPN. Scoped defaults (flag I) on en* stay;
# those only cover their own subnet. An unscoped local default is what split
# tunnel added, and one `route delete default` can remove the wrong one.
restore_full_tunnel() {
  if ! vpn_iface_is_up; then
    delete_route_quiet -net 0.0.0.0/1
    delete_route_quiet -net 128.0.0.0/1
    log "VPN interface is down; skipped full-tunnel restore (cleared any stale 0/1, 128/1)."
    return 0
  fi

  if [[ "${FULL_TUNNEL_STYLE:-}" == "halves" ]]; then
    log "Re-applying 0/1 + 128.0/1 via $VPN_GW ($VPN_IFACE)..."
    route -n add -net 0.0.0.0/1 "$VPN_GW" >/dev/null 2>&1 \
      || route -n change -net 0.0.0.0/1 "$VPN_GW" >/dev/null 2>&1 \
      || die "Failed to restore 0/1 via $VPN_GW"
    route -n add -net 128.0.0.0/1 "$VPN_GW" >/dev/null 2>&1 \
      || route -n change -net 128.0.0.0/1 "$VPN_GW" >/dev/null 2>&1 \
      || die "Failed to restore 128.0.0.0/1 via $VPN_GW"
    log "Full tunnel halves restored via $VPN_GW ($VPN_IFACE)"
    return 0
  fi

  log "Re-applying default route via $VPN_IFACE..."
  local pass dest gw flags iface removed
  for pass in 1 2 3 4 5; do
    removed=0
    while read -r dest gw flags iface _; do
      [[ "$dest" == "default" ]] || continue
      [[ "$flags" == *I* ]] && continue
      [[ "$iface" == "$VPN_IFACE" ]] && continue
      route -n delete default "$gw" >/dev/null 2>&1 || route -n delete default >/dev/null 2>&1 || true
      removed=1
      break
    done < <(netstat -rn -f inet | awk 'NR>3 {print $1,$2,$3,$4}')
    [[ "$removed" == "1" ]] || break
  done
  route -n add default -interface "$VPN_IFACE" >/dev/null 2>&1 \
    || route -n change default -interface "$VPN_IFACE" >/dev/null 2>&1 \
    || die "Failed to restore the VPN default route on $VPN_IFACE"
  local now
  now="$(route -n get default 2>/dev/null | awk '/interface:/{print $2; exit}')"
  [[ "$now" == "$VPN_IFACE" ]] || die "Default route is still ${now:-missing}, not $VPN_IFACE"
  log "Default route -> $VPN_IFACE"
  flush_local_cloned_routes
}

# macOS clones a host route (flags G+H+W) for every destination reached through
# the local gateway while split was on. Those stay after the default moves back
# to the VPN, so already-visited sites keep going out the local network.
flush_local_cloned_routes() {
  [[ -n "${LOCAL_GW:-}" ]] || return 0
  local dest gw flags iface count=0
  while read -r dest gw flags iface; do
    [[ "$gw" == "$LOCAL_GW" ]] || continue
    [[ "$flags" == *G* && "$flags" == *H* && "$flags" == *W* ]] || continue
    [[ "$dest" == default ]] && continue
    if [[ "$flags" == *I* ]]; then
      route -n delete -host "$dest" -ifscope "$iface" >/dev/null 2>&1 || true
    else
      route -n delete -host "$dest" >/dev/null 2>&1 || true
    fi
    count=$((count + 1))
  done < <(netstat -rn -f inet | awk 'NR>3 {print $1,$2,$3,$4}')
  log "Cleared $count cached host routes via $LOCAL_GW"
  local probe
  probe="$(route -n get 1.1.1.1 2>/dev/null | awk '/interface:/{print $2; exit}')"
  log "Check: 1.1.1.1 now goes via ${probe:-?}"
  log "Remaining non-default routes via $LOCAL_GW:"
  netstat -rn -f inet | awk -v gw="$LOCAL_GW" 'NR>3 && $2==gw && $1!="default" {print "  " $0}'
}

cmd_off() {
  need_root
  local saved_cidrs=""
  if load_state; then
    saved_cidrs="${APPLIED_CIDRS:-}"
    log "Loaded state: local=$LOCAL_IFACE/$LOCAL_GW vpn=$VPN_IFACE/$VPN_GW style=${FULL_TUNNEL_STYLE:-}"
  else
    log "No saved state; best-effort restore detection..."
    detect_local_iface_and_gw || true
    detect_vpn_iface_and_gw || true
  fi
  if [[ -n "$saved_cidrs" ]]; then
    # shellcheck disable=SC2206
    INTERNAL_CIDRS=($saved_cidrs)
  fi

  # Remove custom internal routes we added (VPN reconnect will re-push its own)
  local cidr ip
  for cidr in "${INTERNAL_CIDRS[@]}"; do
    if [[ "$cidr" == */32 || "$cidr" != */* ]]; then
      delete_route_quiet -host "${cidr%/32}"
    else
      delete_route_quiet -net "$cidr"
    fi
  done
  for ip in ${VPN_DNS_ROUTES:-} $(vpn_dns_servers); do
    delete_route_quiet -host "$ip"
  done

  clear_dns_override

  restore_full_tunnel

  rm -f "$STATE_FILE"
  log "Split tunnel OFF (or reconnect VPN for a clean full restore)."
}

cmd_watch() {
  need_root
  log "Watch mode: re-applying split every ${WATCH_INTERVAL}s. Ctrl+C to stop."
  load_state || true
  while true; do
    if detect_vpn_iface_and_gw; then
      if detect_local_iface_and_gw; then
        remove_full_tunnel_overrides
        ensure_local_default
        ensure_internal_routes
        if [[ "$PIN_VPN_DNS" == "1" ]]; then
          ensure_vpn_dns_routes
        else
          clear_vpn_dns_routes
        fi
        save_state
        log "OK split active (vpn=$VPN_IFACE local=$LOCAL_IFACE)"
      fi
    else
      log "VPN not detected; waiting..."
    fi
    sleep "$WATCH_INTERVAL"
  done
}

usage() {
  cat <<EOF
Usage: sudo $0 <on|off|status|watch|show-config> [--config file.json]

  on           After FortiClient connects, force split tunnel
  off          Undo split settings (or reconnect VPN for clean restore)
  status       Show routes / VPN interfaces / public IP
  watch        Keep re-applying split while VPN is connected
  show-config  Print the CIDRs that would be used, then exit

--config reads internalCidrs and pinVpnDns. Without it, INTERNAL_CIDRS
at the top of this script is used. That list starts empty.
EOF
}

main() {
  local cmd=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --config)
        [[ $# -ge 2 ]] || die "--config needs a path"
        CONFIG_PATH="$2"
        shift 2
        ;;
      --config=*)
        CONFIG_PATH="${1#--config=}"
        shift
        ;;
      -h|--help|help)
        usage
        exit 0
        ;;
      on|off|status|watch|show-config)
        [[ -z "$cmd" ]] || die "Unexpected extra argument: $1"
        cmd="$1"
        shift
        ;;
      *)
        die "Unknown argument: $1"
        ;;
    esac
  done
  [[ -n "$cmd" ]] || { usage; exit 1; }
  case "$cmd" in
    show-config)
      load_config
      echo "pinVpnDns=$PIN_VPN_DNS"
      if [[ ${#INTERNAL_CIDRS[@]} -gt 0 ]]; then
        printf '%s\n' "${INTERNAL_CIDRS[@]}"
      fi
      ;;
    status)
      load_config
      cmd_status
      ;;
    on)
      load_config
      require_cidrs
      cmd_on
      ;;
    off)
      load_config
      cmd_off
      ;;
    watch)
      load_config
      require_cidrs
      cmd_watch
      ;;
  esac
}

main "$@"
