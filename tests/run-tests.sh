#!/usr/bin/env bash
# Offline tests. No VPN, no root, no network.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SPLIT="$ROOT/scripts/forticlient-split-tunnel.sh"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail() { echo "FAIL $*" >&2; exit 1; }

# --- semver ---
# shellcheck disable=SC1091
source "$ROOT/scripts/lib/semver.sh"
[[ "$(bump_semver 0.1.0 patch)" == "0.1.1" ]] || fail "patch"
[[ "$(bump_semver 0.1.9 minor)" == "0.2.0" ]] || fail "minor"
[[ "$(bump_semver 1.4.2 major)" == "2.0.0" ]] || fail "major"
if bump_semver 0.1.0 nope >/dev/null 2>&1; then fail "bad bump kind should fail"; fi

# --- split script config ---
bash -n "$SPLIT"
grep -q 'Default route -> $VPN_IFACE' "$SPLIT" || fail "disabling split must put the default route back on the VPN"
grep -q 'flags" == \*I\*' "$SPLIT" || fail "scoped local defaults must be left in place"
bash -n "$ROOT/scripts/vpn-diagnose.sh"
bash -n "$ROOT/scripts/build-app.sh"
bash -n "$ROOT/scripts/publish-release.sh"
grep -q 'gh release create' "$ROOT/scripts/publish-release.sh" || fail "publish must create a GitHub release"
grep -q '將版本進到 ${NEW_VERSION}' "$ROOT/scripts/build-app.sh" || fail "version commit message must brace NEW_VERSION"
grep -q -- '--install-location Applications' "$ROOT/scripts/build-pkg.sh" || fail "pkg must install into the user Applications folder"
grep -q 'enable_currentUserHome="true"' "$ROOT/scripts/build-pkg.sh" || fail "pkg must enable the current user home"
grep -q 'enable_localSystem="false"' "$ROOT/scripts/build-pkg.sh" || fail "pkg must not install for all users"
grep -q 'auth="none"' "$ROOT/scripts/build-pkg.sh" || fail "user install must not require an admin password"
grep -q -- '--scripts' "$ROOT/scripts/build-pkg.sh" || fail "pkg must quit and relaunch via component scripts"
grep -q 'require-scripts="true"' "$ROOT/scripts/build-pkg.sh" || fail "installer must run the quit and relaunch scripts"
bash -n "$ROOT/scripts/pkg-scripts/preinstall"
bash -n "$ROOT/scripts/pkg-scripts/postinstall"
bash -n "$ROOT/scripts/pkg-scripts/relaunch.sh"

# preinstall asks the running app to quit, then waits until it is gone.
FAKE="$TMP/fake-bin"
mkdir -p "$FAKE"
cat >"$FAKE/pgrep" <<'EOF'
#!/bin/bash
nfile="${FST_PGREP_COUNT:?}"
n=0
[[ -f "$nfile" ]] && n="$(cat "$nfile")"
n=$((n + 1))
echo "$n" >"$nfile"
[[ "$n" -le 2 ]]
EOF
cat >"$FAKE/killall" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >>"${FST_KILL_LOG:?}"
EOF
chmod 755 "$FAKE/pgrep" "$FAKE/killall"
FST_PGREP_COUNT="$TMP/pgrep-count" FST_KILL_LOG="$TMP/kill.log" \
  FST_TEST_PATH=1 PATH="$FAKE:$PATH" HOME="$TMP/home" \
  "$ROOT/scripts/pkg-scripts/preinstall"
grep -qx -- '-TERM FortiClientSplitTunnel' "$TMP/kill.log" || fail "preinstall should terminate the running app"
grep -q 'KILL' "$TMP/kill.log" && fail "preinstall should not force-quit after the app exits"
[[ -f "$TMP/home/Library/Logs/FortiClientSplitTunnel/pkg-install.log" ]] || fail "preinstall should leave an install log"

