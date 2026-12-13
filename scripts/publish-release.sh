#!/usr/bin/env bash
# Push the version tag and attach the pkg to a public GitHub Release.
# The menu-bar app reads https://api.github.com/repos/trong42/forticlient-split-tunnel/releases/latest
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
source "$ROOT/version.env"

TAG="v${VERSION}"
PKG="$ROOT/build/FortiClientSplitTunnel-${VERSION}.pkg"
REPO="trong42/forticlient-split-tunnel"

git -C "$ROOT" rev-parse -q --verify "refs/tags/${TAG}" >/dev/null \
  || { echo "沒有 tag ${TAG}。請先 ./scripts/build-app.sh --bump patch|minor|major" >&2; exit 1; }
[[ -f "$PKG" ]] || { echo "找不到 $PKG。請先 ./scripts/build-pkg.sh" >&2; exit 1; }
command -v gh >/dev/null \
  || { echo "需要 GitHub CLI。先 brew install gh，再 gh auth login。" >&2; exit 1; }

git -C "$ROOT" push origin HEAD
git -C "$ROOT" push origin "refs/tags/${TAG}"

NOTES="FortiClient 分流 ${VERSION}

設定頁獨立成寬敞的彈跳視窗（支援 ⌘, 開啟與 ⌘S 儲存），並將「產生診斷 Log」與「打開 Log 資料夾」移入設定視窗。
選單列主面板精簡為 概覽 / 路由 / 檢查 / 統計 四個分頁，底部改為檢查 VPN 連線、檢查更新、設定與關於。"

if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  gh release upload "$TAG" "$PKG" --repo "$REPO" --clobber
else
  gh release create "$TAG" "$PKG" --repo "$REPO" --title "$TAG" --notes "$NOTES"
fi

echo "已發佈 https://github.com/${REPO}/releases/tag/${TAG}"
