# gaps.md — 全專案里程碑拆解與多 Agent 原子任務看板

Archived DONE: T-001, T-002, T-003, T-004, T-005, T-006, T-007, T-008, T-009, T-010, T-011, T-099, T-100, T-101, T-102, T-103, T-104, T-105, T-106, T-107, T-199, T-200, T-200a, T-200b, T-201, T-202, T-203, T-204, T-205, T-206, T-207, T-298, T-299, T-301, T-302, T-303, T-304, T-305, T-306, T-307, T-398, T-399, T-401, T-402, T-403, T-404, T-405, T-406, T-407, T-498, T-499, T-601, T-602, T-603, T-604, T-605, T-698, T-699, T-501, T-502, T-502a, T-502b, T-502c, T-502d, T-502e, T-502f, T-510, T-511, T-512, T-513, T-514, T-515, T-516, T-517, T-518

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
- **拆解分析**：`T-501`–`T-503` 與 `T-505` 只需要已定案的尺寸，可與 M2–M4 並行。場地模型（`T-504`）須配合灰盒場地的形狀與碰撞。`T-506` 等場地尺寸定案（`T-398`）後才替換場景，避免換模後重做。PO 於 2026-12-20 決定角色改為主動 ragdoll，由 `T-510`–`T-518` 依序完成（`T-519` 已由 PO 於 2026-12-21 刪除），`T-510` 的效能檢查未過則後續全部不開工。

