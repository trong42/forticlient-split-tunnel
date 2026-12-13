#!/usr/bin/env bash
# Build the menu-bar app with the Command Line Tools (Xcode.app is not required).
# Interactive runs ask whether to bump the version. A bump commits version.env
# and creates an annotated git tag vX.Y.Z. It does not push.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/app/FortiClientSplitTunnel"
APP_OUT=""
RELEASE_MODE=0
VERSION_FILE="$ROOT/version.env"
SDK="$(xcrun --sdk macosx --show-sdk-path)"

BUMP=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --release)
      RELEASE_MODE=1
      shift
      ;;
    --out)
      [[ $# -ge 2 ]] || { echo "用法：--out <path>" >&2; exit 1; }
      APP_OUT="$2"
      shift 2
      ;;
    --bump)
      [[ $# -ge 2 ]] || { echo "用法：--bump patch|minor|major" >&2; exit 1; }
      BUMP="$2"
      shift 2
      ;;
    --bump=*)
      BUMP="${1#--bump=}"
      shift
      ;;
    --no-bump)
      BUMP="none"
      shift
      ;;
    --tag)
      BUMP="tag"
      shift
      ;;
    -h|--help)
      cat <<EOF
用法：./scripts/build-app.sh [--no-bump | --bump patch|minor|major | --tag]

  不加參數且在終端機中執行時，會詢問要不要進版。
  --no-bump          只建置
  --bump patch       0.1.0 → 0.1.1，commit 並打 tag
  --bump minor       0.1.0 → 0.2.0，commit 並打 tag
  --bump major       0.1.0 → 1.0.0，commit 並打 tag
  --tag              不進版，為目前版本打上 vX.Y.Z
EOF
      exit 0
      ;;
    *)
      echo "不認識的參數：$1" >&2
      exit 1
      ;;
  esac
done

[[ -f "$VERSION_FILE" ]] || { echo "找不到 $VERSION_FILE" >&2; exit 1; }
# shellcheck disable=SC1090
source "$VERSION_FILE"
[[ "${VERSION:-}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "VERSION 必須是 x.y.z" >&2; exit 1; }
[[ "${BUILD:-}" =~ ^[0-9]+$ ]] || { echo "BUILD 必須是整數" >&2; exit 1; }
# shellcheck disable=SC1091
source "$ROOT/scripts/lib/semver.sh"

require_clean_worktree() {
  local dirty
  dirty="$(git -C "$ROOT" status --porcelain)"
  if [[ -n "$dirty" ]]; then
    echo "工作區還有未提交的變更，請先 commit 再進版或打 tag：" >&2
    echo "$dirty" >&2
    exit 1
  fi
}

require_tag_absent() {
  if git -C "$ROOT" rev-parse -q --verify "refs/tags/$1" >/dev/null; then
    echo "tag $1 已經存在" >&2
    exit 1
  fi
}

write_version() {
  cat >"$VERSION_FILE" <<EOF
VERSION=$1
BUILD=$2
EOF
}

choose_bump() {
  local next_patch next_minor next_major
  next_patch="$(bump_semver "$VERSION" patch)"
  next_minor="$(bump_semver "$VERSION" minor)"
  next_major="$(bump_semver "$VERSION" major)"
  echo "目前版本 ${VERSION}（build ${BUILD}）"
  echo "  [Enter] 不進版，只建置"
  echo "  p       patch  → $next_patch"
  echo "  m       minor  → $next_minor"
  echo "  M       major  → $next_major"
  echo "  t       不進版，為目前版本打上 tag v${VERSION}"
  printf "選擇："
  local choice
  read -r choice
  case "$choice" in
    ""|n|none) BUMP="none" ;;
    p|patch) BUMP="patch" ;;
    m|minor) BUMP="minor" ;;
    M|major) BUMP="major" ;;
    t|tag) BUMP="tag" ;;
    *)
      echo "不認識的選擇：$choice" >&2
      exit 1
      ;;
  esac
}

if [[ -z "$BUMP" ]]; then
  if [[ -t 0 ]]; then
    choose_bump
  else
    BUMP="none"
  fi
