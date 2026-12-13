# forticlient-split-tunnel

在 macOS 上讓 FortiClient VPN 只承載公司內網流量，一般上網仍走本機網路。

目前是兩支 shell 腳本，下一步要做成 Mac App（語言與架構待討論）。完整背景、實測環境、測試紀錄與待決事項見 [`docs/handoff.md`](docs/handoff.md)。

## 目錄

| 路徑 | 內容 |
|------|------|
| `scripts/forticlient-split-tunnel.sh` | 分流開關：`on` / `off` / `status` / `watch` |
| `scripts/vpn-diagnose.sh` | 離線診斷：收集設定並測試，結果寫進 `logs/` |
| `logs/vpn-diag/` | 2026-12-13 的三次實測 log（含 IP，勿公開） |
| `docs/handoff.md` | 交接文件 |

## 快速使用

```bash
cd scripts

# 連上 FortiClient 後
sudo ./forticlient-split-tunnel.sh on

# 還原（或直接斷開 FortiClient）
sudo ./forticlient-split-tunnel.sh off

# 診斷（VPN 連線前或連線後執行皆可）
sudo TARGETS="192.168.10.69:5938" ./vpn-diagnose.sh auto
```

第一次使用前，先確認 `forticlient-split-tunnel.sh` 開頭的 `INTERNAL_CIDRS` 是否符合公司網段。
