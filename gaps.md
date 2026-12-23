# gaps.md — 全專案里程碑拆解與多 Agent 原子任務看板

Archived DONE: T-001, T-002, T-003, T-004, T-005, T-006, T-007, T-008, T-009, T-010, T-011, T-099, T-100, T-101, T-102, T-103, T-104, T-105, T-106, T-107, T-199, T-200, T-200a, T-200b, T-201, T-202, T-203, T-204, T-205, T-206, T-207, T-298, T-299, T-301, T-302, T-303, T-304, T-305, T-306, T-307, T-398, T-399, T-401, T-402, T-403, T-404, T-405, T-406, T-407, T-498, T-499, T-601, T-602, T-603, T-604, T-605, T-698, T-699, T-501, T-502, T-502a, T-502b, T-502c, T-502d, T-502e, T-502f, T-510, T-511, T-512, T-513, T-514, T-515, T-516, T-517, T-518, T-503, T-504, T-520, T-521, T-505, T-506, T-522, T-598, T-599, T-523, T-524, T-525, T-526, T-527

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
- 已於 2026-12-21 通過 `T-599`，26 筆任務封存至 `docs/archive/gaps_M5.md`。
- 通過後依 PO 指示追加的 `T-523`–`T-527` 於 2026-12-22 經 PO 確認 M5 完成，一併封存，M5 共 31 筆。

---

## M6 分析與原子任務：視聽打擊感、鏡頭語言與史詩慢動作
- 已於 2026-12-17 通過 `T-699`，7 筆任務全數封存至 `docs/archive/gaps_M6.md`。

---

