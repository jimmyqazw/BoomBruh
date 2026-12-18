# gaps_M6.md — M6 封存：視聽打擊感、鏡頭語言與史詩慢動作

- 封存日期：2026-12-17，由 `T-699`（M-GATE）通過後封存，共 7 筆任務。
- 逐任務紀錄見 `docs/devlog/2026-12-17_T-601.md` … `2026-12-17_T-699.md`。

## M6 分析與原子任務（封存）：視聽打擊感、鏡頭語言與史詩慢動作
- **拆解分析**：鏡頭／慢動作（`T-601` → `T-602`）、粒子與拖尾特效（`T-603`）、音效與配樂（`T-604` → `T-605`）三條軌道只監聽 `T-207` 定義的 `EventBus` 事件，可 3 位 Agent 並行，也可與 M3–M5 並行。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-601 | 實作動態群組鏡頭（Dynamic Group Camera） | DONE | R2 | T-207 | `scripts/systems/group_camera.gd`, `tests/test_m6_camera.*` | dada/Claude / 2026-12-17 02:06:08+08:00 | 自動框住所有存活玩家平滑推拉縮放，單人存活或全員死亡時不發生除以零或飛出邊界 |
| T-602 | 實作 Hitstop 頓幀、距離衰減震動與史詩慢動作系統 | DONE | R3 | T-601 | `scripts/systems/juice_director.gd`, `scripts/systems/group_camera.gd`, `tests/test_m6_juice*` | dada/Claude / 2026-12-17 02:09:22+08:00 | 支援一般頓幀、Epic Mode 全程慢動作與終結慢動作；切場時強制還原 `Engine.time_scale = 1.0` |
| T-603 | 實作 `Trail3D` 拖尾與全套卡通特效池（爆炸/碎冰/火花/受擊閃白） | DONE | R2 | T-207 | `scenes/vfx/`, `scripts/systems/vfx_pool.gd`, `tests/test_m6_vfx*` | dada/Claude / 2026-12-17 02:25:41+08:00 | 炸彈與重拳帶 `Trail3D` 尾跡，特效採物件池複用並嚴格限制粒子上限以保 iPhone XR/XS 平均 50fps |
| T-604 | 建立音效管理器（SFX Pool、隨機音高、物理撞擊與角色語音） | DONE | R2 | T-207 | `scripts/systems/audio_manager.gd`, `assets/audio/sfx/`, `tools/audio/`, `tests/test_m6_audio.*` | dada/Claude / 2026-12-17 03:32:59+08:00 | 監聽 `EventBus` 播放爆炸/出拳/碎冰/拾取/倒數音效，並設同幀併發上限防破音 |
| T-605 | 建立動態 BGM 切換與播報員語音提示系統 | DONE | R1 | T-604 | `scripts/systems/music_manager.gd`, `assets/audio/bgm/`, `assets/audio/voice/`, `tools/audio/`, `tests/test_m6_music.*` | dada/Claude / 2026-12-17 03:39:07+08:00 | 選單、對戰、最後 15 秒緊張期與結算平順淡入淡出切換配樂 |
| T-698 | **M6 原版對照與調整**：鏡頭、特效、音效與打擊感 | DONE | R2 | T-298, T-602, T-603, T-605 | `tools/parity/`, `tests/parity/`, `config/feel_config.tres`, `scripts/systems/group_camera.gd`, `scripts/systems/juice_director.gd`, `scripts/systems/vfx_pool.gd`, `scripts/systems/audio_manager.gd`, `scripts/systems/music_manager.gd`, `scenes/vfx/`, `assets/audio/`, `scenes/main_graybox.tscn`, `tests/test_m6_camera.*`, `tests/test_m6_audio.*`, `tests/test_m6_music.*` | dada/Claude / 2026-12-17 03:47:05+08:00 | 依 `docs/parity/PLAN.md` §10 比較鏡頭取景、震動、慢動作、爆炸特效時間與音效同步，確認特效未改變物理結果。FAIL 修正或依 `docs/parity/PLAN.md` §4 記入 `waived`，新手感參數加進調整室，不等 PO 確認 |
| T-699 | **M6 里程碑深度審查**：極限視聽負載壓測與封存 | DONE | M-GATE | T-698 | `tests/test_m6_gate*`, `docs/archive/gaps_M6.md` | dada/Claude / 2026-12-17 03:51:27+08:00 | 滿場爆炸+慢動作+粒子+音效同時觸發通過 `perf_audit.gd` 與 `input_latency_audit.gd`，封存 M6 `DONE` |
