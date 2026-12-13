# 交接文件：FortiClient VPN 分流（split tunnel）

整理自 2026-12-04 ～ 2026-12-13 的對話。下一步是把現有的 shell 腳本做成 Mac App，語言與架構尚未決定。

## 1. 目標

連上公司的 FortiClient VPN 後：

- 公司內網流量走 VPN
- 其餘一般上網流量走這台 Mac 自己的網路（家裡路由器）

公司 VPN 是全流量（full tunnel），而且公司那邊不提供對外上網，所以連上 VPN 後整台 Mac 就無法上網。公司端（IT）沒有開分流，只能在本機改路由。

## 2. 實測到的環境（來自 `logs/vpn-diag/`）

### 本機

| 項目 | 值 |
|------|----|
| 機器 | Mac mini（arm64），macOS 27.2.1 |
| 有線網路 | `en8`（USB 10/100/1000 LAN），`192.168.0.140` |
| Wi-Fi | `en1`，`192.168.0.216`（和有線同時在同一個網段） |
| 家裡路由器 | `192.168.0.1`，網段 `192.168.0.0/24` |
| 家裡 DNS（DHCP） | `168.95.1.1`、`8.8.8.8` |
| 家裡對外 IP | `36.238.184.14` |
| 家裡其他設備 | k3s 節點 `192.168.0.50–54`、Synology NAS `192.168.0.97`、某台設備在 `192.168.0.250` |

### FortiClient

- App Store 版「FortiClient VPN」，使用 **Network Extension**（程序 `forticlientVPN.app/PlugIns/PacketTunnelVPN.appex`）。
- 連上後建立 `utun8`，本機 VPN IP `10.10.40.2`（`inet 10.10.40.2 --> 10.10.40.2`）。
  - `utun` 編號可能會變，程式不可寫死 `utun8`。
- **全流量的寫法**：直接把主要預設路由改成 `default link#29 UCSg utun8`（沒有 gateway IP）。
  - 原本走家裡路由器的預設路由還在，但被降為只綁 `en8`、`en1` 的 scoped 路由（`UGScIg`）。
  - **不是**很多 VPN 常用的 `0/1` + `128.0/1` 寫法（程式兩種都要處理）。
- 推送的 DNS：`192.168.0.250`、`192.168.0.249`，綁在 `utun8`，是系統的主要 resolver。
- 不推 proxy；`pf` 防火牆是關的。

### 公司端

| 項目 | 值 | 備註 |
|------|----|------|
| 內網網段 | `192.168.10.0/24`、`192.168.17.0/24` | 使用者提供 |
| 其他網段 | `10.0.0.0/8`、`172.16.0.0/12` | 推測值，VPN IP 在 `10.10.x` |
| 公司 DNS | `192.168.0.249`、`192.168.0.250` | **與家裡網段重疊** |
| 公司電腦 | `192.168.10.69`，是 **macOS** | 用 TeamViewer「區域網路連線」連入（TCP `5938`） |
| 其他 | 公司 VPN **封鎖 TeamViewer 雲端連線** | 所以只能走內網 IP 直連 |

## 3. 問題成因

1. **全流量**：主要預設路由在 `utun8`，所有對外流量進 VPN 後被公司擋掉。
2. **DNS 網段衝突**：公司 DNS `192.168.0.249/.250` 落在家裡 `192.168.0.0/24` 內。只要預設路由回到家裡，送往公司 DNS 的查詢就會走家裡網段的直連路由，被送到家裡的 `192.168.0.250`（不是 DNS），導致所有網域解析失敗。

## 4. 分流做法（`scripts/forticlient-split-tunnel.sh on`）

全部用 `route` 指令，需要 root：

1. 偵測本機實體網路介面與路由器：先看目前預設路由；若已被 VPN 接管，改從 `networksetup -getinfo` 找有 Router 的 `en*` 服務。
2. 偵測 VPN 介面：依序找 `0/1` 路由 → 預設路由在 `utun*` → 綁在 `utun*` 的私有網段路由 → 有 IPv4 的 `utun*`。
3. 移除全流量路由：
   - 有 `0/1`、`128.0/1` 就刪掉（記錄為 `halves` 寫法）。
   - 主要預設路由在 `utun*` 就刪掉（記錄為 `default` 寫法）。
4. `route add default <家裡路由器>`。
5. 每個內網網段：`route add -net <CIDR> -interface <utunX>`；`/32` 或不帶前綴時用 `-host`。
6. 從 `scutil --dns` 找出綁在 VPN 介面的 DNS，逐一 `route add -host <DNS> -interface <utunX>`，解決網段衝突。
   - 副作用：分流期間家裡的 `192.168.0.249/.250` 連不到。
7. 狀態寫進 `/tmp/forticlient-split-tunnel/state.env`（root 擁有），`off` 會讀它來還原。

其他指令：

- `off`：刪除加上的路由；VPN 還連著時，依記錄的寫法把全流量路由加回去。最乾淨的還原方式是斷開再重連 FortiClient。
- `watch`：每 5 秒重新套用一次，用於 FortiClient 會把路由改回去的情況（實測 60 秒內沒有發生）。
- `status`：顯示路由、utun、狀態檔、對外 IP。

DNS 維持使用公司 DNS：實測公司 DNS 經 VPN 能正常解析外部網址（`www.google.com`），所以沒有改 DNS。腳本內有 `SPLIT_DNS_SERVERS` 選項，但沒用過，也沒驗證。

## 5. 診斷腳本（`scripts/vpn-diagnose.sh`）

VPN 連線期間本機無法連外，所以寫了離線也能跑、結果全部寫進 log 的診斷工具：

