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

開發版建置與正式安裝檔完全隔離（開發版會加上 [DEV] 名稱前綴與圖示角標），正式版安裝檔不變。
VPN 連上時會自動打開選單列面板，方便立即決定是否啟用分流（可在設定中關閉）。
新增經典雙路分流 App Icon；停用分流時清掉本機路由快取，結束前若分流還在會先停用。"

if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  gh release upload "$TAG" "$PKG" --repo "$REPO" --clobber
else
  gh release create "$TAG" "$PKG" --repo "$REPO" --title "$TAG" --notes "$NOTES"
fi

echo "已發佈 https://github.com/${REPO}/releases/tag/${TAG}"
