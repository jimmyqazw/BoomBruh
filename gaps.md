# gaps.md — 全專案里程碑拆解與多 Agent 原子任務看板

Archived DONE: T-001, T-002, T-003, T-004, T-005, T-006, T-007, T-008, T-009, T-010, T-011, T-099, T-100, T-101, T-102, T-103, T-104, T-105, T-106, T-107, T-199

## 遠端協作與階段封存

- 每個里程碑或功能從最新 `main` 開一個分支（如 `M1`），可連續完成多個任務，全部完成後在 GitHub 合併。任務鎖以該分支遠端版本的本檔為準。
- Agent 直接在開發分支更新本檔。認領者填 `人名/AgentID / 時間`，例如 `dada/Codex / 2026-12-15 15:00:00+08:00`。多人共用分支時，認領須先推送才可開工。
- **四種狀態**為 `TODO`（可領取）、`IN_PROGRESS`（已鎖定）、`DONE`（審查通過）及 `BLOCKED`（真正卡關，或 M9 等待 PO 指令）。等待提交、合併或 PO 看手感都不標 `BLOCKED`。完整流程見 `AGENTS.md` §4。
- **原版對照**：M2–M9 各有一個「原版對照與調整」任務，排在 `M-GATE` 之前，做法見 `docs/parity/PLAN.md` §4。
- **手感不等 PO**：數值預設依 BombSquad。PO 隨時可在手感調整室儲存微調，Agent 依 `config/po_feel.json` 繼續開發，規則見 `docs/parity/PLAN.md` §12。
- **里程碑可並行**：`Depends On` 只列實際需要的成果，不代表里程碑順序。依賴任務在自己的分支上顯示 `DONE`（含已由 `main` 併入者）即可開工。M2–M7 的 `M-GATE` 只擋自己的里程碑與 M8。
- **跨分支共用檔案**：`tools/parity/`、`tests/parity/` 與 `scenes/main_graybox.tscn` 只由對照任務（`T-298`、`T-398`…`T-798`）修改，全專案同時只能有一個對照任務進行中，前一個合併回 `main` 後才認領下一個。功能任務用獨立場景驗收，由對照任務接進主場景。
- 完成 `M-GATE` 或 `DONE` 超過 15 筆時，由 Agent 在開發分支將該階段已完成的列封存至 `docs/archive/gaps_M{n}.md`，並同步更新 `Archived DONE`。

---

## M0 分析與原子任務：三大自動化審查工具、BombSquad 情報蒐集與地基骨架
- 已於 2026-12-15 通過 `T-099`，12 筆任務全數封存至 `docs/archive/gaps_M0.md`。

---

## M1 分析與原子任務：核心物理與灰盒戰鬥閉環
- 已於 2026-12-16 通過 `T-199`，9 筆任務全數封存至 `docs/archive/gaps_M1.md`。
- 原版對照與調整於 M2 開頭回補，見 `T-200`、`T-200a`、`T-200b`。

---

## M2 分析與原子任務：全炸彈、道具箱與狀態系統
- **拆解分析**：先完成 M1 的原版對照回補（`T-200` → `T-200a` → `T-200b`），再建立統一的狀態管理元件（`T-201`），之後 4 種特殊炸彈（`T-202`、`T-203`、`T-204`）檔案完全獨立，可由 3 位 Agent 並行實作，最後匯入道具箱生成與連鎖壓測。`T-207` 抽出各系統共用的介面，是 `T-301`、`T-401`、`T-601`、`T-603`、`T-604`、`T-701` 的共同前置，請優先完成。

