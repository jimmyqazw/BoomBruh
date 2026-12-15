# gaps.md — 全專案里程碑拆解與多 Agent 原子任務看板

Archived DONE: (none)

## 協作規則與 Token 封存提醒
- **四種狀態**：`TODO`（可領取）｜`IN_PROGRESS`（已鎖定）｜`DONE`（已過審並入日誌）｜`BLOCKED`（等待解鎖或卡關）
- **多 Agent 並發鐵律**：
  1. `Depends On` 中所有前置任務皆為 `DONE`（或已列於上方 `Archived DONE` 索引）才可認領。
  2. `Lock Scope` 不可與任何 `IN_PROGRESS` 任務有檔案或目錄重疊。
  3. 認領第一時間立即改為 `IN_PROGRESS` 並填上 `AgentID + 時間` 存檔，再開始工作。
  4. 執行任何 `M-GATE` 任務期間，看板上不得有其他 `IN_PROGRESS` 任務。
- **階段封存機制**：每完成一個 Milestone 的 `M-GATE` 審查（或 `DONE` 超過 15 筆），必須將已完成區塊整批封存至 `docs/archive/gaps_M{n}.md`，並同步更新頂部 `Archived DONE` 索引以節省 Token。

---

## M0 分析與原子任務：三大自動化審查工具、BombSquad 情報蒐集與地基骨架
- **拆解分析**：最優先放置三項零依賴的自動化審查工具任務（`T-001` 規範衝突審查工具、`T-002` iPhone 7 60fps 效能審查工具、`T-003` 操控延遲表現審查工具），搭配可並行的 BombSquad 情報盤點（`T-004`–`T-008`）與 Godot 4.8 專案初始化（`T-009`）。最多可同時容納 5 位 Agent 零衝突開工，最後全數匯流至 `T-099`。

