# AGENTS.md

開始任何工作前，先讀 `docs/handoff.md`：裡面有使用者的實測環境、問題成因、現有腳本的行為、測試紀錄，以及下一步要討論的事項。

- 使用者偏好繁體中文溝通。
- 下一步是把 `scripts/` 的功能做成 Mac App；語言與架構**尚未決定**，先和使用者討論 `docs/handoff.md` 第 9 節的問題，再動手實作。
- `logs/` 含真實內網 IP 與 DNS，不要 commit 到公開 repo。
- 改路由需要 root；VPN 連線期間這台 Mac 可能無法連外，使用者也無法讓 agent 即時檢查，所以任何測試流程都要能離線執行並留下 log。
