# AGENTS.md

開始任何工作前，先讀本機的 `docs/handoff.md`。沒有這份檔時，改讀 `docs/handoff.example.md`。

- 使用者偏好繁體中文溝通。
- `docs/handoff.md`、`local/`、`logs/` 含真實內網 IP 與 DNS，不要 commit 到公開 repo。
- 改路由需要 root；VPN 連線期間這台 Mac 可能無法連外，使用者也無法讓 agent 即時檢查，所以任何測試流程都要能離線執行並留下 log。
