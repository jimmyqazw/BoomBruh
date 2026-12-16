# gaps_M4.md — M4 封存：完整玩法模式套件（FFA / 團隊 / 合作）

- 封存日期：2026-12-16，由 `T-499`（M-GATE）通過後封存，共 9 筆任務。
- 逐任務紀錄見 `docs/devlog/2026-12-16_T-401.md` … `2026-12-16_T-499.md`。

## M4 分析與原子任務（封存）：完整玩法模式套件（FFA / 團隊 / 合作）
- **拆解分析**：規則引擎底座 `T-401` 只需要 `T-207`，可與 M3 並行。之後五大玩法模組各自封裝在獨立 `scripts/modes/` 檔案中並行開發，其中 `T-405` 另需冰球／足球場的球門（`T-305`），`T-406` 另需 AI 兵種與波次出生點。最後交由 `T-407` 串成完整播放清單與獎牌結算。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-401 | 建立可插拔 `GameModeRule` 規則引擎與隊伍管理系統 | DONE | R3 | T-207 | `scripts/systems/match_director.gd`, `scripts/systems/team_manager.gd`, `scripts/resources/game_mode_rule.gd`, `config/game_mode_rule.tres`, `scripts/modes/mode_base.gd`, `scripts/components/health_comp.gd`, `tests/test_m4_director.*`, `tests/m4_sandbox.*` | dada/Claude / 2026-12-16 20:40:00+08:00 | 統一管理倒數、開局、得分、回合切換、隊伍友傷開關與資源完全重置 |
| T-402 | 實作混戰與團隊死鬥／淘汰賽模式（Deathmatch & Elimination） | DONE | R2 | T-401 | `scripts/modes/mode_deathmatch.gd`, `config/modes/deathmatch*.tres`, `config/modes/elimination*.tres`, `tests/test_m4_deathmatch.*` | dada/Claude / 2026-12-16 20:50:00+08:00 | 支援擊殺積分制與固定命數淘汰制，正確判定單人或團隊勝出 |
| T-403 | 實作搶旗（CTF）與佔物生存（Keep Away）模式 | DONE | R3 | T-401 | `scripts/modes/mode_ctf.gd`, `scenes/items/game_flag.tscn`, `scripts/modes/mode_keep_away.gd`, `scripts/items/game_flag.gd`, `config/modes/ctf.tres`, `config/modes/keep_away.tres`, `tests/test_m4_flags.*` | dada/Claude / 2026-12-16 21:00:00+08:00 | 旗幟可舉起/掉落/超時歸位/達陣得分，持旗者掉落場外安全重置不遺失 |
| T-404 | 實作山丘之王（King of the Hill）與流星雨（Meteor Shower） | DONE | R2 | T-401 | `scripts/modes/mode_koth.gd`, `scripts/modes/mode_meteor.gd`, `config/modes/koth.tres`, `config/modes/meteor.tres`, `tests/test_m4_koth_meteor.*` | dada/Claude / 2026-12-16 21:05:00+08:00 | 佔領圈支援單人計分與多隊爭奪凍結；流星雨具地面預警圈與密集天降炸彈 |
| T-405 | 實作炸彈足球與冰球模式（Football & Hockey） | DONE | R3 | T-305, T-401 | `scripts/modes/mode_ball_sports.gd`, `scenes/items/sport_ball.tscn`, `scenes/items/sport_puck.tscn`, `config/modes/football.tres`, `config/modes/hockey.tres`, `tests/test_m4_ball_sports.*` | dada/Claude / 2026-12-16 21:10:00+08:00 | 球體/冰球具專屬彈性與阻尼，進球觸發慶祝爆炸並重置中場開球 |
| T-406 | 實作合作闖關模式：Onslaught 波次生存與 Runaround 防禦 | DONE | R3 | T-302, T-303, T-307, T-401 | `scripts/modes/mode_coop_waves.gd`, `config/waves/`, `scripts/modes/mode_base.gd`, `scripts/systems/match_director.gd`, `scripts/resources/game_mode_rule.gd`, `tests/test_m4_coop.*`, `tests/m4_sandbox.*` | dada/Claude / 2026-12-16 21:30:00+08:00 | 支援 Rookie/Pro/Uber 波次難度、多兵種混合生成與漏怪扣分／全滅判定 |
| T-407 | 實作播放清單輪播、星等評分與趣味獎項計算器 | DONE | R2 | T-402, T-403, T-404, T-405, T-406 | `scripts/systems/playlist_manager.gd`, `scripts/systems/award_calc.gd`, `config/playlists/`, `scripts/systems/team_manager.gd`, `scripts/systems/match_director.gd`, `tests/test_m4_playlist.*` | dada/Claude / 2026-12-16 21:45:00+08:00 | 連續切換不同模式無殘留；結算產出 MVP、最多擊殺、最常自爆等獎項 |
| T-498 | **M4 原版對照與調整**：模式規則與對局節奏 | DONE | R2 | T-398, T-407 | `tools/parity/`, `tests/parity/`, `config/game_mode_rule.tres`, `config/waves/`, `config/modes/`, `config/playlists/`, `scripts/modes/`, `scripts/systems/match_director.gd`, `scripts/systems/team_manager.gd`, `scripts/systems/playlist_manager.gd`, `scripts/systems/award_calc.gd`, `scenes/main_graybox.tscn`, `tests/test_m4_*`, `scripts/ai/ai_perception.gd` | dada/Claude / 2026-12-16 22:00:00+08:00 | 依 `docs/parity/PLAN.md` §8 核對全部模式的得分、重生、時限與波次預設值，比較一局時間與死亡頻率，並重跑舊項目。FAIL 修正或依 `docs/parity/PLAN.md` §4 記入 `waived`，新手感參數加進調整室，不等 PO 確認 |
| T-499 | **M4 里程碑深度審查**：全模式連播壓測與封存 | DONE | M-GATE | T-498 | `tests/test_m4_gate.*`, `docs/archive/gaps_M4.md` | dada/Claude / 2026-12-16 22:15:00+08:00 | 自動輪播全部模式一輪，記憶體與節點樹回穩零殘留並通過 `spec_lint.py`，封存 M4 `DONE` |