# relaunch waits until the installed bundle reports this package version.
mkdir -p "$TMP/home/Applications/FortiClientSplitTunnel.app/Contents"
PLIST="$TMP/home/Applications/FortiClientSplitTunnel.app/Contents/Info.plist"
plutil -create xml1 "$PLIST"
plutil -replace CFBundleShortVersionString -string 0.1.4 "$PLIST"
cat >"$FAKE/open" <<'EOF'
#!/bin/bash
/usr/bin/plutil -extract CFBundleShortVersionString raw "$1/Contents/Info.plist" >>"${FST_OPEN_LOG:?}"
EOF
chmod 755 "$FAKE/open"
sed 's/__VERSION__/0.1.5/g' "$ROOT/scripts/pkg-scripts/relaunch.sh" >"$TMP/relaunch.sh"
chmod 755 "$TMP/relaunch.sh"
(
  sleep 0.6
  plutil -replace CFBundleShortVersionString -string 0.1.5 "$PLIST"
) &
FST_OPEN_LOG="$TMP/open.log" FST_TEST_PATH=1 PATH="$FAKE:$PATH" HOME="$TMP/home" \
  "$TMP/relaunch.sh"
grep -qx '0.1.5' "$TMP/open.log" || fail "relaunch should open only after the new version is in place"
[[ "$(wc -l <"$TMP/open.log" | tr -d ' ')" == "1" ]] || fail "relaunch should open the app once"

defaults="$("$SPLIT" show-config)"
printf '%s\n' "$defaults" | grep -qx 'pinVpnDns=1' || fail "default pin"
printf '%s\n' "$defaults" | grep -Eq '^[0-9]' && fail "default cidr list should be empty"

python3 -c 'import json,sys; json.dump({"internalCidrs":["10.1.2.0/24","10.8.0.0/16"],"pinVpnDns":False,"targets":["10.1.2.3:443"]}, open(sys.argv[1],"w"))' "$TMP/ok.json"
parsed="$("$SPLIT" show-config --config "$TMP/ok.json")"
printf '%s\n' "$parsed" | grep -q 'pinVpnDns=0' || fail "config pin off"
printf '%s\n' "$parsed" | grep -qx '10.1.2.0/24' || fail "config cidr"

python3 -c 'import json,sys; json.dump({"internalCidrs":["999.1.1.1/24"],"pinVpnDns":True}, open(sys.argv[1],"w"))' "$TMP/bad.json"
if "$SPLIT" show-config --config "$TMP/bad.json" >/dev/null 2>&1; then
  fail "invalid cidr should exit non-zero"
fi

python3 -c 'import json,sys; json.dump({"internalCidrs":[],"pinVpnDns":True,"targets":[]}, open(sys.argv[1],"w"))' "$TMP/empty.json"
if "$SPLIT" on --config "$TMP/empty.json" >/dev/null 2>&1; then
  fail "empty cidr list must not change routes"
fi

# --- swift logic ---
BIN="$TMP/logic-tests"
xcrun swiftc \
  -sdk "$SDK" \
  -target arm64-apple-macosx14.0 \
  -swift-version 5 \
  -parse-as-library \
  -lsqlite3 \
  -o "$BIN" \
  "$ROOT/app/FortiClientSplitTunnel/NetParse.swift" \
  "$ROOT/app/FortiClientSplitTunnel/NetTraffic.swift" \
  "$ROOT/app/FortiClientSplitTunnel/StatsStore.swift" \
  "$ROOT/app/FortiClientSplitTunnel/StatsReportExporter.swift" \
  "$ROOT/app/FortiClientSplitTunnel/ConfigStore.swift" \
  "$ROOT/app/FortiClientSplitTunnel/Shell.swift" \
  "$ROOT/app/FortiClientSplitTunnel/PrivilegeRunner.swift" \
  "$ROOT/app/FortiClientSplitTunnel/PasswordlessHelper.swift" \
  "$ROOT/app/FortiClientSplitTunnel/UninstallPlan.swift" \
  "$ROOT/app/FortiClientSplitTunnel/UpdateCheck.swift" \
  "$ROOT/app/FortiClientSplitTunnel/RouteDraft.swift" \
  "$ROOT/app/FortiClientSplitTunnel/RouteMonitor.swift" \
  "$ROOT/tests/LogicTests.swift"
"$BIN"

echo "all tests passed"
