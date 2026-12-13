# forticlient-split-tunnel

在 macOS 上讓 FortiClient VPN 只承載公司內網流量，一般上網仍走本機網路。

公司 VPN 是全流量，連上後整台 Mac 會無法上網。這個專案在本機改路由：內網走 VPN 的 `utun`，預設路由拉回家裡的閘道。公司 DNS（`192.168.0.249` / `.250`）和家裡的 `192.168.0.0/24` 重疊，所以會用 host route 把這兩個位址固定走 VPN。完整背景與實測紀錄見 [`docs/handoff.md`](docs/handoff.md)。

## Menu bar App

選單列常駐。圖示是一路分成兩路：左邊藍色是家裡的網路，右邊青色是公司 VPN。底下的圓點是目前狀態：

| 圓點 | 意義 |
|------|------|
| 灰 | VPN 未連線 |
| 橘 | VPN 已連，一般上網仍走公司隧道 |
| 綠 | 分流運作中 |
| 紅 | 路由被改回去，需要重新套用；或分流已開但檢查失敗 |

點開可以看預設路由、外網、DNS、內網測試目標，以及啟用／停用分流。啟用、停用、重新套用、產生診斷 log 都會再問一次管理員密碼。分流開著時，若重連 VPN、換網路或休眠喚醒把路由改回去，圖示會變紅，要按「重新套用」才會再改路由，不會自動套用。每次打開 App 都從未啟用開始；若偵測到分流已在運作，會顯示為運作中。結束 App 時若分流還在，會先停用分流（問一次密碼）；取消或失敗就不結束。

設定（內網網段、是否固定 VPN DNS、測試目標、登入時啟動）存在：

`~/Library/Application Support/FortiClientSplitTunnel/config.json`

預設內網網段是 `10.0.0.0/8`、`172.16.0.0/12`、`192.168.10.0/24`、`192.168.17.0/24`。預設測試目標是 `192.168.10.69:5938`（TeamViewer 區域網路）。有 port 時只測 TCP。

`10.0.0.0/8` 與 `172.16.0.0/12` 範圍很大。Docker、Tailscale 或其他 VPN 若用到這些網段，流量會走公司 VPN。固定 VPN DNS 期間，家裡的 `192.168.0.249` / `.250` 會連不到。

### 修改後怎麼測、怎麼出安裝檔

需要 Command Line Tools（不必安裝 Xcode）。只支援 Apple silicon、macOS 14 以上。版本顯示在「關於」和設定頁底部，格式是 `0.1.0（1）`：前面是版本，括號裡是 build。

改 Swift 之後照下面做。只改 `scripts/forticlient-split-tunnel.sh` 時，從專案目錄打開的 App 會直接用那支腳本，不用重建；要給別人的安裝檔仍要從第 4 步重做。

1. **離線測試**（不用開 App，也不用 VPN）：

   ```bash
   ./tests/run-tests.sh
   ```

2. **不進版，只建置**。選單列若已有這個 App，先點「結束」，否則開到的還是舊程式。

   ```bash
   ./scripts/build-app.sh --no-bump
   ```

3. **點開執行檔，自己看一輪**。看選單列圖示、設定，以及「關於」裡的版本。要測分流就連上 FortiClient，再按「啟用分流」。

   ```bash
   open build/DEV-FortiClientSplitTunnel.app
   ```

4. **先 commit 功能變更。** 進版要求工作區是乾淨的，而且進版那一個 commit 只會包含 `version.env`。

5. **進版。** `patch` 會把 `0.1.0` 進成 `0.1.1`。較大的改動改用 `--bump minor`（`0.2.0`）或 `--bump major`（`1.0.0`）。這一步會更新 `version.env`、commit、打上 `vX.Y.Z` tag，並再建一次 App。它不會 push。

   ```bash
   ./scripts/build-app.sh --bump patch
   ```

6. **用新版本做安裝檔。** 安裝程式會把 App 放到目前使用者的「應用程式」資料夾（`~/Applications`），這一步不用管理員密碼。若以前裝在系統的 `/Applications`，新安裝檔不會蓋掉它，請先從舊 App 卸載。檔名裡的版號跟 `version.env` 一樣。`build-pkg.sh` 不會再進版。

   ```bash
   ./scripts/build-pkg.sh
   open "build/FortiClientSplitTunnel-$(sed -n 's/^VERSION=//p' version.env).pkg"
   ```

7. **確認 GitHub CLI。** 這台機器只要做一次。沒有 `gh` 就安裝，還沒登入就登入：

   ```bash
   command -v gh || brew install gh
   gh auth status || gh auth login
   ```

8. **推上 GitHub 並發佈 Release。** `publish-release.sh` 會 push 目前的 commit 和 `vX.Y.Z` tag，再把 `.pkg` 掛到該 tag 的 Release。已安裝的 App 啟動時會讀 `releases/latest`；有較新的安裝檔時，選單列出現「下載並安裝」。它會打開安裝程式。安裝程式先關掉正在跑的舊版，裝好後自動打開新版。帶有檢查功能的那一版不會提示自己，從下一個 Release 起才會出現更新。

   ```bash
   ./scripts/publish-release.sh
   ```

`build/` 裡的 App 和 `.pkg` 不會進 git。安裝檔沒有 Developer ID，也沒有公證。在這台 Mac 上可以直接雙擊。拿到別台 Apple silicon、macOS 14 以上的 Mac 時，系統會擋下未驗證的開發者；到「系統設定 > 隱私權與安全性」允許之後才能安裝。Intel Mac 與 macOS 13 以前無法使用。

安裝程式不能反安裝。打開 App 的「設定」，按最下面的「卸載」。它會先移出登入項目，再問管理員密碼、還原路由，並刪掉使用者「應用程式」資料夾裡的 App。這個程式沒有另外的圖示檔，啟動台看到的就是那個 App。專案裡的 `logs/` 會留下。

## 目錄

| 路徑 | 內容 |
|------|------|
| `version.env` | 版本號與 build 號 |
| `tests/run-tests.sh` | 離線測試（不需 VPN、root 或網路） |
| `app/FortiClientSplitTunnel/` | Menu bar App 原始碼 |
| `scripts/build-app.sh` | 編譯並 ad-hoc 簽章 |
| `scripts/build-pkg.sh` | 做成雙擊安裝的 `.pkg` |
| `scripts/publish-release.sh` | 把 tag 和 `.pkg` 發到 GitHub Release |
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
