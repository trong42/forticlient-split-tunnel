# FortiClient VPN 分流：做法說明

這份文件說明分流怎麼做，不含任何一台電腦的真實位址。本機實測環境寫在 `docs/handoff.md`，那份檔不進公開 repo。

## 1. 目標

連上 FortiClient VPN 後：

- 公司內網流量走 VPN
- 其餘一般上網流量走這台 Mac 自己的網路

公司 VPN 是全流量（full tunnel），而且公司端可能不提供對外上網。公司端沒有開分流時，只能在本機改路由。

## 2. FortiClient 的路由

- App Store 版使用 Network Extension。
- 連上後建立 `utunX`。編號會變，程式不可寫死。
- 全流量常見兩種寫法，兩種都要處理：
  - 主要預設路由直接改到 `utunX`，沒有 gateway IP。原本的本機預設路由會降成 scoped 路由。
  - `0/1` 加上 `128.0/1`。
- VPN 可能推送 DNS，並綁在 `utunX`。

## 3. DNS 網段衝突

公司 DNS 的位址若落在本機網段內，預設路由回到本機之後，查詢會走本機直連路由，送到本機網段上的同號設備。解法是對每個綁在 VPN 介面的 DNS 加上 host route，讓它繼續走 VPN。副作用是分流期間，本機網段上的同號設備連不到。

DNS 位址在執行時從 `scutil --dns` 讀取，不寫進程式。

## 4. 分流做法

`scripts/forticlient-split-tunnel.sh` 需要 root。公開版的 `INTERNAL_CIDRS` 是空的，要帶 `--config`，或先在腳本裡填網段。

1. 偵測本機實體網路介面與閘道。
2. 偵測 VPN 介面，不寫死 `utun` 編號。
3. 移除全流量路由（`0/1`、`128.0/1`，或主要預設路由在 `utun*`）。
4. 把預設路由加回本機閘道。
5. 每個內網網段：`route add -net <CIDR> -interface <utunX>`。
6. 需要時，把 VPN DNS 的 host route 加到 VPN 介面。

`off` 會刪掉加上的路由。VPN 還連著時，依記錄把全流量路由加回去。

## 5. App

選單列 App 第一次打開時，內網網段是空白，會跳出導引。至少填一個網段後才能啟用分流。測試目標可以留空。

全部設定可以匯出、匯入，也可以還原預設值。還原後內網網段和測試目標是空白。

## 6. 診斷

`scripts/vpn-diagnose.sh` 可以離線執行，結果寫進 `logs/`。`logs/` 含真實 IP，不要 commit。

內網測試目標用環境變數傳入，例如 `TARGETS="10.1.2.3:443"`。腳本本身沒有預設的測試主機。