| ID     | 任務名稱                                  | 狀態   | 審查     | Depends On                 | Lock Scope                                                                                                                                                                                                                                                                                                                                              | 認領者 / 時間                                | 驗收條件（DoD）                                                                                                                                                                                                                                                                                                                                                           |
| :----- | :------------------------------------ | :--- | :----- | :------------------------- | :------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | :-------------------------------------- | :------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| T-200  | 建立原版對照工具並量測 M1 基準值                    | DONE | R2     | T-199                      | `tools/parity/`, `tests/parity/`, `docs/parity/`                                                                                                                                                                                                                                                                                                        | dada/Claude / 2026-12-16 03:01:21+08:00 | 核對原版站立高度，`docs/parity/PLAN.md` §5 全部項目有原版實測值與專案現值，`compare.py` 能列出差距                                                                                                                                                                                                                                                                                                |
| T-200a | 整理手感參數並建立 PO 手感調整室                    | DONE | R2     | T-200                      | `tests/parity/`, `config/`, `scripts/resources/`, `scripts/components/`, `scripts/weapons/bomb_base.gd`, `tests/`                                                                                                                                                                                                                                       | dada/Claude / 2026-12-16 04:10:57+08:00 | `docs/parity/PLAN.md` §12.2 的測試站、三組切換、滑桿、還原、候選與盲測可用，每個滑桿都真的影響遊戲，整理前後對照結果不變                                                                                                                                                                                                                                                                                          |
| T-200b | 依對照結果修正 M1 大小、重力、爆炸、出拳與投擲             | DONE | R3     | T-200a                     | `project.godot`, `config/`, `scripts/resources/`, `scripts/components/`, `scripts/weapons/bomb_base.gd`, `scripts/systems/graybox_loop.gd`, `scenes/`, `tests/`, `docs/`                                                                                                                                                                                | dada/Claude / 2026-12-16 04:33:54+08:00 | `docs/parity/PLAN.md` §5 的 0–15 已實作，未達標的 8 項移交 `T-298`，幀耗時移交 `T-299` 重測。極端壓測與延遲審查通過。手感採原版近似值，PO 可隨時微調                                                                                                                                                                                                                                                               |
| T-201  | 建立擴充式狀態效果與增益元件（Status & Buff Manager） | DONE | R3     | T-200b                     | `scripts/components/status_comp.gd`, `scripts/resources/powerup_resource.gd`, `scripts/components/health_comp.gd`, `scripts/components/punch_comp.gd`, `scripts/components/carry_comp.gd`, `scripts/components/movement_comp.gd`, `config/powerups/`, `config/powerup_resource.tres`, `scenes/characters/player_graybox.tscn`, `tests/test_m2_status.*` | dada/Claude / 2026-12-16 04:38:50+08:00 | 支援冰凍、護盾吸收、拳套強化、三連彈上限、詛咒倒數與醫療解除                                                                                                                                                                                                                                                                                                                                      |
| T-202  | 實作冰凍彈（Ice Bomb）與結冰碎裂高擊飛機制             | DONE | R3     | T-201                      | `scripts/weapons/bomb_ice.gd`, `scenes/weapons/bomb_ice.tscn`, `config/weapons/ice_bomb.tres`, `config/powerups/ice_bombs.tres`, `scripts/components/ragdoll_comp.gd`, `scripts/components/health_comp.gd`, `tests/test_m2_bombs.*`                                                                                                                     | dada/Claude / 2026-12-16 04:43:30+08:00 | 爆炸凍結範圍目標，結冰期間受重擊或爆炸觸發碎裂高傷害與飛散                                                                                                                                                                                                                                                                                                                                       |
| T-203  | 實作黏性彈（Sticky Bomb）表面與角色附著邏輯           | DONE | R3     | T-200b                     | `scripts/weapons/bomb_sticky.gd`, `scenes/weapons/bomb_sticky.tscn`, `config/weapons/sticky_bomb.tres`, `config/powerups/sticky_bombs.tres`, `tests/test_m2_bombs.*`                                                                                                                                                                                    | dada/Claude / 2026-12-16 04:43:30+08:00 | 接觸地形或敵人立即穩固附著隨目標移動，目標銷毀時安全脫離不報錯                                                                                                                                                                                                                                                                                                                                     |
| T-204  | 實作觸發彈（Impact Bomb）與地雷（Land Mine）      | DONE | R3     | T-200b                     | `scripts/weapons/bomb_impact.gd`, `scripts/weapons/bomb_mine.gd`, `scenes/weapons/bomb_impact.tscn`, `scenes/weapons/bomb_mine.tscn`, `config/weapons/impact_bomb.tres`, `config/weapons/land_mine.tres`, `config/powerups/impact_bombs.tres`, `config/powerups/land_mines.tres`, `scripts/components/punch_comp.gd`, `tests/test_m2_bombs.*`           | dada/Claude / 2026-12-16 04:43:30+08:00 | 觸發彈落地/撞擊即爆；地雷落地啟動延遲後進入感應狀態，可被連鎖引爆                                                                                                                                                                                                                                                                                                                                   |
| T-205  | 實作道具箱生成器、彈跳落地與拾取/過期消失邏輯               | DONE | R2     | T-201, T-202, T-203, T-204 | `scripts/systems/powerup_spawner.gd`, `scenes/items/powerup_box.tscn`, `scripts/items/powerup_box.gd`, `scenes/main_graybox.tscn`, `scripts/systems/graybox_loop.gd`, `tests/test_m2_powerups.*`                                                                                                                                                        | dada/Claude / 2026-12-16 04:46:16+08:00 | 依權重掉落全部經典道具箱，落地具彈性物理，超時閃爍消失且零孤兒節點                                                                                                                                                                                                                                                                                                                                   |
| T-206  | 實作連鎖爆炸引信加速與多狀態疊加邊界整合                  | DONE | R3     | T-205                      | `scripts/weapons/bomb_base.gd`, `scripts/weapons/bomb_impact.gd`, `scripts/weapons/bomb_mine.gd`, `scripts/components/status_comp.gd`, `tests/test_m2_combos.*`                                                                                                                                                                                         | dada/Claude / 2026-12-16 04:49:12+08:00 | 驗證地雷連鎖、護盾抗冰凍、詛咒倒數中撿醫療包解除等極端組合零崩潰                                                                                                                                                                                                                                                                                                                                    |
| T-207  | 抽出跨里程碑共用介面：角色控制來源、可抓取物與 `EventBus` 事件 | DONE | R3     | T-206                      | `scripts/autoload/event_bus.gd`, `scripts/components/`, `scripts/weapons/`, `scripts/systems/graybox_loop.gd`, `tests/`                                                                                                                                                                                                                                 | dada/Claude / 2026-12-16 15:25:00+08:00 | (1) 移動、出拳、抓取元件改讀可替換的控制來源，支援 8 個席位，鍵盤、AI、手把與觸控共用同一介面；(2) 抓取支援任意登記為可抓取的物件，供旗幟使用；(3) `EventBus` 補齊受擊來源、武器種類、角色生成與死亡、出拳、跳躍、落地、投擲、冰凍與碎裂、得分、回合開始與剩餘時間事件。現有手感與對照結果不變，舊測試與延遲審查全過                                                                                                                                                                                            |
| T-298  | **M2 原版對照與調整**：炸彈、道具、狀態               | DONE | R2     | T-206                      | `tools/parity/`, `tests/parity/`, `config/weapons/`, `config/powerups/`, `config/character_config.tres`, `config/feel_config.tres`, `config/weapon_resource.tres`, `config/powerup_resource.tres`, `scripts/weapons/`, `scripts/components/`, `scripts/systems/powerup_spawner.gd`, `project.godot`, `tests/`                                           | dada/Claude / 2026-12-16 16:49:17+08:00 | 依 `docs/parity/PLAN.md` §6 完成第三輪對照，前兩輪見 `docs/devlog/2026-12-16_T-298.md`，不等 PO。(1) **必修**：地雷近距離炸飛過高過遠（貼身最高點原版 2.6 m，專案 22.5 m），可單獨限制地雷的擊飛速度；(2) 跑步補上原版的兩段起步（先以走路加速度起步，再緩慢加速）與獨立的急轉減速，目標為 180° 反向多衝 2.97 m、90° 轉向多衝 2.56 m、落地恢復 0.08 s。保留 `config/po_feel.json` 的值；(3) 其餘炸飛距離與高度、倒地時間、往後輕拋、爆炸邊緣、冰凍彈貼身傷害再試一輪，仍不過就記入 `waived`；(4) 重跑 M1、M2 全部項目，沒有未說明的 FAIL 即可 `DONE` |
| T-299  | **M2 里程碑深度審查**：全道具混戰壓測與封存             | TODO | M-GATE | T-207, T-298               | `tests/test_m2_gate.*`, `docs/archive/gaps_M2.md`                                                                                                                                                                                                                                                                                                       | -                                       | 100 顆混合炸彈與道具箱同爆零崩潰、通過效能與衝突檢查，並在螢幕亮著時重測幀耗時（平均 <= 4.5 ms），封存 M2 `DONE` 任務                                                                                                                                                                                                                                                                                             |

