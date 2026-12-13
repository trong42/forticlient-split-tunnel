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

只有按下「啟用分流」才會改用本機網路上網；路由被改回去時只提醒，要按「重新套用」，不再自動套用。
每次打開 App 都從未啟用開始，並自動偵測分流是否已在運作。
結束 App 時若分流還在，會先停用分流再離開；取消密碼就不結束。
安裝檔會放到個人的「應用程式」資料夾。這一步不用管理員密碼。若已開著舊版，安裝時會先關掉它，裝好後自動打開。"

if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  gh release upload "$TAG" "$PKG" --repo "$REPO" --clobber
else
  gh release create "$TAG" "$PKG" --repo "$REPO" --title "$TAG" --notes "$NOTES"
fi

echo "已發佈 https://github.com/${REPO}/releases/tag/${TAG}"
