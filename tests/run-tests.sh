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
bash -n "$ROOT/scripts/vpn-diagnose.sh"
bash -n "$ROOT/scripts/build-app.sh"
bash -n "$ROOT/scripts/publish-release.sh"
grep -q 'gh release create' "$ROOT/scripts/publish-release.sh" || fail "publish must create a GitHub release"
grep -q '將版本進到 ${NEW_VERSION}' "$ROOT/scripts/build-app.sh" || fail "version commit message must brace NEW_VERSION"
grep -q -- '--install-location Applications' "$ROOT/scripts/build-pkg.sh" || fail "pkg must install into the user Applications folder"
grep -q 'enable_currentUserHome="true"' "$ROOT/scripts/build-pkg.sh" || fail "pkg must enable the current user home"
grep -q 'enable_localSystem="false"' "$ROOT/scripts/build-pkg.sh" || fail "pkg must not install for all users"
grep -q 'auth="none"' "$ROOT/scripts/build-pkg.sh" || fail "user install must not require an admin password"

defaults="$("$SPLIT" show-config)"
printf '%s\n' "$defaults" | grep -qx 'pinVpnDns=1' || fail "default pin"
printf '%s\n' "$defaults" | grep -qx '192.168.10.0/24' || fail "default cidr"
printf '%s\n' "$defaults" | grep -qx '10.0.0.0/8' || fail "default 10/8"

python3 -c 'import json,sys; json.dump({"internalCidrs":["10.1.2.0/24","192.168.17.0/24"],"pinVpnDns":False,"targets":["192.168.10.69:5938"]}, open(sys.argv[1],"w"))' "$TMP/ok.json"
parsed="$("$SPLIT" show-config --config "$TMP/ok.json")"
printf '%s\n' "$parsed" | grep -q 'pinVpnDns=0' || fail "config pin off"
printf '%s\n' "$parsed" | grep -qx '10.1.2.0/24' || fail "config cidr"

python3 -c 'import json,sys; json.dump({"internalCidrs":["999.1.1.1/24"],"pinVpnDns":True}, open(sys.argv[1],"w"))' "$TMP/bad.json"
if "$SPLIT" show-config --config "$TMP/bad.json" >/dev/null 2>&1; then
  fail "invalid cidr should exit non-zero"
fi

# --- swift logic ---
BIN="$TMP/logic-tests"
xcrun swiftc \
  -sdk "$SDK" \
  -target arm64-apple-macosx14.0 \
  -swift-version 5 \
  -parse-as-library \
  -o "$BIN" \
  "$ROOT/app/FortiClientSplitTunnel/NetParse.swift" \
  "$ROOT/app/FortiClientSplitTunnel/ConfigStore.swift" \
  "$ROOT/app/FortiClientSplitTunnel/Shell.swift" \
  "$ROOT/app/FortiClientSplitTunnel/PrivilegeRunner.swift" \
  "$ROOT/app/FortiClientSplitTunnel/UninstallPlan.swift" \
  "$ROOT/app/FortiClientSplitTunnel/UpdateCheck.swift" \
  "$ROOT/app/FortiClientSplitTunnel/RouteMonitor.swift" \
  "$ROOT/tests/LogicTests.swift"
"$BIN"

echo "all tests passed"