---

## M3 分析與原子任務：AI 兵種系統與多樣化經典競技場
- **拆解分析**：分為「AI 軌（`T-301` → `T-302` / `T-303` 並行）」與「地圖軌（`T-304` / `T-305` / `T-306` 三張並行 → `T-307`）」。地圖軌只需要已定案的角色尺寸與移動手感，不必等 AI 軌或 M2 審查。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-301 | 建立 AI 尋路核心、懸崖安全邊界偵測與投擲提前量計算 | TODO | R3 | T-207 | `scripts/ai/ai_brain.gd`, `scripts/ai/ai_perception.gd` | - | AI 自動避開懸崖邊緣、辨識腳邊炸彈閃避、並具可調難度與反應延遲 |
| T-302 | 實作 AI 兵種第一批：拳擊手、標準炸彈兵、衝鋒兵 | TODO | R2 | T-301 | `scripts/ai/bots_tier1.gd`, `config/bots/tier1_*.tres` | - | 三種兵種具明顯差異行為（近戰追擊、保持距離丟彈、加速衝撞出拳） |
| T-303 | 實作 AI 兵種第二批：黏性彈、觸發彈、自爆兵、重裝兵 | TODO | R2 | T-301 | `scripts/ai/bots_tier2.gd`, `config/bots/tier2_*.tres` | - | 涵蓋黏彈騷擾、快拋觸發彈、貼身自爆與高血量慢速重拳手 |
| T-304 | 建立經典地圖組 A：Doom Shroom 圓盤與 Bridgit 窄橋 | TODO | R1 | T-200b | `scenes/arenas/arena_shroom.tscn`, `scenes/arenas/arena_bridgit.tscn` | - | 比例正確、出生點與道具點標記完成、窄橋具明確兩側掉落區 |
| T-305 | 建立經典地圖組 B：Hockey 滑溜冰場與 Football 球場 | TODO | R2 | T-200b | `scenes/arenas/arena_hockey.tscn`, `scenes/arenas/arena_football.tscn` | - | 冰場具低摩擦力物理材質；足球／冰球場含左右球門 `Area3D` 進球判定 |
| T-306 | 建立經典地圖組 C：Crag Castle 多層高台與 Rampage 擂台 | TODO | R1 | T-200b | `scenes/arenas/arena_crag.tscn`, `scenes/arenas/arena_rampage.tscn` | - | 多層高低差斜坡可順暢行走與跳躍，AI 導航網格無斷層 |
| T-307 | 建立競技場登錄表與動態安全出生點管理器 | TODO | R2 | T-304, T-305, T-306 | `scripts/systems/arena_registry.gd` | - | 支援動態切換 6 張地圖並安全分配隊伍／混戰／道具／波次出生座標 |
| T-398 | **M3 原版對照與調整**：AI 行為與場地尺寸 | TODO | R2 | T-298, T-302, T-303, T-307 | `tools/parity/`, `tests/parity/`, `config/bots/`, `scripts/ai/`, `scenes/arenas/`, `scripts/systems/arena_registry.gd`, `scenes/main_graybox.tscn` | - | 依 `docs/parity/PLAN.md` §7 比較七種兵種的攻擊頻率、命中率與擊殺時間，以及六張地圖的可站範圍、通道寬度、高低差與出生點，並重跑舊項目。FAIL 修正或依 `docs/parity/PLAN.md` §4 記入 `waived`，新手感參數加進調整室，不等 PO 確認 |
| T-399 | **M3 里程碑深度審查**：8 AI 全地圖效能壓測與封存 | TODO | M-GATE | T-398 | `tests/test_m3_gate.*`, `docs/archive/gaps_M3.md` | - | 6 張地圖各跑 8 AI 混戰不卡死、通過 `perf_audit.gd`（M1 等效幀耗時預算）與 `spec_lint.py`，封存 M3 `DONE` |