| ID    | 任務名稱                                       | 狀態      | 審查     | Depends On                 | Lock Scope                                                                                                                                               | 認領者 / 時間                                                 | 驗收條件（DoD）                                                                                                                     |
| :---- | :----------------------------------------- | :------ | :----- | :------------------------- | :------------------------------------------------------------------------------------------------------------------------------------------------------- | :------------------------------------------------------- | :---------------------------------------------------------------------------------------------------------------------------- |
| T-001 | **【工具 1】建立規範衝突自動審查工具（`spec_lint.py`）**     | DONE    | R2     | -                          | `tools/spec_lint.py`                                                                                                                                     | Codex-Architect / 2026-12-14 22:57:23+08:00（PO 核准）       | 靜態檢核檔案地圖、DAG 無循環依賴、互斥鎖衝突、章節編號與碰撞層同步，輸出 `EXIT 0/1` 報告                                                                          |
| T-002 | **【工具 2】建立 iPhone 7（60fps）效能審查工具與硬體預算檔**   | DONE    | R2     | -                          | `tests/perf_audit.gd`, `config/perf_budget.tres`, `docs/ARCHITECTURE_CORE.md`                                                                            | Codex-Architect / 2026-12-14 23:07:17+08:00              | 定義 iPhone 7（A10/2GB RAM）60fps 預算（幀耗時 <= 16.67ms / M1 等效 <= 4.5ms、Draw Calls <= 120、面數 <= 45k、RAM <= 350MB），支援自動量測輸出 PASS/FAIL |
| T-003 | **【工具 3】建立操控延遲表現審查工具（Input-to-Frame 檢測器）** | DONE    | R2     | -                          | `tests/input_latency_audit.gd`                                                                                                                           | Codex-T003 / 2026-12-14 23:09:24+08:00                   | 注入高精度時間戳輸入事件，量測輸入至物理動作（<= 16.67ms）與畫面呈現（<= 33.33ms）延遲及 60Hz 連點漏鍵率                                                             |
| T-004 | 蒐集 BombSquad 四鍵操作、物理慣性與隱藏手感公式              | DONE    | R1     | -                          | `docs/DESIGN_ACTIVE.md`                                                                                                                                  | Codex-T004 / 2026-12-15 01:42:55+08:00                   | 盤點移動慣性、跳躍、速度加成出拳與甩彈公式、雙軌 HP/Stun、Ragdoll 倒地起身規則並寫入 §1                                                                         |
| T-005 | 蒐集 BombSquad 全 5 種炸彈與全道具箱互動規則              | DONE    | R1     | T-004                      | `docs/DESIGN_ACTIVE.md`                                                                                                                                  | Codex-005 / 2026-12-15 02:19:39+08:00                    | 盤點標準/冰凍/黏性/觸發/地雷參數，及拳套/護盾/三連/醫療/詛咒箱與冰凍碎裂規則並寫入 §2                                                                              |
| T-006 | 蒐集 BombSquad 全 AI 兵種與經典競技場機關特性             | DONE    | R1     | T-005                      | `docs/DESIGN_ACTIVE.md`                                                                                                                                  | Codex-006 / 2026-12-15 02:21:45+08:00                    | 盤點 7 種 Bot 行為邏輯、生成波次與至少 6 張經典地圖地形尺寸、冰面/窄橋/高台特徵並寫入 §3                                                                          |
| T-007 | 蒐集 BombSquad 全玩法模式（FFA/團隊/合作）與計分規則         | DONE    | R1     | T-006                      | `docs/DESIGN_ACTIVE.md`                                                                                                                                  | Codex-007 / 2026-12-15 02:23:45+08:00                    | 盤點死鬥、搶旗、山丘、Keep Away、足球/冰球、流星雨、Onslaught、Runaround 規則並寫入 §4                                                                   |
| T-008 | 蒐集 BombSquad UI 流程、HUD、鏡頭、特效與音效清單          | DONE    | R1     | T-007                      | `docs/DESIGN_ACTIVE.md`                                                                                                                                  | Codex-008 / 2026-12-15 02:25:50+08:00                    | 盤點選單流程、空間 HUD、群組鏡頭、史詩慢動作、粒子、音效與角色配色清單並寫入 §5                                                                                   |
| T-009 | 初始化 Godot 4.8 專案結構、碰撞層 1–8 與 EventBus      | DONE    | R2     | -                          | `project.godot`, `scripts/autoload/event_bus.gd`, `scripts/autoload/event_bus.gd.uid`, `scenes/.gitkeep`, `assets/.gitkeep`, `docs/ARCHITECTURE_CORE.md` | Codex-T009 / 2026-12-15 01:42:19+08:00                   | 鎖定 Mobile 渲染器與 Jolt 物理，核對 Layer 1–8 與核心訊號，驗證 `Area3D` 能依碰撞遮罩偵測靜態剛體                                                            |
| T-010 | 建立全套可擴充 Resource 基底腳本與預設 `.tres`           | DONE    | R2     | T-009                      | `scripts/resources/`, `config/`                                                                                                                          | Codex-Engineering / 2026-12-15 02:19:09+08:00            | 建立 `FeelConfig`、`WeaponResource`、`PowerupResource`、`CharacterConfig`、`GameModeRule`、`ThemeConfig`                             |
| T-011 | 建立 Headless 極端數值壓測總控並整合效能／延遲工具             | DONE    | R3     | T-002, T-003, T-009, T-010 | `tests/stress_runner.gd`, `tests/test_scene.tscn`, `tests/stress_runner.gd.uid`                                                                          | Codex-Engineering / 2026-12-15 02:23:30+08:00            | 串接 `perf_audit.gd`、`input_latency_audit.gd` 與極值/`NaN`/孤兒節點檢測，支援單一指令全自動執行                                                      |
| T-099 | **M0 里程碑審查**：三大審查工具驗收、規範零衝突與藍圖總檢           | BLOCKED | M-GATE | T-001, T-008, T-011        | `docs/DESIGN_ACTIVE.md`, `tests/`, `docs/archive/`                                                                                                       | Codex-T099 / 2026-12-15 14:30:14+0800（M1 幀時間與獨立輸入注入排程超標） | 執行 `spec_lint.py` 零衝突、跑通效能與延遲審查工具、確認 `DESIGN_ACTIVE.md` 齊全並封存 M0 `DONE` 任務                                                    |

---

