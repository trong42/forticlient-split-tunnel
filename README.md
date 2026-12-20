# forticlient-split-tunnel

在 macOS 上讓 FortiClient VPN 只承載公司內網流量，一般上網仍走本機網路。

公司 VPN 是全流量，連上後整台 Mac 會無法上網。這個專案在本機改路由：內網走 VPN 的 `utun`，預設路由拉回本機閘道。VPN 推送的 DNS 若落在本機網段裡，會用 host route 把那些位址固定走 VPN。做法見 [`docs/handoff.example.md`](docs/handoff.example.md)。

## Menu bar App

選單列常駐。圖示是一路分成兩路：左邊藍色是家裡的網路，右邊青色是公司 VPN。底下的圓點是目前狀態：

| 圓點 | 意義 |
|------|------|
| 灰 | VPN 未連線 |
| 橘 | VPN 已連，一般上網仍走公司隧道 |
| 綠 | 分流運作中 |
| 紅 | 路由被改回去，需要重新套用；或分流已開但檢查失敗 |

### 介面預覽

| 連線與流量統計 | 獨立設定視窗（通用） |
|:---:|:---:|
| ![統計分頁](docs/images/menu-stats.png) | ![設定通用](docs/images/settings-general.png) |

### 主要功能與運作方式

- **手動觸發分流，不自動接管網路**：每次打開 App 都從「未啟用」開始，必須按下「啟用分流」才會將預設路由切換回家裡網路。若連線期間因換 Wi-Fi 或休眠喚醒導致路由被改回，圖示會變紅提示「重新套用」。
- **連線提示與斷線警告**：偵測到 FortiClient VPN 連上時會自動展開選單列面板詢問是否啟用分流；若連線中突然斷開，會跳出系統警告視窗提醒。
- **結束前安全還原**：結束 App（`⌘Q` 或點「結束」）時，若偵測到分流仍在運作，會先執行停用並還原為全流量再離開（可在設定中關閉）。
- **免重複輸入密碼（可選）**：預設每次修改路由皆會跳出管理員密碼視窗；在「設定 > 管理員權限」開啟授權後，會將腳本安裝至系統保護目錄並寫入限縮的 `sudoers` 規則，之後切換分流與結束還原皆免再打密碼（不儲存密碼）。
- **使用統計與 HTML 報表**：透過本機 SQLite（`stats.sqlite`）記錄每次 VPN 連線時長、分流佔比與 VPN／實體網卡介面流量，支援今日／本週／本月統計，並可匯出單日、每月、每年或自訂區間的獨立 HTML 報表（支援列印成 PDF）。
- **全域快速鍵與動態外觀**：支援錄製「切換分流」與「打開／收合面板」全域熱鍵（免輔助使用權限），以及跟隨系統／淺色／深色外觀切換。
- **獨立雙欄設定視窗**：按底部「設定…」或 `⌘,` 開啟（開啟時會在 Dock 暫時顯示圖示，關閉後恢復純狀態列常駐），支援即時搜尋、上一頁／下一頁導覽、記憶視窗大小與未儲存變更防呆。
- **自動檢查更新**：支援背景檢查 GitHub Releases（每小時／每天／關閉），下載安裝檔時即時顯示進度條與百分比。

設定與統計資料庫存在：

- 設定檔：`~/Library/Application Support/FortiClientSplitTunnel/config.json`
- 統計資料庫：`~/Library/Application Support/FortiClientSplitTunnel/stats.sqlite`

第一次打開時內網網段是空的，會跳出導引。至少填一個網段後才能啟用分流。內網測試目標可以留空；有 port 時只測 TCP。設定裡可以匯出、匯入全部設定，也可以還原預設值。還原後內網網段和測試目標會清空。

在「設定 → 分流網路」查看 IPv4 路徑。藍線代表本機，青綠線代表 VPN，動畫標示路由方向，不量測即時流量。將游標移到圖示上，再點一下即可開啟對應的彈窗。

| 節點 | 可查看或調整的項目 |
|---|---|
| 這台 Mac | 分流狀態、路由偵測頻率與健康檢查間隔 |
| FortiClient VPN | VPN 介面、固定 DNS 開關及 DNS 路由 |
| 公司內網 | 切換「內網網段」與「測試目標」，新增或移除項目、查看路由及測試結果 |
| 本機網路 | 本機介面、IPv4 位址、閘道與預設路由 |
| 網際網路 | 對外 IP、外網與系統 DNS 測試結果，可重新測試 |

按「完成」將修改帶回頁面，橘色齒輪表示尚未儲存。按「取消」或點彈窗外會放棄這次彈窗的修改。最後按「儲存設定」，首次設定時則按「開始使用」。分流已啟用時，修改網段或 DNS 後請重新套用分流。

要比對分流前後的連線，先儲存設定，連上 VPN 後按「測試連線」，再啟用分流重測。測試本身不修改路由。紅色虛線表示探測失敗，無法單憑這項結果判斷公司是否封鎖上網。外網 IP 通過時仍可展開明細檢查 DNS。VPN 未連線時略過內網目標。即使無法上網，也能從「診斷與 Log」查看 `app/events.log` 的歷次摘要和 `app/status.txt` 的最新明細。

`10.0.0.0/8` 與 `172.16.0.0/12` 是選用的快速開關，預設關閉。範圍很大，Docker、Tailscale 或其他 VPN 若用到這些網段，流量會走公司 VPN。固定 VPN DNS 期間，本機網段上與 VPN DNS 同號的設備會連不到。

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

安裝程式不能反安裝。打開 App 的「設定 > 關於」，按最下面的「卸載…」。它會先移出登入項目，再問管理員密碼、還原路由、移除免密碼規則，並刪掉使用者「應用程式」資料夾裡的 App、設定檔與統計資料庫。專案裡的 `logs/` 會留下。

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
| `docs/handoff.example.md` | 公開的做法說明 |
| `docs/handoff.md` | 本機交接（含真實 IP，不進 git） |

## 腳本

App 沒開時仍可直接用腳本。`--config` 可省略，省略時用腳本開頭的預設網段，並固定 VPN DNS。

```bash
cd scripts

# 連上 FortiClient 後
sudo ./forticlient-split-tunnel.sh on --config ~/Library/Application\ Support/FortiClientSplitTunnel/config.json

# 還原（或直接斷開 FortiClient）
sudo ./forticlient-split-tunnel.sh off --config ~/Library/Application\ Support/FortiClientSplitTunnel/config.json

# 診斷（VPN 連線前或連線後執行皆可；可離線，結果留在 logs/）
sudo TARGETS="10.1.2.3:443" ./vpn-diagnose.sh auto
```