---

## M4 分析與原子任務：完整玩法模式套件（FFA / 團隊 / 合作）
- **拆解分析**：規則引擎底座 `T-401` 只需要 `T-207`，可與 M3 並行。之後五大玩法模組各自封裝在獨立 `scripts/modes/` 檔案中並行開發，其中 `T-405` 另需冰球／足球場的球門（`T-305`），`T-406` 另需 AI 兵種與波次出生點。最後交由 `T-407` 串成完整播放清單與獎牌結算。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-401 | 建立可插拔 `GameModeRule` 規則引擎與隊伍管理系統 | TODO | R3 | T-207 | `scripts/systems/match_director.gd`, `scripts/systems/team_manager.gd`, `scripts/resources/game_mode_rule.gd`, `config/game_mode_rule.tres` | - | 統一管理倒數、開局、得分、回合切換、隊伍友傷開關與資源完全重置 |
| T-402 | 實作混戰與團隊死鬥／淘汰賽模式（Deathmatch & Elimination） | TODO | R2 | T-401 | `scripts/modes/mode_deathmatch.gd` | - | 支援擊殺積分制與固定命數淘汰制，正確判定單人或團隊勝出 |
| T-403 | 實作搶旗（CTF）與佔物生存（Keep Away）模式 | TODO | R3 | T-401 | `scripts/modes/mode_ctf.gd`, `scenes/items/game_flag.tscn` | - | 旗幟可舉起/掉落/超時歸位/達陣得分，持旗者掉落場外安全重置不遺失 |
| T-404 | 實作山丘之王（King of the Hill）與流星雨（Meteor Shower） | TODO | R2 | T-401 | `scripts/modes/mode_koth.gd`, `scripts/modes/mode_meteor.gd` | - | 佔領圈支援單人計分與多隊爭奪凍結；流星雨具地面預警圈與密集天降炸彈 |
| T-405 | 實作炸彈足球與冰球模式（Football & Hockey） | TODO | R3 | T-305, T-401 | `scripts/modes/mode_ball_sports.gd`, `scenes/items/sport_ball.tscn` | - | 球體/冰球具專屬彈性與阻尼，進球觸發慶祝爆炸並重置中場開球 |
| T-406 | 實作合作闖關模式：Onslaught 波次生存與 Runaround 防禦 | TODO | R3 | T-302, T-303, T-307, T-401 | `scripts/modes/mode_coop_waves.gd`, `config/waves/` | - | 支援 Rookie/Pro/Uber 波次難度、多兵種混合生成與漏怪扣分／全滅判定 |
| T-407 | 實作播放清單輪播、星等評分與趣味獎項計算器 | TODO | R2 | T-402, T-403, T-404, T-405, T-406 | `scripts/systems/playlist_manager.gd`, `scripts/systems/award_calc.gd` | - | 連續切換不同模式無殘留；結算產出 MVP、最多擊殺、最常自爆等獎項 |
| T-498 | **M4 原版對照與調整**：模式規則與對局節奏 | TODO | R2 | T-398, T-407 | `tools/parity/`, `tests/parity/`, `config/game_mode_rule.tres`, `config/waves/`, `scripts/modes/`, `scripts/systems/match_director.gd`, `scripts/systems/team_manager.gd`, `scripts/systems/playlist_manager.gd`, `scripts/systems/award_calc.gd`, `scenes/main_graybox.tscn` | - | 依 `docs/parity/PLAN.md` §8 核對全部模式的得分、重生、時限與波次預設值，比較一局時間與死亡頻率，並重跑舊項目。FAIL 修正或依 `docs/parity/PLAN.md` §4 記入 `waived`，新手感參數加進調整室，不等 PO 確認 |
| T-499 | **M4 里程碑深度審查**：全模式連播壓測與封存 | TODO | M-GATE | T-498 | `tests/test_m4_gate.*`, `docs/archive/gaps_M4.md` | - | 自動輪播全部模式一輪，記憶體與節點樹回穩零殘留並通過 `spec_lint.py`，封存 M4 `DONE` |