## M1 分析與原子任務：核心物理與灰盒戰鬥閉環
- **拆解分析**：關鍵路徑為「角色移動（`T-102`）→ 雙軌血量與 Active Ragdoll（`T-103`）→ 舉起甩彈（`T-106`）→ 灰盒整合（`T-107`）」。`T-101`（場地）與 `T-105`（基礎炸彈）可與角色軌道並行開發。

| ID    | 任務名稱                                 | 狀態   | 審查     | Depends On          | Lock Scope                                                                     | 認領者 / 時間 | 驗收條件（DoD）                                                                            |
| :---- | :----------------------------------- | :--- | :----- | :------------------ | :----------------------------------------------------------------------------- | :------- | :----------------------------------------------------------------------------------- |
| T-101 | 建立灰盒懸浮競技場與場外死亡判定區                    | TODO | R1     | T-099               | `scenes/arenas/arena_graybox.tscn`, `scripts/arenas/hazard_zone.gd`            | -        | Layer 1 平台與 Layer 2 掉落區正常觸發 `EventBus.entity_fell_out`                               |
| T-102 | 實作角色元件化移動、奔跑慣性與跳躍控制器                 | TODO | R2     | T-099               | `scripts/components/movement_comp.gd`, `scenes/characters/player_graybox.tscn` | -        | 讀 `feel_config.tres`，具微滑步轉向慣性與跳躍手感，通過 `input_latency_audit.gd` <= 16.67ms 檢測         |
| T-103 | 實作雙軌 HP/Stun 系統與 Active Ragdoll 倒地起身 | TODO | R3     | T-102               | `scripts/components/health_comp.gd`, `scripts/components/ragdoll_comp.gd`      | -        | 暈眩值滿切換布娃娃倒地、計時彈性起身，受擊當幀銷毀不崩潰                                                         |
| T-104 | 實作速度加成近戰出拳系統（Punch）                  | TODO | R3     | T-103               | `scripts/components/punch_comp.gd`                                             | -        | 奔跑衝刺出拳推力與暈眩值依速度線性放大，防狂按狀態卡死且通過低延遲檢測                                                  |
| T-105 | 實作基礎炸彈拋射、引信倒數與距離衰減爆炸                 | TODO | R3     | T-101               | `scripts/weapons/bomb_base.gd`, `scenes/weapons/bomb_basic.tscn`               | -        | 具仰角擊飛與距離衰減，通過零距離重疊引爆與 100 顆同爆 `R3` 壓測                                                |
| T-106 | 實作舉起/投擲系統（炸彈、暈眩敵人）與甩彈動量加成            | TODO | R3     | T-103, T-105        | `scripts/components/carry_comp.gd`, `scenes/characters/player_graybox.tscn`    | -        | 舉起物件隨頭頂同步，移動與旋轉速度疊加投擲初速，抓握目標突被銷毀不報錯                                                  |
| T-107 | 組裝灰盒雙人對戰測試場景與基礎重生閉環                  | TODO | R2     | T-101, T-104, T-106 | `scenes/main_graybox.tscn`, `scripts/systems/graybox_loop.gd`                  | -        | 可完整遊玩移動、打拳、丟炸彈炸飛、掉落計分與自動重生                                                           |
| T-199 | **M1 里程碑深度審查**：核心戰鬥極端壓測、延遲檢測與封存      | TODO | M-GATE | T-107               | 全專案（唯讀壓測 + `docs/archive/`）                                                    | -        | 通過 5 輪混戰壓測、`perf_audit.gd`、`input_latency_audit.gd` 與 `spec_lint.py`，封存 M1 `DONE` 任務 |

---