fi

case "$BUMP" in
  none) ;;
  tag)
    require_clean_worktree
    require_tag_absent "v$VERSION"
    git -C "$ROOT" tag -a "v$VERSION" -m "v$VERSION"
    echo "已打上 tag v${VERSION}"
    ;;
  patch|minor|major)
    require_clean_worktree
    NEW_VERSION="$(bump_semver "$VERSION" "$BUMP")"
    NEW_BUILD=$((BUILD + 1))
    require_tag_absent "v$NEW_VERSION"
    write_version "$NEW_VERSION" "$NEW_BUILD"
    git -C "$ROOT" add -- version.env
    git -C "$ROOT" commit -m "$(cat <<EOF
將版本進到 ${NEW_VERSION}。

EOF
)"
    git -C "$ROOT" tag -a "v$NEW_VERSION" -m "v$NEW_VERSION"
    VERSION="$NEW_VERSION"
    BUILD="$NEW_BUILD"
    echo "已進版並打上 tag v${VERSION}"
    ;;
  *)
    echo "不認識的進版方式：$BUMP" >&2
    exit 1
    ;;
esac

if [[ "$RELEASE_MODE" -eq 1 ]]; then
  APP="${APP_OUT:-$ROOT/build/FortiClientSplitTunnel.app}"
  BUNDLE_EXEC="FortiClientSplitTunnel"
  BUNDLE_ID="com.tingrong.FortiClientSplitTunnel"
  BUNDLE_DISPLAY="FortiClient 分流"
  BUNDLE_ICON="$SRC/AppIcon.icns"
else
  APP="${APP_OUT:-$ROOT/build/DEV-FortiClientSplitTunnel.app}"
  BUNDLE_EXEC="DEV-FortiClientSplitTunnel"
  BUNDLE_ID="com.tingrong.FortiClientSplitTunnel.dev"
  BUNDLE_DISPLAY="[DEV] FortiClient 分流"
  BUNDLE_ICON="$SRC/AppIcon-Dev.icns"
  # 清掉舊版殘留的開發機同名 App，避免 Spotlight 搜尋到重複項目。
  rm -rf "$ROOT/build/FortiClientSplitTunnel.app" "$ROOT/build/FortiClientSplitTunnel-Dev.app"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

xcrun swiftc \
  -sdk "$SDK" \
  -target arm64-apple-macosx14.0 \
  -swift-version 5 \
  -parse-as-library \
  -module-name FortiClientSplitTunnel \
  -framework AppKit \
  -framework SwiftUI \
  -framework ServiceManagement \
  -framework Carbon \
  -lsqlite3 \
  -o "$APP/Contents/MacOS/$BUNDLE_EXEC" \
  "$SRC"/*.swift

sed \
  -e "s|__REPO_ROOT__|$ROOT|g" \
  -e "s|__MARKETING_VERSION__|$VERSION|g" \
  -e "s|__BUILD_NUMBER__|$BUILD|g" \
  "$SRC/Info.plist" > "$APP/Contents/Info.plist"
plutil -replace CFBundleExecutable -string "$BUNDLE_EXEC" "$APP/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "$BUNDLE_ID" "$APP/Contents/Info.plist"
plutil -replace CFBundleDisplayName -string "$BUNDLE_DISPLAY" "$APP/Contents/Info.plist"
plutil -replace CFBundleName -string "$BUNDLE_DISPLAY" "$APP/Contents/Info.plist"
cp "$BUNDLE_ICON" "$APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/scripts/forticlient-split-tunnel.sh" "$ROOT/scripts/vpn-diagnose.sh" "$APP/Contents/Resources/"
chmod +x "$APP/Contents/Resources/"*.sh \
  "$ROOT/scripts/forticlient-split-tunnel.sh" \
  "$ROOT/scripts/vpn-diagnose.sh" \
  "$ROOT/scripts/build-app.sh"

codesign --force --sign - "$APP"
echo "Built $APP （版本 ${VERSION}，build ${BUILD}）"