| ID    | 任務名稱                                         | 狀態   | 審查     | Depends On                                                                                | Lock Scope                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            | 認領者 / 時間                                                                                                    | 驗收條件（DoD）                                                                                                                                    |
| :---- | :------------------------------------------- | :--- | :----- | :---------------------------------------------------------------------------------------- | :------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | :---------------------------------------------------------------------------------------------------------- | :------------------------------------------------------------------------------------------------------------------------------------------- |
| T-503 | 生成全 5 種炸彈、道具箱與模式道具（旗幟/球/冰球）`.glb`            | DONE | R1     | T-501                                                                                     | `assets/models/weapons/`, `assets/models/items/`, `tools/blender/prop_build.py`, `tools/blender/kit_utils.py`, `tests/view_props.*`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   | dada/Claude / 2026-12-21 17:31:07+08:00（PO 2026-12-21 指示接手，原 Ching-Hsun/Claude / 2026-12-17 14:05:00+08:00） | 具高辨識度剪影，布偶風格比照虎斑貓與胖企鵝（PO 2026-12-21，取代原玩具塑膠／金屬），直徑比例符合 `ARCHITECTURE_CORE.md`，外形貼合現有碰撞體，各有低、中、高三級                                            |
| T-504 | 生成 6 張經典競技場風格化環境建築與裝飾 `.glb`                 | DONE | R1     | T-304, T-305, T-306, T-501                                                                | `assets/models/arenas/`, `tools/blender/arena_build.py`, `tools/blender/README.md`, `tests/view_arenas.*`, `tests/play_models.gd`, `scenes/arenas/`, `tests/test_m3_*.gd`, `tests/test_m4_ball_sports.gd`, `tests/parity/baseline.json`                                                                                                                                                                                                                                                                                                                                                                                               | dada/Claude / 2026-12-20 00:31:16+08:00                                                                     | 單張場地面數 <= 15,000 tris 以確保 iPhone XR/XS 平均 50fps 預算，靜態碰撞命名規範正確                                                                                |
| T-520 | 角色與場地的中、高精度版本與畫質切換（PO 2026-12-21）            | DONE | R1     | T-518                                                                                     | `assets/models/characters/`, `tools/blender/ragdoll_parts.*`, `tools/blender/kit_utils.py`, `tools/blender/sources/`, `scripts/systems/model_quality.gd`, `scripts/characters/spaz_body.gd`, `tests/view_characters.gd`, `tests/play_solo.gd`                                                                                                                                                                                                                                                                                                                                                                                         | dada/Claude / 2026-12-21                                                                                    | 低版維持原面數上限；中版角色 <= 6,000、場地 <= 30,000；高版角色 <= 12,000、場地 <= 60,000。三級的角色檢查與場地高度檢查全過。場地檔案在 `T-504` 的範圍內製作。炸彈與旗子的中、高版待 `T-503` 製作                |
| T-521 | 六張場地套用 BombSquad 經典比賽模式（PO 2026-12-21）       | DONE | R1     | T-407, T-504                                                                              | `config/arena_modes.json`, `scripts/systems/arena_modes.gd`, `scripts/systems/match_director.gd`, `scripts/modes/mode_ctf.gd`, `scripts/modes/mode_keep_away.gd`, `scripts/modes/mode_koth.gd`, `scenes/arenas/arena_crag.tscn`, `scenes/items/sport_ball.tscn`, `scenes/items/sport_puck.tscn`, `config/modes/hockey.tres`, `config/modes/football.tres`, `tests/test_m4_ball_sports.gd`, `assets/models/items/`, `tools/blender/prop_build.py`, `tests/view_props.gd`, `tests/test_m4_flags.gd`, `tests/test_arena_modes.*`, `tests/m4_sandbox.gd`, `tests/play_models.gd`, `tools/blender/arena_build.py`, `assets/models/arenas/` | dada/Claude / 2026-12-21                                                                                    | 每張場地的比賽清單符合原版 `maps.py` 的可玩類型，第一個是招牌比賽，全部可實際開局，旗幟與球都落在場上                                                                                     |
| T-505 | 建立雙色角色自訂 Shader 與可熱抽換 `ThemeConfig` 系統       | DONE | R2     | T-502                                                                                     | `assets/materials/`, `assets/models/characters/`（只加遮罩）, `scripts/systems/theme_manager.gd`, `scripts/resources/theme_config.gd`, `config/theme_config.tres`, `config/themes/`, `scripts/characters/spaz_body.gd`, `scripts/characters/spaz_visual.gd`, `scripts/ui/`, `scenes/ui/theme_picker.tscn`, `tools/blender/theme_masks.py`, `tests/play_models.gd`, `tests/play_solo.gd`, `tests/test_themes.*`                                                                                                                                                                                                                              | dada/Claude / 2026-12-21                                                                                    | 支援即時更改角色主色/副色與 Rim Light，切換兩套測試主題零報錯                                                                                                         |
| T-506 | 全面替換灰盒模型為 `.glb` 資產並校準 Jolt 碰撞體              | DONE | R3     | T-398, T-503, T-504, T-505, T-510, T-511, T-512, T-513, T-514, T-515, T-516, T-517, T-518 | `scenes/weapons/`, `scenes/arenas/`, `scenes/items/`, `scripts/components/model_skin.gd`, `scripts/items/`, `scripts/arenas/`, `scripts/systems/arena_registry.gd`, `scripts/resources/arena_look.gd`, `config/arena_looks/`, `assets/models/items/`, `tools/blender/`, `tests/test_m5_models.*`, `tests/view_props.gd`, `tests/view_arenas.gd`, `tests/play_models.gd`, `tests/play_solo.gd`, `tests/m4_sandbox.gd`, `tests/test_m6_vfx.gd`（角色已由 `T-518` 完成，PO 2026-12-21 指示本任務只做角色以外）                                                                                                                                               | dada/Claude / 2026-12-21                                                                                    | 全場景完成視覺升級，確認所有 `CollisionShape3D` 維持 `(1,1,1)` 等比無偏移。旗幟與球若已由 `T-403`／`T-405` 建立則一併替換（先擴張範圍），否則由該兩項任務直接套用 `T-503` 的模型                         |
| T-522 | 重新設計紅、藍、白旗並加入布料物理（PO 2026-12-21） | DONE | R2 | T-506 | `assets/models/items/`, `assets/materials/flag_cloth.gdshader`, `assets/materials/floor_glow.gdshader`, `scripts/components/floor_glow.gd`, `scripts/modes/mode_ctf.gd`, `scripts/modes/mode_koth.gd`, `tests/play_models.gd`, `scenes/items/game_flag.tscn`, `scripts/items/game_flag.gd`, `scripts/components/flag_cloth.gd`, `scripts/components/model_skin.gd`, `scripts/modes/mode_keep_away.gd`, `tools/blender/`, `tests/test_flag_cloth.*`, `tests/test_m5_models.gd` | dada/Claude / 2026-12-21 | 遠鏡頭看得清楚，旗面受風、移動、碰觸與爆炸影響，且不改變旗子本身的物理 |
| T-598 | **M5 原版對照與調整**：模型比例與換模後手感                    | DONE | R2     | T-506                                                                                     | `tools/parity/`, `tests/parity/`, `assets/models/`, `scenes/characters/`, `scenes/weapons/`, `scenes/arenas/`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         | - | 依 `docs/parity/PLAN.md` §9 比較角色、炸彈、道具與場地的大小比例。重跑當時已有的全部動作項目，換模型前後相差 <= 2%。FAIL 修正或依 `docs/parity/PLAN.md` §4 記入 `waived`，新手感參數加進調整室，不等 PO 確認 |
| T-599 | **M5 里程碑深度審查**：3D 資產與 iPhone XR/XS 面數預算體檢及封存 | TODO | M-GATE | T-598                                                                                     | `tests/test_m5_gate.*`, `docs/archive/gaps_M5.md`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     | -                                                                                                           | 通過 `perf_audit.gd`（Draw Calls 與三角面數達標）、主題抽換解耦與 `spec_lint.py`，封存 M5 `DONE`                                                                   |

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