## M2 分析與原子任務：全炸彈、道具箱與狀態系統
- **拆解分析**：先建立統一的狀態管理元件（`T-201`），之後 4 種特殊炸彈（`T-202`、`T-203`、`T-204`）檔案完全獨立，可由 3 位 Agent 並行實作，最後匯入道具箱生成與連鎖壓測。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-201 | 建立擴充式狀態效果與增益元件（Status & Buff Manager） | TODO | R3 | T-199 | `scripts/components/status_comp.gd`, `scripts/resources/powerup_resource.gd` | - | 支援冰凍、護盾吸收、拳套強化、三連彈上限、詛咒倒數與醫療解除 |
| T-202 | 實作冰凍彈（Ice Bomb）與結冰碎裂高擊飛機制 | TODO | R3 | T-201 | `scripts/weapons/bomb_ice.gd`, `scenes/weapons/bomb_ice.tscn` | - | 爆炸凍結範圍目標，結冰期間受重擊或爆炸觸發碎裂高傷害與飛散 |
| T-203 | 實作黏性彈（Sticky Bomb）表面與角色附著邏輯 | TODO | R3 | T-199 | `scripts/weapons/bomb_sticky.gd`, `scenes/weapons/bomb_sticky.tscn` | - | 接觸地形或敵人立即穩固附著隨目標移動，目標銷毀時安全脫離不報錯 |
| T-204 | 實作觸發彈（Impact Bomb）與地雷（Land Mine） | TODO | R3 | T-199 | `scripts/weapons/bomb_impact.gd`, `scripts/weapons/bomb_mine.gd` | - | 觸發彈落地/撞擊即爆；地雷落地啟動延遲後進入感應狀態，可被連鎖引爆 |
| T-205 | 實作道具箱生成器、彈跳落地與拾取/過期消失邏輯 | TODO | R2 | T-201, T-202, T-203, T-204 | `scripts/systems/powerup_spawner.gd`, `scenes/items/powerup_box.tscn` | - | 依權重掉落全部經典道具箱，落地具彈性物理，超時閃爍消失且零孤兒節點 |
| T-206 | 實作連鎖爆炸引信加速與多狀態疊加邊界整合 | TODO | R3 | T-205 | `scripts/weapons/bomb_base.gd`, `tests/test_m2_combos.gd` | - | 驗證地雷連鎖、護盾抗冰凍、詛咒倒數中撿醫療包解除等極端組合零崩潰 |
| T-299 | **M2 里程碑深度審查**：全道具混戰壓測與封存 | TODO | M-GATE | T-206 | 全專案（唯讀壓測 + `docs/archive/`） | - | 100 顆混合炸彈與道具箱同爆零崩潰、通過效能與衝突檢查，封存 M2 `DONE` 任務 |

---

## M3 分析與原子任務：AI 兵種系統與多樣化經典競技場
- **拆解分析**：分為「AI 軌（`T-301` → `T-302` / `T-303` 並行）」與「地圖軌（`T-304` / `T-305` / `T-306` 三張並行 → `T-307`）」，最多可同時容納 4 位 Agent 並發開發。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-301 | 建立 AI 尋路核心、懸崖安全邊界偵測與投擲提前量計算 | TODO | R3 | T-299 | `scripts/ai/ai_brain.gd`, `scripts/ai/ai_perception.gd` | - | AI 自動避開懸崖邊緣、辨識腳邊炸彈閃避、並具可調難度與反應延遲 |
| T-302 | 實作 AI 兵種第一批：拳擊手、標準炸彈兵、衝鋒兵 | TODO | R2 | T-301 | `scripts/ai/bots_tier1.gd`, `config/bots/tier1_*.tres` | - | 三種兵種具明顯差異行為（近戰追擊、保持距離丟彈、加速衝撞出拳） |
| T-303 | 實作 AI 兵種第二批：黏性彈、觸發彈、自爆兵、重裝兵 | TODO | R2 | T-301 | `scripts/ai/bots_tier2.gd`, `config/bots/tier2_*.tres` | - | 涵蓋黏彈騷擾、快拋觸發彈、貼身自爆與高血量慢速重拳手 |
| T-304 | 建立經典地圖組 A：Doom Shroom 圓盤與 Bridgit 窄橋 | TODO | R1 | T-299 | `scenes/arenas/arena_shroom.tscn`, `scenes/arenas/arena_bridgit.tscn` | - | 比例正確、出生點與道具點標記完成、窄橋具明確兩側掉落區 |
| T-305 | 建立經典地圖組 B：Hockey 滑溜冰場與 Football 球場 | TODO | R2 | T-299 | `scenes/arenas/arena_hockey.tscn`, `scenes/arenas/arena_football.tscn` | - | 冰場具低摩擦力物理材質；足球／冰球場含左右球門 `Area3D` 進球判定 |
| T-306 | 建立經典地圖組 C：Crag Castle 多層高台與 Rampage 擂台 | TODO | R1 | T-299 | `scenes/arenas/arena_crag.tscn`, `scenes/arenas/arena_rampage.tscn` | - | 多層高低差斜坡可順暢行走與跳躍，AI 導航網格無斷層 |
| T-307 | 建立競技場登錄表與動態安全出生點管理器 | TODO | R2 | T-304, T-305, T-306 | `scripts/systems/arena_registry.gd` | - | 支援動態切換 6 張地圖並安全分配隊伍／混戰／道具／波次出生座標 |
| T-399 | **M3 里程碑深度審查**：8 AI 全地圖效能壓測與封存 | TODO | M-GATE | T-302, T-303, T-307 | 全專案（唯讀壓測 + `docs/archive/`） | - | 6 張地圖各跑 8 AI 混戰不卡死、通過 `perf_audit.gd`（iPhone 7 60fps 預算）與 `spec_lint.py`，封存 M3 `DONE` |