## M7 分析與原子任務：完整 UI/UX、本地多人手把與存檔系統
- **拆解分析**：`T-700` 先把角色、場地、模式、道具改由資料檔登錄，後面所有選單都只讀這份目錄。輸入（`T-701`）、存檔與配色（`T-702`）、局內 HUD（`T-704`）互不依賴。`T-702` 需要雙色 Shader（`T-505`），`T-704` 需要計分介面與旗幟（`T-401`、`T-403`），`T-703` 需要完整模式清單（`T-407`）。最後由 `T-705` 整合暫停、設定與結算頒獎台。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-700 | 內容目錄：角色、場地、模式、道具、電腦兵種一律由 `config/` 資料檔登錄，選單與遊戲只讀目錄（PO 2026-12-22：之後會持續新增內容，不可寫死） | DONE | R2 | T-527 | `scripts/systems/content_catalog.gd`, `scripts/resources/character_entry.gd`, `scripts/resources/arena_entry.gd`, `scripts/systems/arena_registry.gd`, `config/characters/`, `config/arenas/`, `tests/` | dada/Claude / 2026-12-22 20:02:39+08:00 | 新增一個角色或場地只需放一個資料檔（加上模型或場景），不改任何程式；目錄依 `order` 排序、壞檔跳過並警告；既有場地註冊與所有測試照常通過 |
| T-701 | 實作低延遲多裝置輸入管理器（鍵盤 + 多手把熱插拔 + 觸控搖桿介面） | DONE | R3 | T-207, T-700 | `scripts/autoload/input_hub.gd`, `project.godot`, `scripts/resources/input_layout.gd`, `config/input/`, `scripts/components/touch_control_source.gd`, `scripts/systems/content_catalog.gd`, `tests/` | dada/Claude / 2026-12-22 20:06:52+08:00 | 支援鍵盤分區、多手把動態加入與行動端虛擬搖桿訊號統一分發，通過 `input_latency_audit.gd` |
| T-702 | 實作玩家設定檔、角色配色編輯器與 `user://` 本機存檔 | DONE | R2 | T-505, T-700 | `scripts/autoload/save_manager.gd`, `scenes/ui/profile_editor.tscn`, `scripts/ui/profile_editor.gd`, `scripts/ui/menu_style.gd`, `scripts/ui/theme_picker.gd`, `project.godot`, `tests/` | dada/Claude / 2026-12-22 20:11:07+08:00 | 可新增多組玩家 Profile、選角改色並持久化儲存，損毀存檔檔自動回退預設值 |
| T-703 | 實作主選單、模式/清單選擇器、合作關卡與地圖預覽 UI | DONE | R1 | T-407, T-701, T-702, T-704 | `scenes/ui/main_menu.tscn`, `scenes/ui/mode_select.tscn`, `scenes/game_session.tscn`, `scripts/ui/main_menu.gd`, `scripts/ui/mode_select.gd`, `scripts/ui/join_lobby.gd`, `scripts/systems/game_session.gd`, `scripts/systems/game_setup.gd`, `config/playlists/`, `config/arenas/`, `assets/ui/arena_previews/`, `tools/make_arena_previews.gd`, `project.godot`, `tests/` | dada/Claude / 2026-12-22 20:23:30+08:00 | 全鍵盤／手把與觸控／滑鼠皆可流暢操作，清楚選擇合作、團隊、混戰與 Epic Mode 開關 |
| T-704 | 實作局內空間 HUD（頭頂名牌、護盾、詛咒倒數、旗幟指示與記分板） | DONE | R2 | T-401, T-403, T-702 | `scenes/ui/hud_in_game.tscn`, `scripts/ui/hud_in_game.gd`, `scripts/ui/diegetic_tag.gd`, `scripts/modes/mode_base.gd`, `scripts/modes/mode_ctf.gd`, `scripts/modes/mode_keep_away.gd`, `scripts/modes/mode_koth.gd`, `scripts/modes/mode_ball_sports.gd`, `scripts/systems/match_director.gd`, `tests/` | dada/Claude / 2026-12-22 20:16:41+08:00 | 3D 轉 2D 投影於鏡頭後方不反轉閃爍，所有模式皆有清晰倒數與分數顯示 |
| T-705 | 實作暫停選單、系統設定面板與 3D 結算頒獎台（MVP 展示） | DONE | R2 | T-605, T-703, T-704 | `scenes/ui/pause_settings.tscn`, `scenes/ui/podium_results.tscn`, `scripts/ui/pause_settings.gd`, `scripts/ui/podium_results.gd`, `scripts/systems/game_settings.gd`, `scripts/systems/game_session.gd`, `scripts/ui/main_menu.gd`, `scripts/autoload/input_hub.gd`, `scripts/autoload/save_manager.gd`, `scripts/characters/spaz_body.gd`, `scripts/systems/playlist_manager.gd`, `tests/` | dada/Claude / 2026-12-22 20:32:21+08:00 | 支援影音音量/畫質/改鍵即時生效；局末切換頒獎台展示前三名角色與趣味獎項 |
| T-706 | 勾選玩法再勾選場地、大廳換角色、正式對戰鏡頭拉遠、桌機隱藏觸控加入（PO 2026-12-22） | DONE | R1 | T-703, T-705 | `scripts/ui/mode_select.gd`, `scripts/ui/join_lobby.gd`, `scripts/ui/main_menu.gd`, `scripts/systems/game_setup.gd`, `scripts/systems/game_session.gd`, `tests/test_menu.gd` | dada/Claude / 2026-12-22 21:40:00+08:00 | 開始遊戲先勾選玩法、再勾選有這些玩法的場地，勾選的玩法在勾選的場地依序（可隨機）輪流；大廳上下鍵或按鈕換角色並存回設定檔；正式對戰鏡頭比測試場景遠；沒有觸控螢幕時不顯示觸控加入；`test_menu` 全過 |
| T-707 | 前端流程改為派對大廳：參考派對遊戲（猛獸派對）大廳結構，原創美術（PO 2026-12-22） | DONE | R1 | T-706 | `scripts/ui/join_lobby.gd`, `scripts/ui/main_menu.gd`, `scripts/ui/mode_select.gd`, `scripts/ui/podium_results.gd`, `scripts/systems/game_setup.gd`, `scripts/systems/game_session.gd`, `tests/test_menu.gd` | dada/Claude / 2026-12-22 21:52:58+08:00 | 開始遊戲直接進派對大廳：加入的玩家與電腦站在 3D 舞台上、上下換角色、團隊左右選邊、規則卡開啟玩法與場地選擇後回大廳；比賽結束回大廳且玩家仍在；所選隊伍帶進比賽；`test_menu` 全過 |
| T-708 | 外圍系統改版：快速開打、選角色、投票選圖、房間狀態與後端接縫（PO 2026-12-22，結構參考猛獸派對、美術原創） | DONE | R2 | T-707 | `scripts/systems/party_room.gd`, `scripts/systems/room_service.gd`, `scripts/systems/game_setup.gd`, `scripts/systems/game_session.gd`, `scripts/ui/`, `scripts/resources/character_entry.gd`, `config/characters/`, `config/news.json`, `assets/ui/character_portraits/`, `tools/make_character_portraits.*`, `tests/test_menu.gd`, `tests/test_party_room.*` | dada/Claude / 2026-12-22 22:07:39+08:00 | 主選單分快速開打與派對房間；選角色時每人自己的游標選角、準備好才開始、有倒數；三選一投票決定場地與玩法、平手隨機；房間可勾玩法與場地並開關投票、每場重選角色、友軍傷害、史詩、隨機；畫面只讀房間狀態、只送請求，狀態可轉 JSON 還原；測試全過 |
| T-709 | 外圍系統改回 BombSquad 的結構（PO 2026-12-22，取代 T-707／T-708 的畫面流程；房間與後端接縫保留） | DONE | R2 | T-708 | `scripts/ui/`, `scripts/systems/party_room.gd`, `scripts/systems/room_service.gd`, `scripts/systems/game_setup.gd`, `scripts/systems/game_session.gd`, `scripts/systems/playlist_manager.gd`, `config/news.json`（移除）, `docs/archive/deprecated_specs/`, `tests/test_menu.gd`, `tests/test_party_room.gd`, `tests/test_pause_podium.gd` | dada/Claude / 2026-12-22 23:15:05+08:00 | 標題底列按鈕 → 三方塊選玩法 → 清單格（地圖縮圖、自訂清單）與播放選項／合作關卡列 → 加入畫面全員準備即開始 → 系列結束後接續下一輪或離開回清單；合作可再玩或下一關；測試全過 |
| T-710 | 首頁不放角色；開始遊戲改為創建房間／加入房間（房間代碼）；創建視窗左勾場景、右勾模式（PO 2026-12-23） | DONE | R2 | T-709 | `scripts/ui/`, `scenes/ui/`, `scripts/systems/party_room.gd`, `scripts/systems/room_service.gd`, `scripts/systems/game_setup.gd`, `scripts/systems/game_session.gd`, `tests/test_menu.gd`, `tests/test_party_room.gd`, `docs/archive/deprecated_specs/` | dada/Claude / 2026-12-23 00:03:08+08:00 | 首頁無角色；兩個選項與代碼輸入框，未連線時明確告知；創建視窗左右勾選、資料驅動、記住上次；離開比賽回到同一房間；測試全過 |
| T-711 | 創建房間取消合作／團隊／混戰三個選項，所有模式併到右邊；混合勾選逐場進行（PO 2026-12-23） | DONE | R2 | T-710 | `scripts/ui/`, `scripts/systems/party_room.gd`, `scripts/systems/room_service.gd`, `scripts/systems/game_setup.gd`, `scripts/systems/game_session.gd`, `tests/test_menu.gd`, `tests/test_party_room.gd` | dada/Claude / 2026-12-23 00:15:27+08:00 | 視窗沒有類型選項；三類模式都能勾、可混勾；混合時逐場結算並接下一場；含合作關卡限 4 人；測試全過 |
| T-712 | 刪除猛攻與守門六關；個人／團隊合併為同一模式，開打時一名玩家為個人賽、多名玩家為團隊賽（PO 2026-12-23） | DONE | R2 | T-711 | `scripts/ui/`, `scripts/systems/party_room.gd`, `scripts/systems/room_service.gd`, `scripts/systems/game_setup.gd`, `scripts/systems/game_session.gd`, `config/arena_modes.json`, `config/playlists/`, `tests/` | dada/Claude / 2026-12-23 00:27:51+08:00 | 六關不再列出；模式不分個人團隊；依真人玩家數選規則；沒有個人版的模式仍分隊並由電腦補人；測試全過 |
| T-719 | 生存測試偶爾回報波次不前進：查明根因並修正測試 | DONE | R1 | T-525 | `tests/test_survival.gd` | dada/Claude / 2026-12-23 20:48:40+08:00 | 說明根因並分清遊戲或測試的問題；`test_survival` 連跑至少 30 次全過 |
| T-720 | 對戰鏡頭再拉遠一點（PO 2026-12-23） | DONE | R1 | T-712 | `config/feel_config.tres`, `config/po_feel.json`, `scripts/systems/group_camera.gd` | dada/Claude / 2026-12-23 20:55:43+08:00 | 對戰看得到更大範圍；`po_feel.json` 同步 |
| T-798 | **M7 原版對照與調整**：操作方式、HUD 與選單流程 | TODO | R2 | T-298, T-705 | `tools/parity/`, `tests/parity/`, `project.godot`, `scripts/autoload/input_hub.gd`, `scenes/ui/`, `scripts/ui/`, `scenes/main_graybox.tscn` | - | 依 `docs/parity/PLAN.md` §11 比較鍵盤與手把的操作規則、血條與倒數顯示、開始一局所需的按鍵次數（選單流程依 PO 2026-12-23 改為房間制，見 T-710，差異直接記入 `waived`），並重跑舊項目。FAIL 修正或依 `docs/parity/PLAN.md` §4 記入 `waived`，新手感參數加進調整室，不等 PO 確認 |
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
