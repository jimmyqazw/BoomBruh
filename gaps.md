# gaps.md — 全專案里程碑拆解與多 Agent 原子任務看板

Archived DONE: T-001, T-002, T-003, T-004, T-005, T-006, T-007, T-008, T-009, T-010, T-011, T-099, T-100, T-101, T-102, T-103, T-104, T-105, T-106, T-107, T-199, T-200, T-200a, T-200b, T-201, T-202, T-203, T-204, T-205, T-206, T-207, T-298, T-299, T-301, T-302, T-303, T-304, T-305, T-306, T-307, T-398, T-399, T-401, T-402, T-403, T-404, T-405, T-406, T-407, T-498, T-499, T-601, T-602, T-603, T-604, T-605, T-698, T-699, T-501, T-502, T-502a, T-502b, T-502c, T-502d, T-502e, T-502f, T-510, T-511, T-512, T-513, T-514, T-515, T-516, T-517, T-518, T-503, T-504, T-520, T-521, T-505, T-506, T-522, T-598, T-599, T-523, T-524, T-525, T-526, T-527, T-700, T-701, T-702, T-703, T-704, T-705, T-706, T-707, T-708, T-709, T-710, T-711, T-712, T-713, T-714, T-715, T-716, T-717, T-718, T-719, T-720, T-721, T-722, T-723, T-724, T-725, T-726, T-727, T-728, T-729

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