---

## M4 分析與原子任務：完整玩法模式套件（FFA / 團隊 / 合作）
- **拆解分析**：完成規則引擎底座 `T-401` 後，五大玩法模組（`T-402` 至 `T-406`）各自封裝在獨立 `scripts/modes/` 檔案中，可完全並行開發，最後交由 `T-407` 串成完整播放清單與獎牌結算。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-401 | 建立可插拔 `GameModeRule` 規則引擎與隊伍管理系統 | TODO | R3 | T-399 | `scripts/systems/match_director.gd`, `scripts/systems/team_manager.gd` | - | 統一管理倒數、開局、得分、回合切換、隊伍友傷開關與資源完全重置 |
| T-402 | 實作混戰與團隊死鬥／淘汰賽模式（Deathmatch & Elimination） | TODO | R2 | T-401 | `scripts/modes/mode_deathmatch.gd` | - | 支援擊殺積分制與固定命數淘汰制，正確判定單人或團隊勝出 |
| T-403 | 實作搶旗（CTF）與佔物生存（Keep Away）模式 | TODO | R3 | T-401 | `scripts/modes/mode_ctf.gd`, `scenes/items/game_flag.tscn` | - | 旗幟可舉起/掉落/超時歸位/達陣得分，持旗者掉落場外安全重置不遺失 |
| T-404 | 實作山丘之王（King of the Hill）與流星雨（Meteor Shower） | TODO | R2 | T-401 | `scripts/modes/mode_koth.gd`, `scripts/modes/mode_meteor.gd` | - | 佔領圈支援單人計分與多隊爭奪凍結；流星雨具地面預警圈與密集天降炸彈 |
| T-405 | 實作炸彈足球與冰球模式（Football & Hockey） | TODO | R3 | T-401 | `scripts/modes/mode_ball_sports.gd`, `scenes/items/sport_ball.tscn` | - | 球體/冰球具專屬彈性與阻尼，進球觸發慶祝爆炸並重置中場開球 |
| T-406 | 實作合作闖關模式：Onslaught 波次生存與 Runaround 防禦 | TODO | R3 | T-401 | `scripts/modes/mode_coop_waves.gd`, `config/waves/` | - | 支援 Rookie/Pro/Uber 波次難度、多兵種混合生成與漏怪扣分／全滅判定 |
| T-407 | 實作播放清單輪播、星等評分與趣味獎項計算器 | TODO | R2 | T-402, T-403, T-404, T-405, T-406 | `scripts/systems/playlist_manager.gd`, `scripts/systems/award_calc.gd` | - | 連續切換不同模式無殘留；結算產出 MVP、最多擊殺、最常自爆等獎項 |
| T-499 | **M4 里程碑深度審查**：全模式連播壓測與封存 | TODO | M-GATE | T-407 | 全專案（唯讀壓測 + `docs/archive/`） | - | 自動輪播全部模式一輪，記憶體與節點樹回穩零殘留並通過 `spec_lint.py`，封存 M4 `DONE` |

