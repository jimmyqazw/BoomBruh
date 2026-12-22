# gaps.md — 全專案里程碑拆解與多 Agent 原子任務看板

Archived DONE: T-001, T-002, T-003, T-004, T-005, T-006, T-007, T-008, T-009, T-010, T-011, T-099, T-100, T-101, T-102, T-103, T-104, T-105, T-106, T-107, T-199, T-200, T-200a, T-200b, T-201, T-202, T-203, T-204, T-205, T-206, T-207, T-298, T-299, T-301, T-302, T-303, T-304, T-305, T-306, T-307, T-398, T-399, T-401, T-402, T-403, T-404, T-405, T-406, T-407, T-498, T-499, T-601, T-602, T-603, T-604, T-605, T-698, T-699, T-501, T-502, T-502a, T-502b, T-502c, T-502d, T-502e, T-502f, T-510, T-511, T-512, T-513, T-514, T-515, T-516, T-517, T-518, T-503, T-504, T-520, T-521, T-505, T-506, T-522, T-598, T-599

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
- 已於 2026-12-16 通過 `T-299`，12 筆任務全數封存至 `docs/archive/gaps_M2.md`。

---

## M3 分析與原子任務：AI 兵種系統與多樣化經典競技場
- 已於 2026-12-16 通過 `T-399`，9 筆任務全數封存至 `docs/archive/gaps_M3.md`。

---

## M4 分析與原子任務：完整玩法模式套件（FFA / 團隊 / 合作）
- 已於 2026-12-16 通過 `T-499`，9 筆任務全數封存至 `docs/archive/gaps_M4.md`。

---

## M5 分析與原子任務：Blender MCP 3D 美術管線與多角色系統
- 已於 2026-12-21 通過 `T-599`，26 筆任務全數封存至 `docs/archive/gaps_M5.md`。
- 通過後依 PO 指示追加的內容列在下表。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-523 | 冰面賽道場地與賽跑模式（PO 2026-12-22） | DONE | R2 | T-506, T-522 | `scenes/arenas/arena_lake.tscn`, `scripts/modes/mode_race.gd`, `scripts/ai/ai_brain.gd`, `scripts/systems/match_director.gd`, `scripts/systems/arena_registry.gd`, `config/modes/race.tres`, `config/arena_modes.json`, `config/arena_looks/lake.tres`, `tools/blender/arena_build.py`, `assets/models/arenas/`, `scripts/components/race_snowman.gd`, `scenes/items/race_snowman.tscn`, `assets/models/items/race_snowman/`, `scripts/components/race_cannon.gd`, `scripts/components/race_badge.gd`, `assets/ui/race_badges.png`, `tools/blender/badge_build.py`, `scenes/items/race_cannon.tscn`, `assets/models/items/race_cannon/`, `tools/blender/cannon_build.py`, `assets/audio/sfx/`, `tools/audio/synth.py`, `tools/blender/snowman_build.py`, `tools/blender/kit_utils.py`, `tests/` | dada/Claude / 2026-12-22 | 依原版 Lake Frigid 與 Race：田徑場形冰面賽道（直道加半圓彎道）、3 圈、雪人舉牌 3、2、1 後按遙控器開炮起跑、雪人會走動並不定時按鈕讓炮筒發射三枚炸彈、檢查點、名次、地雷與炸彈，電腦會自己跑圈；低中高三種模型面數在上限內且走面與碰撞一致，`play_models` 可直接遊玩，相關測試通過 |
| T-524 | 角色下臂依角色外形變細，灰盒不變（PO 2026-12-22） | DONE | R1 | T-518 | `tools/blender/ragdoll_parts.py`, `tools/blender/ragdoll_parts.json`, `assets/models/characters/` | dada/Claude / 2026-12-22 | 八個角色低中高三種模型的下臂依角色外形變細（企鵝為扁鰭），物理灰盒與關節不變，面數在上限內、表面封閉，`view_characters --check` 三種精度通過 |
| T-525 | 生存模式：無限回合、敵人與地雷逐回合增加（PO 2026-12-22） | DONE | R2 | T-406, T-523 | `scripts/modes/mode_coop_waves.gd`, `config/waves/survival.json`, `config/waves/survival.tres`, `config/arena_modes.json`, `tests/test_survival.gd`, `tests/test_survival.tscn`, `tests/test_arena_modes.gd`, `tests/m4_sandbox.gd` | dada/Claude / 2026-12-22 | 依原版無限 Onslaught 逐回合產生敵人（3N−2 點、最多 10 隻、第 7 回合起四級），清完才進下一回合；第 2 回合起每回合多一顆地雷（最多 12）；全員倒下結束；Doom Shroom 可在 `play_models` 遊玩，相關測試通過 |
| T-526 | 敵人光圈改色、毛氈生成提示圈與比賽文字（PO 2026-12-22） | DONE | R1 | T-525 | `scripts/modes/mode_coop_waves.gd`, `scripts/modes/mode_base.gd`, `scripts/systems/match_director.gd`, `scripts/ui/hud_style.gd`, `tools/blender/ui_build.py`, `assets/ui/`, `tests/m4_sandbox.gd`, `tests/play_models.gd` | dada/Claude / 2026-12-22 | 合作模式的敵人光圈為金色、與玩家藍色明顯不同；生成提示圈為金色縫線毛氈圈；分數列、比賽標題與結果改用毛氈底板與緞帶；相關測試通過 |
| T-527 | 鐵軌場地與火車危險（PO 2026-12-22） | DONE | R2 | T-506, T-522 | `tools/blender/arena_build.py`, `tools/blender/rail_scene.py`, `tools/blender/train_build.py`, `tools/blender/kit_utils.py`, `scenes/arenas/arena_rail.tscn`, `assets/models/arenas/`, `assets/models/items/rail_engine/`, `assets/models/items/rail_wagon_ochre/`, `assets/models/items/rail_wagon_moss/`, `tools/blender/ui_build.py`, `assets/ui/`, `scenes/items/rail_train.tscn`, `scripts/arenas/rail_line.gd`, `scripts/components/rail_train.gd`, `scripts/systems/arena_registry.gd`, `scripts/ai/ai_brain.gd`, `scripts/ai/ai_perception.gd`, `config/arena_looks/rail.tres`, `config/arena_modes.json`, `assets/audio/sfx/`, `tools/audio/synth.py`, `tests/` | dada/Claude / 2026-12-22 | 玩具火車月台：四條鐵軌在兩座月台間的軌道坑內，玩家在坑裡打架；寬 1.6 m、車頭加六節車廂（約 22 m）的火車不定時一次 1–3 列（各走一條軌道、稍微錯開）從兩端隧道衝出撞死軌道上的角色，鐵軌為寬 2.3 m 的深色石頭鐵道（卵石道碴、石頭枕木、鐵軌為灰白針車縫線，石頭表面為牛仔布斜紋質感）（等於危險範圍），安全區為淺色石磚；來車前只有隧道口上方小燈交替閃、輕鈴聲、隧道口漸亮與汽笛（不在軌道上畫記號）；背景是車站建築、雨棚、長椅、行李、燈柱、樹籬與松樹；低中高面數在上限內，比賽清單可遊玩，相關測試通過 |

---

## M6 分析與原子任務：視聽打擊感、鏡頭語言與史詩慢動作
- 已於 2026-12-17 通過 `T-699`，7 筆任務全數封存至 `docs/archive/gaps_M6.md`。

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