- 已完成的 15 筆（`T-700` 至 `T-714`）因超過 15 筆上限，於 2026-12-23 封存至 `docs/archive/gaps_M7.md`；`T-715` 至 `T-729` 於 2026-12-24 封存至同一檔；`T-798`、`T-799` 尚未完成。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-730 | 線上自己的角色先在本機移動、再修正到伺服器位置；掉包時短暫推算的緩衝（PO 2026-12-24） | DONE | R1 | T-729 | `scripts/net/`, `scripts/characters/spaz_body.gd`, `tests/` | dada/Claude / 2026-12-24 13:58:40+08:00 | 線上推搖桿與跳躍立即看到自己移動；被打、昏迷、被抓時平順交回伺服器畫面；掉一個封包不再讓所有人延後數十秒；伺服器仍決定所有命中與結果 |
| T-731 | 線上炸彈立即出現與丟出、命中回饋提早、狀態每秒 60 次、開局不卡頓、放寬掉線判定（PO 2026-12-24） | DONE | R1 | T-730 | `scripts/net/`, `scripts/components/carry_comp.gd`, `scripts/systems/`, `tests/` | dada/Claude / 2026-12-24 14:35:45+08:00 | 按下炸彈與丟出立即看到；與自己有關的命中與爆炸消息到就播；開局伺服器無明顯卡頓；短暫斷訊 20 秒內不算離開；伺服器仍決定所有結果 |
| T-732 | 修正藍牙耳機通話模式下音效與音樂全部無聲（PO 2026-12-24） | DONE | R1 | T-731 | `scripts/systems/audio_manager.gd`, `tests/test_match_sound.gd` | dada/Claude / 2026-12-24 15:06:04+08:00 | 輸出取樣率 16000 Hz 時音效與音樂正常；一般取樣率聲音不變 |
| T-733 | 斷線後有 60 秒可連回原本的比賽（PO 2026-12-24） | DONE | R1 | T-732 | `scripts/net/`, `tests/net_probe.gd`, `tests/test_net_rooms.gd`, `tests/test_online_menu.gd` | dada/Claude / 2026-12-24 16:04:49+08:00 | 線路中斷 10、25、50 秒後恢復，玩家回到同一場比賽且補齊訊息；超過 60 秒由電腦接手 |
| T-734 | 一台伺服器同時主持很多房間，數量依機器自動決定（PO 2026-12-24） | DONE | R1 | T-733 | `scripts/net/net_lobby.gd`, `scripts/net/net_server.gd`, `tools/deploy/`, `tests/net_crowd.*`, `tests/test_net_rooms.gd` | dada/Claude / 2026-12-24 16:25:17+08:00 | 部署不必指定房間數；多個房間同時比賽都維持每秒 120 步 |
| T-735 | 高延遲下自己丟的炸彈拋物線不再被往回拉；機房延遲量測工具（PO 2026-12-24） | DONE | R1 | T-734 | `scripts/net/net_toss.gd`, `scripts/net/net_lead.gd`, `scripts/net/net_client.gd`, `tools/deploy/`, `tests/test_net.gd` | dada/Claude / 2026-12-24 17:46:13+08:00 | 200 ms、丟包 10% 時，未撞到東西的炸彈飛行速度與伺服器一致 |
| T-736 | 依玩家看到的畫面判定出拳與抓人、炸彈往前推算、降低連線流量（PO 2026-12-24） | DONE | R2 | T-735 | `scripts/net/`, `scripts/characters/spaz_body.gd`, `scripts/components/punch_comp.gd`, `scripts/components/carry_comp.gd`, `tests/net_probe.gd`, `tests/test_net.gd` | dada/Claude / 2026-12-24 18:18:40+08:00 | 高延遲玩家出拳與抓人更常打中；炸彈弧線更順；每位玩家的流量減少一半以上 |
| T-737 | 鏡頭專注在自己的角色，遠近不變（PO 2026-12-24） | DONE | R1 | T-736 | `scripts/systems/group_camera.gd`, `scripts/net/net_client.gd`, `scripts/resources/feel_config.gd`, `config/feel_config.tres`, `config/po_feel.json`, `tests/test_m6_camera.gd`, `tests/parity/feel_lab.gd` | dada/Claude / 2026-12-24 18:47:32+08:00 | 線上對戰時自己的角色在畫面中央附近，畫面大小與之前相同 |
| T-738 | 線上回朔：被打順接、旁人推得動、拿旗同速、跑步更準；互抓不再飛天（PO 2026-12-25） | DONE | R2 | T-737 | `scripts/net/`, `scripts/characters/spaz_body.gd`, `scripts/components/carry_comp.gd`, `tests/net_feel*`, `tests/test_online_menu.gd`, `tests/test_m1_carry.gd` | dada/Claude / 2026-12-25 00:35:00+08:00 | 同一套量測下，拿旗、跑步、互打的頓挫與拉回明顯減少；兩人互抓互丟不能一起飛高；伺服器仍決定所有結果 |
| T-739 | 丟包率顯示開關、抖動緩衝、起跳被拒造成的回朔、回朔原因調查（PO 2026-12-25） | DONE | R2 | T-738 | `scripts/net/`, `scripts/ui/latency_label.gd`, `scripts/ui/pause_settings.gd`, `scripts/systems/game_settings.gd`, `tests/net_feel.gd`, `tests/net_crowd.gd`, `tests/test_net.gd`, `tests/test_pause_podium.gd` | dada/Claude / 2026-12-25 01:36:00+08:00 | 設定可開丟包率並顯示在左下角；同一條抖動線路上自己的角色偏差減少一半以上；伺服器仍決定所有結果 |
| T-740 | 連線量測規格修訂：依專案實際能量到的數值增刪（PO 2026-12-26） | DONE | R1 | T-739 | `docs/net_metrics/` | dada/Claude / 2026-12-26 01:09:13+08:00 | 每個保留欄位標明收集層級、現況與程式位置；刪除的欄位都有原因；公式不引用已刪除的欄位 |
| T-741 | 每場級連線量測：伺服器、大廳與玩家端收集，彙整報表（PO 2026-12-26） | DONE | R2 | T-740 | `scripts/net/`, `scripts/components/punch_comp.gd`, `scripts/components/carry_comp.gd`, `scripts/characters/spaz_body.gd`, `scripts/systems/game_settings.gd`, `scripts/ui/pause_settings.gd`, `scripts/ui/main_menu.gd`, `tests/test_net_metrics.*`, `tests/test_pause_podium.gd`, `tests/net_probe.gd`, `tools/net_report.py`, `tools/deploy/`, `docs/net_metrics/` | dada/Claude / 2026-12-26 01:40:28+08:00 | 規格 v2 的每場欄位都由真實比賽寫出並能算成報表；玩家未同意時不送出任何資料；不改變任何遊戲結果 |
| T-742 | 對戰伺服器部署到阿里雲（PO 2026-12-26） | DONE | R1 | T-741 | `tools/deploy/` | dada/Claude / 2026-12-26 18:39:08+08:00 | 用 Workbench CLI 安裝到既有的阿里雲機器，兩個自動玩家連線測試通過 |
| T-743 | 比賽錄製與玩家端逐幀數據，資料不自動刪除（PO 2026-12-26） | IN_PROGRESS | R2 | T-741, T-742 | `scripts/net/`, `scripts/systems/game_settings.gd`, `scripts/ui/pause_settings.gd`, `scripts/ui/main_menu.gd`, `tests/`, `tools/net_tape.sh`, `tools/deploy/`, `docs/net_metrics/` | dada/Claude / 2026-12-26 19:20:00+08:00 | 每場一個錄影檔，可轉 CSV、重現線路與重跑；同意分享的玩家另送畫面與操作紀錄 |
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
| T-905 | 線上對戰原型：物理與規則全在獨立伺服器，客戶端只送按鍵並顯示（PO 2026-12-23 指令） | DONE | R2 | T-713 | `scripts/net/`, `scenes/net/`, `tests/test_net.*`, `tests/net_probe.*` | dada/Claude / 2026-12-23 19:04:04+08:00 | 一台伺服器加兩個客戶端同場對戰；兩端看到的狀態一致；客戶端不能決定位置、命中與比分；80 ms 延遲與 3% 掉包仍可玩 |
| T-998 | **M9 原版對照回歸**：確認原創內容未意外改變既有手感 | BLOCKED | R2 | T-902, T-903, T-904 | `tools/parity/`, `tests/parity/`, `config/` | 等待 PO 指令 | 依 `docs/parity/PLAN.md` §11，未刻意改動的項目仍符合原版或 PO 指定值，刻意改動的項目寫入 `waived` 並記錄原因 |
| T-999 | **M9 原創版本深度審查**：原創版本全系統回歸壓測與封存 | BLOCKED | M-GATE | T-998 | 全專案 + `docs/archive/` | 等待 PO 指令 | 確認原創功能與既有底座完美相容、通過效能/延遲/衝突審查並打上 PO 原創版本 Tag |