---

## M5 分析與原子任務：Blender MCP 3D 美術管線與多角色系統
- **拆解分析**：先建立共用的 Blender `bpy` 自動化匯出工具庫（`T-501`），之後角色、道具武器與地圖三大類資產（`T-502`–`T-504`）可分目錄獨立產出，再統一接入著色器與主題熱抽換系統（`T-505`–`T-506`）。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-501 | 建立 Blender MCP 程序化建模工具庫與 `.glb` 匯出檢核腳本 | TODO | R1 | T-499 | `tools/blender/kit_utils.py`, `docs/BLENDER_PIPELINE.md` | - | 自動清理燈光鏡頭、套用旋轉縮放、驗證 `-Y` 朝向與原點並輸出至 `assets/models/` |
| T-502 | 生成 6 款分件式 Low-Poly 布娃娃角色模型 `.glb` | TODO | R1 | T-501 | `assets/models/characters/` | - | 含標準戰士、重裝壯漢、海盜、法師、像素人、雪人等 6 款，單隻面數 <= 3,000 tris 且含獨立手腳分件 |
| T-503 | 生成全 5 種炸彈、道具箱與模式道具（旗幟/球/冰球）`.glb` | TODO | R1 | T-501 | `assets/models/weapons/`, `assets/models/items/` | - | 具高辨識度剪影與玩具塑膠／金屬材質，直徑比例符合 `ARCHITECTURE_CORE.md` |
| T-504 | 生成 6 張經典競技場風格化環境建築與裝飾 `.glb` | TODO | R1 | T-501 | `assets/models/arenas/` | - | 單張場地面數 <= 15,000 tris 以確保 iPhone 7 60fps 預算，靜態碰撞命名規範正確 |
| T-505 | 建立雙色角色自訂 Shader 與可熱抽換 `ThemeConfig` 系統 | TODO | R2 | T-502, T-503, T-504 | `assets/materials/`, `scripts/systems/theme_manager.gd` | - | 支援即時更改角色主色/副色與 Rim Light，切換兩套測試主題零報錯 |
| T-506 | 全面替換灰盒模型為 `.glb` 資產並校準 Jolt 碰撞體 | TODO | R3 | T-505 | `scenes/characters/`, `scenes/weapons/`, `scenes/arenas/` | - | 全場景完成視覺升級，確認所有 `CollisionShape3D` 維持 `(1,1,1)` 等比無偏移 |
| T-599 | **M5 里程碑深度審查**：3D 資產與 iPhone 7 面數預算體檢及封存 | TODO | M-GATE | T-506 | 全專案（唯讀審查 + `docs/archive/`） | - | 通過 `perf_audit.gd`（Draw Calls 與三角面數達標）、主題抽換解耦與 `spec_lint.py`，封存 M5 `DONE` |

---

## M6 分析與原子任務：視聽打擊感、鏡頭語言與史詩慢動作
- **拆解分析**：鏡頭／慢動作（`T-601` → `T-602`）、粒子與拖尾特效（`T-603`）、音效與配樂（`T-604` → `T-605`）三條軌道完全解耦（全部監聽 `EventBus`），可 3 位 Agent 並行開發。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-601 | 實作動態群組鏡頭（Dynamic Group Camera） | TODO | R2 | T-599 | `scripts/systems/group_camera.gd` | - | 自動框住所有存活玩家平滑推拉縮放，單人存活或全員死亡時不發生除以零或飛出邊界 |
| T-602 | 實作 Hitstop 頓幀、距離衰減震動與史詩慢動作系統 | TODO | R3 | T-601 | `scripts/systems/juice_director.gd` | - | 支援一般頓幀、Epic Mode 全程慢動作與終結慢動作；切場時強制還原 `Engine.time_scale = 1.0` |
| T-603 | 實作 `Trail3D` 拖尾與全套卡通特效池（爆炸/碎冰/火花/受擊閃白） | TODO | R2 | T-599 | `scenes/vfx/`, `scripts/systems/vfx_pool.gd` | - | 炸彈與重拳帶 `Trail3D` 尾跡，特效採物件池複用並嚴格限制粒子上限以保 iPhone 7 60fps |
| T-604 | 建立音效管理器（SFX Pool、隨機音高、物理撞擊與角色語音） | TODO | R2 | T-599 | `scripts/systems/audio_manager.gd`, `assets/audio/sfx/` | - | 監聽 `EventBus` 播放爆炸/出拳/碎冰/拾取/倒數音效，並設同幀併發上限防破音 |
| T-605 | 建立動態 BGM 切換與播報員語音提示系統 | TODO | R1 | T-604 | `scripts/systems/music_manager.gd`, `assets/audio/bgm/` | - | 選單、對戰、最後 15 秒緊張期與結算平順淡入淡出切換配樂 |
| T-699 | **M6 里程碑深度審查**：極限視聽負載壓測與封存 | TODO | M-GATE | T-602, T-603, T-605 | 全專案（唯讀壓測 + `docs/archive/`） | - | 滿場爆炸+慢動作+粒子+音效同時觸發通過 `perf_audit.gd` 與 `input_latency_audit.gd`，封存 M6 `DONE` |

