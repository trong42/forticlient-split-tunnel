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

設定視窗全面擴充並融合「關於」分頁：
- 通用：支援切換外觀模式（跟隨系統／淺色／深色）與自動檢查更新頻率（關閉／每小時／每天）。
- 提醒與保護：新增「結束 App 前自動停用分流」保護開關。
- 分流網路 & 連線測試：快速勾選常用私有網段、一鍵恢復預設網段，並可自訂路由偵測與健康檢查頻率。
- 鍵盤快速鍵：新增「切換分流」與「打開／收合面板」全域快速鍵錄製（免輔助使用權限）。
- 關於：整合進設定視窗，含 App 簡介、快捷按鈕、更新狀態與上次檢查時間。"

if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  gh release upload "$TAG" "$PKG" --repo "$REPO" --clobber
else
  gh release create "$TAG" "$PKG" --repo "$REPO" --title "$TAG" --notes "$NOTES"
fi

echo "已發佈 https://github.com/${REPO}/releases/tag/${TAG}"