---

## M5 分析與原子任務：Blender MCP 3D 美術管線與多角色系統
- **拆解分析**：`T-501`–`T-503` 與 `T-505` 只需要已定案的尺寸，可與 M2–M4 並行。場地模型（`T-504`）須配合灰盒場地的形狀與碰撞。`T-506` 等場地尺寸定案（`T-398`）後才替換場景，避免換模後重做。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-501 | 建立 Blender MCP 程序化建模工具庫與 `.glb` 匯出檢核腳本 | TODO | R1 | T-200b | `tools/blender/kit_utils.py`, `docs/BLENDER_PIPELINE.md` | - | 自動清理燈光鏡頭、套用旋轉縮放、驗證 `-Y` 朝向與原點並輸出至 `assets/models/` |
| T-502 | 生成 6 款分件式 Low-Poly 布娃娃角色模型 `.glb` | TODO | R1 | T-501 | `assets/models/characters/` | - | 含標準戰士、重裝壯漢、海盜、法師、像素人、雪人等 6 款，單隻面數 <= 3,000 tris 且含獨立手腳分件 |
| T-503 | 生成全 5 種炸彈、道具箱與模式道具（旗幟/球/冰球）`.glb` | TODO | R1 | T-501 | `assets/models/weapons/`, `assets/models/items/` | - | 具高辨識度剪影與玩具塑膠／金屬材質，直徑比例符合 `ARCHITECTURE_CORE.md` |
| T-504 | 生成 6 張經典競技場風格化環境建築與裝飾 `.glb` | TODO | R1 | T-304, T-305, T-306, T-501 | `assets/models/arenas/` | - | 單張場地面數 <= 15,000 tris 以確保 iPhone XR/XS 平均 50fps 預算，靜態碰撞命名規範正確 |
| T-505 | 建立雙色角色自訂 Shader 與可熱抽換 `ThemeConfig` 系統 | TODO | R2 | T-502 | `assets/materials/`, `scripts/systems/theme_manager.gd`, `scripts/resources/theme_config.gd`, `config/theme_config.tres`, `config/themes/` | - | 支援即時更改角色主色/副色與 Rim Light，切換兩套測試主題零報錯 |
| T-506 | 全面替換灰盒模型為 `.glb` 資產並校準 Jolt 碰撞體 | TODO | R3 | T-398, T-503, T-504, T-505 | `scenes/characters/`, `scenes/weapons/`, `scenes/arenas/`, `scenes/items/powerup_box.tscn`, `scripts/components/ragdoll_comp.gd` | - | 全場景完成視覺升級，確認所有 `CollisionShape3D` 維持 `(1,1,1)` 等比無偏移。旗幟與球若已由 `T-403`／`T-405` 建立則一併替換（先擴張範圍），否則由該兩項任務直接套用 `T-503` 的模型 |
| T-598 | **M5 原版對照與調整**：模型比例與換模後手感 | TODO | R2 | T-506 | `tools/parity/`, `tests/parity/`, `assets/models/`, `scenes/characters/`, `scenes/weapons/`, `scenes/arenas/` | - | 依 `docs/parity/PLAN.md` §9 比較角色、炸彈、道具與場地的大小比例。重跑當時已有的全部動作項目，換模型前後相差 <= 2%。FAIL 修正或依 `docs/parity/PLAN.md` §4 記入 `waived`，新手感參數加進調整室，不等 PO 確認 |
| T-599 | **M5 里程碑深度審查**：3D 資產與 iPhone XR/XS 面數預算體檢及封存 | TODO | M-GATE | T-598 | `tests/test_m5_gate.*`, `docs/archive/gaps_M5.md` | - | 通過 `perf_audit.gd`（Draw Calls 與三角面數達標）、主題抽換解耦與 `spec_lint.py`，封存 M5 `DONE` |

