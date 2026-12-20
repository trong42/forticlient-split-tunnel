# FortiClient 分流

macOS 選單列工具。連上 FortiClient VPN 後，可讓指定的公司內網 IPv4 網段走 VPN，其餘一般上網流量走本機閘道。VPN 仍由 FortiClient 負責連線與中斷。

**[下載 v0.3.0 安裝包](https://github.com/trong42/forticlient-split-tunnel/releases/download/v0.3.0/FortiClientSplitTunnel-0.3.0.pkg)** · [版本說明](https://github.com/trong42/forticlient-split-tunnel/releases/tag/v0.3.0) · [最新發佈](https://github.com/trong42/forticlient-split-tunnel/releases/latest)

適用於 **Apple silicon、macOS 14 以上**。v0.3.0（build 27）在「概覽」加入動態路徑圖，並把網段、DNS 與連線測試整合到「分流網路」。使用前請確認組織允許本機分流。目前只處理 IPv4 路由，未調整 IPv6。

## 在選單列查看分流狀態

點選選單列圖示，打開「概覽」。**青綠線走 VPN，藍線走本機**。動畫表示路由方向，流量數字請看「統計」。點整張圖即可進入「分流網路」設定。

| 啟用前 · 外網也走 VPN | 啟用後 · 外網走本機 |
|:---:|:---:|
| ![全流量 VPN，內網可達但外網 IP 測試失敗](docs/images/overview-full.png) | ![分流運作中，兩個內網目標與外網 IP 測試均通過](docs/images/overview-split.png) |

左圖示範 VPN 不提供外網存取的情境。其他 VPN 可能允許上網，請以實測為準。本文截圖取自 v0.3.0 的原生介面，IP、網段、測試結果與統計均使用示範資料。

## 安裝與第一次使用

1. 下載並開啟 `FortiClientSplitTunnel-0.3.0.pkg`。安裝程式會將 App 放入 `~/Applications`，完成後自動啟動。安裝包未經 Developer ID 簽署或公證，macOS 可能會攔截。可在版本說明核對 SHA-256。
2. 首次啟動時，點導引圖中的「公司內網」→「內網網段」，輸入公司提供的 CIDR（例如 `10.1.2.0/24`）或單一 IPv4 位址，按「加入」。預設清單為空，至少需要一筆網段。
3. 選填「測試目標」。例如 `10.1.2.3:443` 會測試 TCP 443，只有 IP 則使用 Ping。**測試目標不會自動加入分流網段**。按「完成」，再按「開始使用」。
4. 用 FortiClient 連上 VPN，從「概覽」按「啟用分流」。修改路由需要管理員權限。回到「概覽」確認路徑，或開啟「路由」查看各網段使用的介面。
5. 若要回到 VPN 原本的路由，按「停用分流」。下次重新連上 VPN 後，再按「啟用分流」。若 App 啟動時偵測到分流已生效，會沿用現有狀態。

**從舊版更新**　選單列按「檢查更新」→「下載並安裝」，也可直接下載安裝包。安裝時會關閉舊版並重新啟動，請先完成進行中的 VPN 工作。若舊版裝在系統的 `/Applications`，請先匯出設定，再卸載舊版，避免同時留有兩份 App。

## 直接在路徑圖調整設定

點「概覽」的路徑圖，或開啟「設定…」（`⌘,`）→「分流網路」。原本的「連線測試」已整合到這一頁。

![分流網路設定，包含五個路徑節點、測試連線與測試明細](docs/images/settings-network.png)

| 點選節點 | 可查看或調整的項目 |
|---|---|
| 這台 Mac | 分流狀態、預設路由、路由偵測頻率（預設 5 秒）與健康檢查間隔（預設 30 秒） |
| FortiClient VPN | VPN 介面、固定 DNS 開關與各 DNS 伺服器的實際路由 |
| 公司內網 | 編輯網段與測試目標，查看每筆路由或測試結果 |
| 本機網路 | 實體介面、本機 IPv4 位址與閘道 |
| 網際網路 | 對外 IP、外網與系統 DNS 測試結果，可重新測試 |

| 公司內網 → 內網網段 | 公司內網 → 測試目標 |
|:---:|:---:|
| ![網段清單顯示目前介面，下方可快速加入常用私有網段](docs/images/company-networks.png) | ![測試目標清單分別顯示 TCP 與 Ping 結果](docs/images/company-targets.png) |

按「完成」會把變更帶回設定頁，橘色齒輪表示尚未儲存。按「取消」或點彈窗外會放棄這次彈窗的修改。**按「儲存設定」後，測試才會使用新清單。** 分流期間若修改網段或固定 DNS，請在概覽按「重新套用」。若只看到「停用分流」，可在方便中斷連線時停用再啟用。

- **網段重疊**　`10.0.0.0/8` 和 `172.16.0.0/12` 的快速開關預設關閉。若 Docker、Tailscale 或其他 VPN 也使用這些網段，請只加入需要的較小網段。
- **DNS 位址衝突**　預設會讓 VPN 推送的 DNS 位址走隧道。若本機設備使用相同 IP，分流期間會連到 VPN 端的位址。詳見[路由與 DNS 說明](docs/handoff.example.md)。
- **設定備份**　展開「匯入、匯出與還原設定」即可備份或匯入。還原預設值會清空網段和測試目標。

## 如何判讀連線失敗

選單列圖示下方的圓點顯示整體狀態。灰色表示 VPN 未連線，橘色表示 VPN 已連線但分流尚未完整套用，綠色表示分流已套用且目前沒有已知失敗。**紅色可能是路由被改回，也可能只有某個測試目標失敗。**

<img align="right" width="270" src="docs/images/overview-target-failed.png" alt="外網測試通過，但兩個內網目標中只有一個通過">

圖中外網仍走本機，內網有一個目標失敗。紅色虛線代表測試失敗，單憑這個結果無法判定 VPN 已中斷。

1. **確認路由**　在「路由」分頁查看內網網段是否走 VPN 介面，例如 `utun5`。介面編號可能改變。若換網路或喚醒後路由被改回，請按「重新套用」。
2. **找出失敗項目**　打開「檢查」→「檢查連線」，或在「分流網路」按「測試連線」並展開「測試明細」。底部的「檢查 VPN 連線」只會重新偵測 VPN 狀態。
3. **外網 IP 通過，網站仍打不開**　查看系統 DNS 與 VPN DNS 結果。外網檢查先 Ping `1.1.1.1`，失敗後再測 TCP 443，通過只代表測試端點可達。
4. **只有內網目標失敗**　確認目標主機已開機、服務正在監聽指定連接埠。若主機不回應 Ping，可改用已知可用的服務連接埠。VPN 未連線時會略過內網目標。

<br clear="right">

要比較分流前後的結果，可在 VPN 連線後先測一次，啟用分流後再測一次。測試本身不改路由。無法上網時也能到「設定 → 診斷與 Log」按「立即產生」建立診斷紀錄，或按「在 Finder 打開」查看 `app/events.log` 的歷次摘要與 `app/status.txt` 的最新明細。分享前請遮蔽 IP、DNS、帳號與設定內容。

## 統計與其他設定

<details>
<summary>查看連線統計與通用設定截圖</summary>

### 連線與流量統計

![統計分頁顯示連線時長、分流比例和兩種介面的流量](docs/images/menu-stats.png)

可查看今日、本週、本月的連線時間、分流比例與介面流量。按「匯出」可產生單日、每月、每年或自訂區間的 HTML 報表，並可列印成 PDF。

### 通用設定

![通用設定可調整登入啟動、外觀與自動更新頻率](docs/images/settings-general.png)

</details>

- 「通用」可調整登入時啟動、外觀與自動檢查更新頻率（每小時、每天或關閉）。「鍵盤快速鍵」可指定切換分流與開關面板的全域快捷鍵。
- 「提醒與保護」可調整 VPN 連線提示、斷線警告及結束前還原路由。預設在結束 App（`⌘Q`）時，若仍在分流，會先嘗試還原。
- 「管理員權限」可選擇啟用免重複輸入密碼。授權後會安裝受保護的腳本和限縮的 `sudoers` 規則，不儲存密碼。

設定檔與統計資料庫位於 `~/Library/Application Support/FortiClientSplitTunnel/`，檔名分別是 `config.json` 與 `stats.sqlite`。安裝版的日誌位於 `~/Library/Logs/FortiClientSplitTunnel/`，從專案內執行的開發版則使用 `logs/`。

要移除 App，請先匯出需要保留的設定，再到「設定 → 關於 → 卸載…」。卸載會移除登入項目、免密碼規則、App、設定與統計資料庫。專案內的 `logs/` 會保留。

## 命令列操作

若要單獨使用腳本，請先在 App 儲存網段，或準備 JSON 設定檔。省略 `--config` 會讀取腳本內的 `INTERNAL_CIDRS`，公開版預設為空，因此 `on` 和 `watch` 會拒絕啟用分流。

```bash
cd scripts
config="$HOME/Library/Application Support/FortiClientSplitTunnel/config.json"

# 預覽網段和 DNS 設定，不改路由
./forticlient-split-tunnel.sh show-config --config "$config"

# 連上 FortiClient 後啟用分流
sudo ./forticlient-split-tunnel.sh on --config "$config"

# 收集目前狀態，將範例目標換成自己的內網服務
sudo TARGETS="10.1.2.3:443" ./vpn-diagnose.sh snapshot split-on

# 要還原時再執行
sudo ./forticlient-split-tunnel.sh off --config "$config"
```

`snapshot` 只收集當下狀態與測試結果，寫入 `logs/vpn-diag/<時間戳記>/`。若要從連線前開始收集並等待 VPN，使用 `sudo NO_SPLIT=1 ./vpn-diagnose.sh auto`。未指定 `NO_SPLIT=1` 時，`auto` 會嘗試執行分流腳本的 `on`，不會自動帶入 App 的設定檔。

## 開發、測試與發佈

建置需要 Command Line Tools，不必安裝完整的 Xcode。「關於」和設定頁底部會顯示版本號與 build 編號。

修改 Swift 後，依序執行以下步驟。只改 `scripts/forticlient-split-tunnel.sh` 時，從專案目錄打開的 App 會直接用那支腳本，不用重建；要給別人的安裝檔仍要從第 4 步重做。

1. **執行離線測試**。不需要啟動 App 或連接 VPN。

   ```bash
   mkdir -p logs
   set -o pipefail
   ./tests/run-tests.sh 2>&1 | tee logs/offline-tests.log
   ```

2. **不進版，只建置**。選單列若已有這個 App，先點「結束」，否則開到的還是舊程式。

   ```bash
   ./scripts/build-app.sh --no-bump
   ```

3. **開啟開發版**。檢查選單列圖示、設定與「關於」裡的版本。要測分流就連上 FortiClient，再按「啟用分流」。

   ```bash
   open build/DEV-FortiClientSplitTunnel.app
   ```

4. **先提交功能變更與發佈說明**。若要使用發佈腳本，請同步更新 `scripts/publish-release.sh` 的 `NOTES`。進版前請確認工作區乾淨，進版提交只會包含 `version.env`。

5. **進版**。`patch` 會把 `0.1.0` 進成 `0.1.1`。較大的改動改用 `--bump minor`（`0.2.0`）或 `--bump major`（`1.0.0`）。這一步會更新 `version.env`、commit、打上 `vX.Y.Z` tag，並再建一次 App。它不會 push。

   ```bash
   ./scripts/build-app.sh --bump patch
   ```

6. **建立安裝包**。這一步不會進版，也不需要安裝到開發機。

   ```bash
   ./scripts/build-pkg.sh
   ```

7. **檢查發佈內容**。確認 `build/FortiClientSplitTunnel-版本號.pkg` 的版本正確，並檢查 GitHub CLI 的登入狀態。

   ```bash
   gh auth status
   ```

8. **發佈到 GitHub**。`publish-release.sh` 會推送目前的 commit 和標籤，並上傳安裝包。若該版本已發佈，腳本會覆蓋同名資產。發佈後確認最新正式版及其下載網址，舊版 App 會從 `releases/latest` 尋找更新。

   ```bash
   ./scripts/publish-release.sh
   gh release view --json tagName,assets,url
   ```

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
