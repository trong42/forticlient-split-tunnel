#!/usr/bin/env bash
# Build a double-clickable Installer package that puts the app in ~/Applications.
# Installing for the current user does not ask for an administrator password.
# Changing routes still asks later, from inside the app.
# The package is unsigned (no Developer ID). Other Macs must allow it in
# System Settings before Installer will open it.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
source "$ROOT/version.env"
"$ROOT/scripts/build-app.sh" --no-bump

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/root" "$STAGE/resources"

cp -R "$ROOT/build/FortiClientSplitTunnel.app" "$STAGE/root/FortiClientSplitTunnel.app"
# 安裝包不要帶這台開發機的專案路徑。
plutil -remove FortiSplitRepoRoot "$STAGE/root/FortiClientSplitTunnel.app/Contents/Info.plist"
codesign --force --sign - "$STAGE/root/FortiClientSplitTunnel.app"

mkdir -p "$STAGE/scripts"
COPYFILE_DISABLE=1 cp "$ROOT/scripts/pkg-scripts/preinstall" "$ROOT/scripts/pkg-scripts/postinstall" "$STAGE/scripts/"
sed "s/__VERSION__/${VERSION}/g" "$ROOT/scripts/pkg-scripts/relaunch.sh" > "$STAGE/scripts/relaunch.sh"
chmod 755 "$STAGE/scripts/preinstall" "$STAGE/scripts/postinstall" "$STAGE/scripts/relaunch.sh"

pkgbuild \
  --root "$STAGE/root" \
  --scripts "$STAGE/scripts" \
  --identifier com.tingrong.FortiClientSplitTunnel \
  --version "$VERSION" \
  --install-location Applications \
  "$STAGE/FortiClientSplitTunnel-component.pkg"

# pkgbuild 預設把元件標成 auth=root，雙擊時仍會問管理員密碼。
EXPANDED="$STAGE/expanded-component"
pkgutil --expand "$STAGE/FortiClientSplitTunnel-component.pkg" "$EXPANDED"
sed -i '' 's/auth="root"/auth="none"/' "$EXPANDED/PackageInfo"
find "$EXPANDED" -name '._*' -delete
grep -q 'auth="none"' "$EXPANDED/PackageInfo"
grep -q 'install-location="Applications"' "$EXPANDED/PackageInfo"
rm -f "$STAGE/FortiClientSplitTunnel-component.pkg"
pkgutil --flatten "$EXPANDED" "$STAGE/FortiClientSplitTunnel-component.pkg"
rm -rf "$EXPANDED"

cat >"$STAGE/resources/welcome.html" <<'EOF'
<!DOCTYPE html>
<html lang="zh-Hant">
<head>
<meta charset="utf-8">
<style>
  body { font-family: -apple-system, sans-serif; font-size: 13px; line-height: 1.45; }
</style>
</head>
<body>
<p>這個安裝程式會把 <strong>FortiClient 分流</strong> 放到你個人的「應用程式」資料夾，不會寫進系統的「應用程式」。</p>
<p>這一步不用管理員密碼。若選單列已經開著舊版，安裝時會先關掉它，裝好後自動打開新版。它會住在選單列，不出現在 Dock。</p>
<p>改路由時，App 會另外再問一次管理員密碼。那一步不在這個安裝畫面裡。</p>
</body>
</html>
EOF

cat >"$STAGE/resources/conclusion.html" <<'EOF'
<!DOCTYPE html>
<html lang="zh-Hant">
<head>
<meta charset="utf-8">
<style>
  body { font-family: -apple-system, sans-serif; font-size: 13px; line-height: 1.45; }
</style>
</head>
<body>
<p>安裝完成。App 會自動打開，圖示出現在選單列。</p>
<p>連上 FortiClient 之後，點選單列圖示，再按「啟用分流」。</p>
</body>
</html>
EOF

cat >"$STAGE/distribution.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>FortiClient 分流</title>
    <welcome file="welcome.html" mime-type="text/html"/>
    <conclusion file="conclusion.html" mime-type="text/html"/>
    <options customize="never" require-scripts="true" hostArchitectures="arm64"/>
    <domains enable_localSystem="false" enable_currentUserHome="true" enable_anywhere="false"/>
    <installation-check script="installationCheck()"/>
    <script>
    <![CDATA[
    function installationCheck() {
        if (system.compareVersions(system.version.ProductVersion, "14.0") < 0) {
            my.result.message = "需要 macOS 14 或更新的版本。";
            my.result.type = "Fatal";
            return false;
        }
        return true;
    }
    ]]>
    </script>
    <choices-outline>
        <line choice="app"/>
    </choices-outline>
    <choice id="app" title="FortiClient 分流" description="選單列上的 VPN 分流工具">
        <pkg-ref id="com.tingrong.FortiClientSplitTunnel"/>
    </choice>
    <pkg-ref id="com.tingrong.FortiClientSplitTunnel" version="${VERSION}" onConclusion="none" auth="none">FortiClientSplitTunnel-component.pkg</pkg-ref>
</installer-gui-script>
EOF

OUT="$ROOT/build/FortiClientSplitTunnel-${VERSION}.pkg"
productbuild \
  --distribution "$STAGE/distribution.xml" \
  --resources "$STAGE/resources" \
  --package-path "$STAGE" \
  "$OUT"

echo "Built $OUT"