---

## M7 分析與原子任務：完整 UI/UX、本地多人手把與存檔系統
- **拆解分析**：先建立多裝置輸入與存檔底座（`T-701` → `T-702`），局內空間 HUD（`T-704`）可與主選單軌（`T-703`）並行製作，最後由 `T-705` 整合暫停、設定與結算頒獎台完成全流程閉環。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-701 | 實作低延遲多裝置輸入管理器（鍵盤 + 多手把熱插拔 + 觸控搖桿介面） | TODO | R3 | T-699 | `scripts/autoload/input_hub.gd` | - | 支援鍵盤分區、多手把動態加入與行動端虛擬搖桿訊號統一分發，通過 `input_latency_audit.gd` |
| T-702 | 實作玩家設定檔、角色配色編輯器與 `user://` 本機存檔 | TODO | R2 | T-701 | `scripts/autoload/save_manager.gd`, `scenes/ui/profile_editor.tscn` | - | 可新增多組玩家 Profile、選角改色並持久化儲存，損毀存檔檔自動回退預設值 |
| T-703 | 實作主選單、模式/清單選擇器、合作關卡與地圖預覽 UI | TODO | R1 | T-702 | `scenes/ui/main_menu.tscn`, `scenes/ui/mode_select.tscn` | - | 全鍵盤／手把與觸控／滑鼠皆可流暢操作，清楚選擇合作、團隊、混戰與 Epic Mode 開關 |
| T-704 | 實作局內空間 HUD（頭頂名牌、護盾、詛咒倒數、旗幟指示與記分板） | TODO | R2 | T-699 | `scenes/ui/hud_in_game.tscn`, `scripts/ui/diegetic_tag.gd` | - | 3D 轉 2D 投影於鏡頭後方不反轉閃爍，所有模式皆有清晰倒數與分數顯示 |
| T-705 | 實作暫停選單、系統設定面板與 3D 結算頒獎台（MVP 展示） | TODO | R2 | T-703, T-704 | `scenes/ui/pause_settings.tscn`, `scenes/ui/podium_results.tscn` | - | 支援影音音量/畫質/改鍵即時生效；局末切換頒獎台展示前三名角色與趣味獎項 |
| T-799 | **M7 里程碑深度審查**：全流程操作、延遲與熱插拔壓測及封存 | TODO | M-GATE | T-705 | 全專案（唯讀壓測 + `docs/archive/`） | - | 全流程零死路、通過 `input_latency_audit.gd` 與 `spec_lint.py`，封存 M7 `DONE` |

---