---

## M6 分析與原子任務：視聽打擊感、鏡頭語言與史詩慢動作
- **拆解分析**：鏡頭／慢動作（`T-601` → `T-602`）、粒子與拖尾特效（`T-603`）、音效與配樂（`T-604` → `T-605`）三條軌道只監聽 `T-207` 定義的 `EventBus` 事件，可 3 位 Agent 並行，也可與 M3–M5 並行。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-601 | 實作動態群組鏡頭（Dynamic Group Camera） | TODO | R2 | T-207 | `scripts/systems/group_camera.gd` | - | 自動框住所有存活玩家平滑推拉縮放，單人存活或全員死亡時不發生除以零或飛出邊界 |
| T-602 | 實作 Hitstop 頓幀、距離衰減震動與史詩慢動作系統 | TODO | R3 | T-601 | `scripts/systems/juice_director.gd` | - | 支援一般頓幀、Epic Mode 全程慢動作與終結慢動作；切場時強制還原 `Engine.time_scale = 1.0` |
| T-603 | 實作 `Trail3D` 拖尾與全套卡通特效池（爆炸/碎冰/火花/受擊閃白） | TODO | R2 | T-207 | `scenes/vfx/`, `scripts/systems/vfx_pool.gd` | - | 炸彈與重拳帶 `Trail3D` 尾跡，特效採物件池複用並嚴格限制粒子上限以保 iPhone XR/XS 平均 50fps |
| T-604 | 建立音效管理器（SFX Pool、隨機音高、物理撞擊與角色語音） | TODO | R2 | T-207 | `scripts/systems/audio_manager.gd`, `assets/audio/sfx/` | - | 監聽 `EventBus` 播放爆炸/出拳/碎冰/拾取/倒數音效，並設同幀併發上限防破音 |
| T-605 | 建立動態 BGM 切換與播報員語音提示系統 | TODO | R1 | T-604 | `scripts/systems/music_manager.gd`, `assets/audio/bgm/` | - | 選單、對戰、最後 15 秒緊張期與結算平順淡入淡出切換配樂 |
| T-698 | **M6 原版對照與調整**：鏡頭、特效、音效與打擊感 | TODO | R2 | T-298, T-602, T-603, T-605 | `tools/parity/`, `tests/parity/`, `config/feel_config.tres`, `scripts/systems/group_camera.gd`, `scripts/systems/juice_director.gd`, `scripts/systems/vfx_pool.gd`, `scripts/systems/audio_manager.gd`, `scripts/systems/music_manager.gd`, `scenes/vfx/`, `assets/audio/`, `scenes/main_graybox.tscn` | - | 依 `docs/parity/PLAN.md` §10 比較鏡頭取景、震動、慢動作、爆炸特效時間與音效同步，確認特效未改變物理結果。FAIL 修正或依 `docs/parity/PLAN.md` §4 記入 `waived`，新手感參數加進調整室，不等 PO 確認 |
| T-699 | **M6 里程碑深度審查**：極限視聽負載壓測與封存 | TODO | M-GATE | T-698 | `tests/test_m6_gate.*`, `docs/archive/gaps_M6.md` | - | 滿場爆炸+慢動作+粒子+音效同時觸發通過 `perf_audit.gd` 與 `input_latency_audit.gd`，封存 M6 `DONE` |

