# forticlient-split-tunnel

在 macOS 上讓 FortiClient VPN 只承載公司內網流量，一般上網仍走本機網路。

公司 VPN 是全流量，連上後整台 Mac 會無法上網。這個專案在本機改路由：內網走 VPN 的 `utun`，預設路由拉回家裡的閘道。公司 DNS（`192.168.0.249` / `.250`）和家裡的 `192.168.0.0/24` 重疊，所以會用 host route 把這兩個位址固定走 VPN。完整背景與實測紀錄見 [`docs/handoff.md`](docs/handoff.md)。

## Menu bar App

選單列常駐。圖示是一路分成兩路（這台 Mac 分到家裡的網路與公司 VPN），顏色就是目前狀態：

| 顏色 | 意義 |
|------|------|
| 灰 | VPN 未連線 |
| 橘 | VPN 已連，一般上網仍走公司隧道 |
| 綠 | 分流運作中 |
| 紅 | 路由被改回去，需要重新套用；或分流已開但檢查失敗 |

點開可以看預設路由、外網、DNS、內網測試目標，以及啟用／停用分流。啟用、停用、重新套用、產生診斷 log 都會再問一次管理員密碼。分流開著時，若重連 VPN、換網路或休眠喚醒把路由改回去，會再跳一次密碼。

設定（內網網段、是否固定 VPN DNS、測試目標、登入時啟動）存在：

`~/Library/Application Support/FortiClientSplitTunnel/config.json`

預設內網網段是 `10.0.0.0/8`、`172.16.0.0/12`、`192.168.10.0/24`、`192.168.17.0/24`。預設測試目標是 `192.168.10.69:5938`（TeamViewer 區域網路）。有 port 時只測 TCP。

`10.0.0.0/8` 與 `172.16.0.0/12` 範圍很大。Docker、Tailscale 或其他 VPN 若用到這些網段，流量會走公司 VPN。固定 VPN DNS 期間，家裡的 `192.168.0.249` / `.250` 會連不到。

### 建置與開啟

需要 Command Line Tools（不必安裝 Xcode）。只支援 Apple silicon。

```bash
./scripts/build-app.sh
open build/FortiClientSplitTunnel.app
```

在終端機執行時會詢問要不要進版。直接按 Enter 只建置、不改版本。選 patch／minor／major 時，工作區必須是乾淨的：腳本會更新 `version.env`、commit，並打上 `vX.Y.Z` 這個 tag（不會 push）。非互動環境預設不進版，也可以寫 `./scripts/build-app.sh --bump patch`。

版本顯示在「關於」和設定頁底部，格式是 `0.1.0（1）`：前面是版本，括號裡是 build。

產物是 ad-hoc 簽章的 `build/FortiClientSplitTunnel.app`，不會進 git。登入時啟動若失敗，設定頁會說明原因；要跟著登入穩定起來，把 App 複製到「應用程式」再打開一次。

App 會優先呼叫專案裡的 `scripts/forticlient-split-tunnel.sh`，所以改腳本後不用重建。改 Swift 才需要再跑 `./scripts/build-app.sh`。

離線測試：

```bash
./tests/run-tests.sh
```

## 目錄

| 路徑 | 內容 |
|------|------|
| `version.env` | 版本號與 build 號 |
| `tests/run-tests.sh` | 離線測試（不需 VPN、root 或網路） |
| `app/FortiClientSplitTunnel/` | Menu bar App 原始碼 |
| `scripts/build-app.sh` | 編譯並 ad-hoc 簽章 |
| `scripts/forticlient-split-tunnel.sh` | 分流開關：`on` / `off` / `status` / `watch` / `show-config` |
| `scripts/vpn-diagnose.sh` | 離線診斷，結果寫進 `logs/` |
| `logs/app/` | App 狀態（`status.txt`）與操作紀錄（`events.log`） |
| `logs/vpn-diag/` | 診斷 log（含 IP，勿公開，不會被 commit） |
| `docs/handoff.md` | 交接文件 |

## 腳本

App 沒開時仍可直接用腳本。`--config` 可省略，省略時用腳本開頭的預設網段，並固定 VPN DNS。

```bash
cd scripts

# 連上 FortiClient 後
sudo ./forticlient-split-tunnel.sh on --config ~/Library/Application\ Support/FortiClientSplitTunnel/config.json

# 還原（或直接斷開 FortiClient）
sudo ./forticlient-split-tunnel.sh off --config ~/Library/Application\ Support/FortiClientSplitTunnel/config.json

# 診斷（VPN 連線前或連線後執行皆可；可離線，結果留在 logs/）
sudo TARGETS="192.168.10.69:5938" ./vpn-diagnose.sh auto
```