- `sudo ./vpn-diagnose.sh auto`：
  1. pre-vpn：記錄未連 VPN 的基準狀態
  2. 等 FortiClient 連線
  3. vpn-full：記錄 FortiClient 原本的全流量狀態
  4. 自動執行 `on`
  5. split-on：記錄分流後的狀態
  6. 監控 60 秒，看路由會不會被改回去
  - 如果 VPN 已經連上，會跳過 pre-vpn。
- `sudo ./vpn-diagnose.sh snapshot <label>`：單次記錄與測試。
- 環境變數：`TARGETS="host host:port"`、`NAMES="內部網域"`、`NO_SPLIT=1`、`VPN_WAIT_TIMEOUT`、`MONITOR_SECS`。
- 輸出到 `logs/vpn-diag/<時間>/`，包含 `summary.txt`（PASS/FAIL）和 `full.log`（完整指令輸出）。
- 收集內容：路由表、`ifconfig`、`scutil --dns`/`--proxy`、`networksetup`、FortiClient 程序、`pfctl`。
- 測試內容：ping 路由器與外部 IP、DNS（系統 resolver、`@1.1.1.1`、`@公司DNS`）、HTTPS、對外 IP、traceroute、內網 ping 與 TCP port、網段重疊警告。
- 按 Ctrl+C 也會把 log 的擁有者改回原使用者（避免 root 擁有導致下次無法寫入）。

## 6. 測試紀錄

| Log | 情境 | 結果 |
|-----|------|------|
| `20261213-105432` | VPN 已連上，舊版腳本 | 確認全流量（預設路由在 `utun8`）、外網全斷、DNS 全斷；發現 DNS 網段衝突。當時腳本誤以為 VPN 未連而空等，被 Ctrl+C 中斷 |
| `20261213-110733` | 全流量 → 套用分流 | **分流成功**：外網、DNS、HTTPS 全 PASS，對外 IP 為家裡的；公司 DNS 經 VPN 有回應（隧道正常）；60 秒內路由未被改回。ping `192.168.10.69` 在兩階段都失敗 |
| `20261213-111734` | 先執行 `on` 再跑診斷 | 分流狀態下全 PASS；`192.168.10.69` 的 ping 與 `3389` 都失敗。腳本當時沒認出 VPN 已連線又開始等待，被中斷（之後已修正） |

`192.168.10.69` 失敗的解讀：

- 它是 Mac，沒有 `3389`（Windows 遠端桌面）。
- ping 很可能被 macOS 防火牆的隱形模式擋掉。
- **TeamViewer 區域網路連線（TCP `5938`）從未測過**，這是唯一還沒驗證的功能。驗證方式：連上 VPN 後**不要**先執行 `on`，執行 `sudo TARGETS="192.168.10.69:5938" ./vpn-diagnose.sh auto`，比較 vpn-full 與 split-on 兩個階段。

## 7. 已知限制與注意事項

- 每次連 VPN 都要重新套用（斷線後 FortiClient 會清掉 `utun` 和相關路由）。
- 需要 root 權限才能改路由。
- 公司 DNS 的 IP 寫死在 FortiClient 設定中，與家裡網段衝突；換到其他網段的網路環境就不會有衝突。
- `10.0.0.0/8`、`172.16.0.0/12` 範圍很廣，若本機其他服務（Docker、其他 VPN、Tailscale 等）用到這些網段會被導進公司 VPN。目前已確認不影響家裡的 k3s 與 NAS（都在 `192.168.0.x`）。
- 沒處理 IPv6：家裡只有 ULA（`fd5f:...`），沒有 IPv6 預設路由，目前沒影響。
- Network Extension 型 VPN 有可能在網路變動（換 Wi-Fi、休眠喚醒）時重新套用自己的路由，需要偵測後自動重套。
- **公司政策**：公司封鎖 TeamViewer 等於在管控經由公司的流量；分流後一般流量不經過公司，那些管控不會套用到這些流量上，須確認符合公司資安規範。

## 8. App 需求（使用者提出）

- 調整設定值：內網網段、要不要固定 VPN DNS、測試目標等
- 開關：一鍵啟用／停用分流
- 簡單查看是否正常運作：路由狀態、外網、內網、DNS

可以考慮的延伸功能（尚未和使用者確認）：

- 偵測到 FortiClient 連線時自動套用分流（取代手動 `on` 與 `watch`）
- Menu bar 常駐圖示，顯示目前狀態
- 一鍵產生診斷 log

## 9. 待討論

1. **語言／形式**：例如 Swift + SwiftUI 的 menu bar App（原生）、SwiftBar/xbar 外掛包現有腳本（最快）、Tauri/Electron、Python（rumps）、Hammerspoon。
2. **取得 root 權限的方式**：
   - Swift 原生：特權 helper（`SMAppService` + XPC）
   - 簡易：`/etc/sudoers.d/` 只允許免密碼執行特定腳本
   - 每次跳管理員密碼：`osascript ... with administrator privileges`
3. 要沿用現有 shell 腳本（App 只當外殼），還是把邏輯改寫進 App。
4. 設定要存在哪裡（App 設定、設定檔），以及要不要支援多組 VPN 設定。
5. 是否需要簽章或公證（只給自己用的話可以不用）。

## 10. 目前狀態（2026-12-13 交接時）

- VPN 已斷線，這台 Mac 的路由、DNS 都已回到原狀。
- 殘留 `/tmp/forticlient-split-tunnel/state.env`（root 擁有，無害，重開機會清掉）。也可以手動刪除：`sudo rm -rf /tmp/forticlient-split-tunnel`。
- 腳本原本放在 `~/developer/config/k3s/scripts/`，已搬到本專案的 `scripts/`；k3s repo 已還原。