---

## M7 分析與原子任務：完整 UI/UX、本地多人手把與存檔系統
- **拆解分析**：輸入（`T-701`）、存檔與配色（`T-702`）、局內 HUD（`T-704`）互不依賴。`T-702` 需要雙色 Shader（`T-505`），`T-704` 需要計分介面與旗幟（`T-401`、`T-403`），`T-703` 需要完整模式清單（`T-407`）。最後由 `T-705` 整合暫停、設定與結算頒獎台。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-701 | 實作低延遲多裝置輸入管理器（鍵盤 + 多手把熱插拔 + 觸控搖桿介面） | TODO | R3 | T-207 | `scripts/autoload/input_hub.gd`, `project.godot` | - | 支援鍵盤分區、多手把動態加入與行動端虛擬搖桿訊號統一分發，通過 `input_latency_audit.gd` |
| T-702 | 實作玩家設定檔、角色配色編輯器與 `user://` 本機存檔 | TODO | R2 | T-505 | `scripts/autoload/save_manager.gd`, `scenes/ui/profile_editor.tscn`, `project.godot` | - | 可新增多組玩家 Profile、選角改色並持久化儲存，損毀存檔檔自動回退預設值 |
| T-703 | 實作主選單、模式/清單選擇器、合作關卡與地圖預覽 UI | TODO | R1 | T-407, T-701, T-702 | `scenes/ui/main_menu.tscn`, `scenes/ui/mode_select.tscn`, `project.godot` | - | 全鍵盤／手把與觸控／滑鼠皆可流暢操作，清楚選擇合作、團隊、混戰與 Epic Mode 開關 |
| T-704 | 實作局內空間 HUD（頭頂名牌、護盾、詛咒倒數、旗幟指示與記分板） | TODO | R2 | T-401, T-403 | `scenes/ui/hud_in_game.tscn`, `scripts/ui/diegetic_tag.gd` | - | 3D 轉 2D 投影於鏡頭後方不反轉閃爍，所有模式皆有清晰倒數與分數顯示 |
| T-705 | 實作暫停選單、系統設定面板與 3D 結算頒獎台（MVP 展示） | TODO | R2 | T-605, T-703, T-704 | `scenes/ui/pause_settings.tscn`, `scenes/ui/podium_results.tscn` | - | 支援影音音量/畫質/改鍵即時生效；局末切換頒獎台展示前三名角色與趣味獎項 |
| T-798 | **M7 原版對照與調整**：操作方式、HUD 與選單流程 | TODO | R2 | T-298, T-705 | `tools/parity/`, `tests/parity/`, `project.godot`, `scripts/autoload/input_hub.gd`, `scenes/ui/`, `scripts/ui/`, `scenes/main_graybox.tscn` | - | 依 `docs/parity/PLAN.md` §11 比較鍵盤與手把的操作規則、血條與倒數顯示、開始一局所需的按鍵次數，並重跑舊項目。FAIL 修正或依 `docs/parity/PLAN.md` §4 記入 `waived`，新手感參數加進調整室，不等 PO 確認 |
| T-799 | **M7 里程碑深度審查**：全流程操作、延遲與熱插拔壓測及封存 | TODO | M-GATE | T-798 | `tests/test_m7_gate.*`, `docs/archive/gaps_M7.md` | - | 全流程零死路、通過 `input_latency_audit.gd` 與 `spec_lint.py`，封存 M7 `DONE` |

---

