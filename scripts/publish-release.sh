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

選單列視窗改為依目前分頁內容自動調整高度：較短的分頁不再留白，只有內容接近螢幕可用高度時才啟動滾輪滾動。
包含「統計」分頁 HTML 報表匯出、每小時自動背景檢查更新與概覽時間顯示。"

if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  gh release upload "$TAG" "$PKG" --repo "$REPO" --clobber
else
  gh release create "$TAG" "$PKG" --repo "$REPO" --title "$TAG" --notes "$NOTES"
fi

echo "已發佈 https://github.com/${REPO}/releases/tag/${TAG}"