## M8 分析與原子任務：BombSquad 擬真度對標與發佈級總審查（倒數第二階段）
- **拆解分析**：本階段採嚴格串行品管流水線，逐項對標 BombSquad 體驗、壓榨 iPhone 7（60fps）與低延遲效能、跑完 10 局全模式自動化耐久測試並完成獨立匯出驗證，達成 V1.0 基準里程碑。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-801 | BombSquad 全功能對標查核與核心手感／AI 平衡調校 | TODO | R2 | T-799 | `config/`, `docs/DESIGN_ACTIVE.md` | - | 逐條核對 `DESIGN_ACTIVE.md` 檢核表，調整爆炸推力、甩彈手感與 AI 難度達近似原版水準 |
| T-802 | **iPhone 7（A10 / 2GB RAM）60fps 與低操控延遲深度最佳化** | TODO | R3 | T-801 | `project.godot`, `config/perf_budget.tres`, `scripts/systems/vfx_pool.gd` | - | 8 玩家同屏密集爆炸下通過 `perf_audit.gd`（iPhone 7 60fps 預算）與 `input_latency_audit.gd`（<= 16.67ms），並在 iPhone 7 真機完成 60fps 效能驗收及留存量測結果 |
| T-803 | 建立全模式 10 局連續自動化耐久壓測套件（Soak Test） | TODO | R3 | T-802 | `tests/soak_test_all_modes.gd` | - | 自動連跑 10 局涵蓋全部模式與地圖，驗證零閃退、零 `NaN`、峰值記憶體 <= 350MB 與零孤兒節點 |
| T-804 | 設定匯出預設（macOS arm64 / iOS 行動端相容驗證）與獨立冒煙測試 | TODO | R2 | T-803 | `export_presets.cfg` | - | 成功打包並驗證脫離編輯器獨立執行開局、輸入延遲與音效載入皆正常 |
| T-899 | **M8 里程碑總審查**：V1.0 BombSquad 對標驗收、打 Tag 與全量封存 | TODO | M-GATE | T-804 | 全專案 + `docs/archive/` | - | 通過所有 `R3`、效能/延遲/衝突審查與長跑測試，封存 M8 `DONE`，建立 Git Tag `v1.0-bombsquad-parity` 交接 PO |

---

## M9 分析與原子任務：PO 專屬原創擴充與風格演化區（最終階段）
- **拆解分析**：所有任務預設為 `BLOCKED`（等待 PO 指令）。PO 下達原創玩法或美術大改版需求後，由第一位 Agent 認領 `T-901` 封存舊規格、更新 `DESIGN_ACTIVE.md` 並將具體原創功能拆解為細部子任務（`T-902a`、`T-902b`…），再由多 Agent 並發實作。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-901 | 【PO 指令入口】封存舊規格、更新原創設計藍圖並細拆原子子任務 | BLOCKED | R1 | T-899 | `docs/DESIGN_ACTIVE.md`, `gaps.md`, `docs/archive/deprecated_specs/` | 等待 PO 指令 | 將 PO 新指令寫入設計規格、歸檔過時項目並解鎖對應實作任務 |
| T-902 | 【原創玩法插槽】新增 PO 指定之原創技能、新武器或新道具 | BLOCKED | R3 | T-901 | `scripts/components/`, `scripts/weapons/`, `config/` | 等待 PO 指令 | 透過既有 Resource 與元件插槽實作，不破壞 V1.0 核心且通過 `R3` 壓測與效能／延遲審查 |
| T-903 | 【原創美術插槽】切換 PO 指定之全新美術畫風與 Blender 資產包 | BLOCKED | R2 | T-901 | `assets/models/`, `assets/materials/`, `config/themes/` | 等待 PO 指令 | 透過 `ThemeConfig` 與 Blender 管線完成風格演化，保持 iPhone 7 60fps 幀率預算 |
| T-904 | 【原創模式插槽】新增 PO 指定之原創遊戲模式與特殊關卡機關 | BLOCKED | R3 | T-901 | `scripts/modes/`, `scenes/arenas/` | 等待 PO 指令 | 透過 `GameModeRule` 接入主選單與結算系統，通過極端壓測與孤兒節點檢查 |
| T-999 | **M9 原創版本深度審查**：原創版本全系統回歸壓測與封存 | BLOCKED | M-GATE | T-902, T-903, T-904 | 全專案 + `docs/archive/` | 等待 PO 指令 | 確認原創功能與既有底座完美相容、通過效能/延遲/衝突審查並打上 PO 原創版本 Tag |