## M8 分析與原子任務：BombSquad 擬真度對標與發佈級總審查（倒數第二階段）
- **拆解分析**：M2–M7 全部通過 `M-GATE` 後才進入本階段。對標總驗收（`T-801`）、耐久壓測套件（`T-803`）與匯出設定（`T-804`）可並行。`T-802` 的 iPhone 真機驗收需要先能匯出，排在 `T-801` 與 `T-804` 之後。最後由 `T-899` 以最佳化後的版本重跑全部檢查。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-801 | **M8 原版對照與調整**：全功能對標總驗收與手感／AI 平衡調校 | TODO | R2 | T-299, T-399, T-499, T-599, T-699, T-799 | `tools/parity/`, `tests/parity/`, `config/`, `docs/DESIGN_ACTIVE.md` | - | 依 `docs/parity/PLAN.md` 的 M8 小節重跑 M1–M7 全部對照項目，並逐條核對 `DESIGN_ACTIVE.md` 檢核表。逐項重試所有 `waived` 能否修好，保留 `config/po_feel.json` 的值，不等 PO 確認 |
| T-802 | **iPhone XR/XS（A12）平均 50fps 與低操控延遲深度最佳化** | TODO | R3 | T-801, T-804 | `project.godot`, `config/perf_budget.tres`, `scripts/systems/vfx_pool.gd` | - | 8 玩家同屏密集爆炸下通過 `perf_audit.gd`（iPhone XR/XS 平均 50fps 預算）與 `input_latency_audit.gd`（<= 16.67ms），並在 iPhone XR 或 XS 真機完成平均 50fps 效能驗收及留存量測結果 |
| T-803 | 建立全模式 10 局連續自動化耐久壓測套件（Soak Test） | TODO | R3 | T-299, T-399, T-499, T-599, T-699, T-799 | `tests/soak_test_all_modes.gd` | - | 自動連跑 10 局涵蓋全部模式與地圖，驗證零閃退、零 `NaN`、峰值記憶體 <= 350MB 與零孤兒節點 |
| T-804 | 設定匯出預設（macOS arm64 / iOS 行動端相容驗證）與獨立冒煙測試 | TODO | R2 | T-299, T-399, T-499, T-599, T-699, T-799 | `export_presets.cfg` | - | 成功打包並驗證脫離編輯器獨立執行開局、輸入延遲與音效載入皆正常 |
| T-899 | **M8 里程碑總審查**：V1.0 BombSquad 對標驗收、打 Tag 與全量封存 | TODO | M-GATE | T-802, T-803 | 全專案 + `docs/archive/` | - | 效能最佳化後重跑原版對照無退步，通過所有 `R3`、效能/延遲/衝突審查與長跑測試，封存 M8 `DONE`，建立 Git Tag `v1.0-bombsquad-parity` 交接 PO |

---

## M9 分析與原子任務：PO 專屬原創擴充與風格演化區（最終階段）
- **拆解分析**：所有任務預設為 `BLOCKED`（等待 PO 指令）。PO 下達原創玩法或美術大改版需求後，由第一位 Agent 認領 `T-901` 封存舊規格、更新 `DESIGN_ACTIVE.md` 並將具體原創功能拆解為細部子任務（`T-902a`、`T-902b`…），再由多 Agent 並發實作。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-901 | 【PO 指令入口】封存舊規格、更新原創設計藍圖並細拆原子子任務 | BLOCKED | R1 | T-899 | `docs/DESIGN_ACTIVE.md`, `gaps.md`, `docs/archive/deprecated_specs/` | 等待 PO 指令 | 將 PO 新指令寫入設計規格、歸檔過時項目並解鎖對應實作任務 |
| T-902 | 【原創玩法插槽】新增 PO 指定之原創技能、新武器或新道具 | BLOCKED | R3 | T-901 | `scripts/components/`, `scripts/weapons/`, `config/` | 等待 PO 指令 | 透過既有 Resource 與元件插槽實作，不破壞 V1.0 核心且通過 `R3` 壓測與效能／延遲審查 |
| T-903 | 【原創美術插槽】切換 PO 指定之全新美術畫風與 Blender 資產包 | BLOCKED | R2 | T-901 | `assets/models/`, `assets/materials/`, `config/themes/` | 等待 PO 指令 | 透過 `ThemeConfig` 與 Blender 管線完成風格演化，保持 iPhone XR/XS 平均 50fps 幀率預算 |
| T-904 | 【原創模式插槽】新增 PO 指定之原創遊戲模式與特殊關卡機關 | BLOCKED | R3 | T-901 | `scripts/modes/`, `scenes/arenas/` | 等待 PO 指令 | 透過 `GameModeRule` 接入主選單與結算系統，通過極端壓測與孤兒節點檢查 |
| T-998 | **M9 原版對照回歸**：確認原創內容未意外改變既有手感 | BLOCKED | R2 | T-902, T-903, T-904 | `tools/parity/`, `tests/parity/`, `config/` | 等待 PO 指令 | 依 `docs/parity/PLAN.md` §11，未刻意改動的項目仍符合原版或 PO 指定值，刻意改動的項目寫入 `waived` 並記錄原因 |
| T-999 | **M9 原創版本深度審查**：原創版本全系統回歸壓測與封存 | BLOCKED | M-GATE | T-998 | 全專案 + `docs/archive/` | 等待 PO 指令 | 確認原創功能與既有底座完美相容、通過效能/延遲/衝突審查並打上 PO 原創版本 Tag |
