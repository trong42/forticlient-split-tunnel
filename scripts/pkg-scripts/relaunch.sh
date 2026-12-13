#!/bin/bash
# 等個人「應用程式」裡的 App 變成這次安裝的版本後再打開。
# PackageKit 可能在檔案搬進最終位置之前就跑完 postinstall，所以要輪詢。
set -u
if [[ "${FST_TEST_PATH:-}" != "1" ]]; then
  export PATH="/usr/bin:/bin:/usr/sbin:/sbin"
fi

expected="__VERSION__"

install_home() {
  if [[ "$(id -u)" -eq 0 ]]; then
    local console
    console="$(stat -f '%Su' /dev/console 2>/dev/null || true)"
    if [[ -n "$console" && "$console" != "root" ]]; then
      dscl . -read "/Users/${console}" NFSHomeDirectory 2>/dev/null | awk '{print $2}'
      return
    fi
  fi
  printf '%s\n' "${HOME:-/}"
}

launch_app() {
  local app="$1"
  local console uid
  if [[ "$(id -u)" -eq 0 ]]; then
    console="$(stat -f '%Su' /dev/console 2>/dev/null || true)"
    uid="$(id -u "$console" 2>/dev/null || true)"
    if [[ -n "$uid" ]]; then
      launchctl asuser "$uid" open "$app"
      return
    fi
  fi
  open "$app"
}

home="$(install_home)"
app="${home}/Applications/FortiClientSplitTunnel.app"
plist="${app}/Contents/Info.plist"
logdir="${home}/Library/Logs/FortiClientSplitTunnel"
mkdir -p "$logdir" 2>/dev/null || true
note() { echo "[$(date '+%Y-%m-%dT%H:%M:%S%z')] $*" >> "${logdir}/pkg-install.log" 2>/dev/null || true; }

note "等待 ${expected} 出現在 ${app}"
for _ in $(seq 1 40); do
  if [[ -f "$plist" ]]; then
    ver="$(plutil -extract CFBundleShortVersionString raw "$plist" 2>/dev/null || true)"
    if [[ "$ver" == "$expected" ]]; then
      note "打開 ${app}"
      launch_app "$app"
      if [[ "${FST_RELAUNCH_TEMP:-}" == "1" ]]; then
        rm -f "$0"
      fi
      exit 0
    fi
  fi
  sleep 0.25
done

if [[ -d "$app" ]]; then
  note "逾時，仍打開目前的 ${app}"
  launch_app "$app"
else
  note "逾時，找不到 ${app}"
fi
if [[ "${FST_RELAUNCH_TEMP:-}" == "1" ]]; then
  rm -f "$0"
fi
exit 0
