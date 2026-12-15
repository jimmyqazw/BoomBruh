# DEV_LOG.md — 開發與除錯日誌

> 本檔保留日誌說明及協作改版前的既有紀錄。新任務用 `docs/devlog/YYYY-MM-DD_T-xxx.md`，每個任務 ID 一檔，日期採台灣時間首次記錄日。續作、複審或重領更新原檔。
> 開工按檔名倒序讀取 `docs/devlog/` 最近 5 檔及本任務舊日誌（若有）。結案前在任務分支記錄結果、實際改動、驗證與卡關原因。個別日誌固定保留在 `docs/devlog/`，舊封存維持原位。任務看板按 `AGENTS.md` §6 另行封存。

---

### [2026-12-15 14:38] Task: T-099 | Agent: Codex-T099 | Result: BLOCKED (M-GATE)
- **實作與規範**：新增八個活躍 Jolt 剛體的 Mobile 量測場景。壓測加入五輪開局、百彈同幀引爆、結算及清場，同時驗證切換 `ThemeConfig` 與獨立 `WeaponResource`。確認設計 §1–§6 齊全，修正 §3 清單格式與 §6 武器參數歸屬。`spec_lint.py` 六項 `PASS`、`EXIT 0`。
- **壓測通過**：Godot 4.8 的 Headless 與暖機後 Metal 整合壓測皆回傳 0，無引擎錯誤。極值、零距離、當幀銷毀、`delta=0.5`、30 次連發及 50 次生成銷毀皆通過。五輪各 5,050 次命中，節點與孤兒增量 0，清場後靜態記憶體漂移 3,536 B。Metal 整合測試 120 次零漏鍵，動作 0.175 ms、畫面提交 8.199 ms、排程晚到 10.309 ms。先繪製三幀可見物件，再開始量測。
- **卡關根因**：M1 預設 Metal 五秒量測兩次的單幀峰值為 18.857／19.170 ms，上限 4.5 ms。第二次物理 0.470 ms、算繪 1.199 ms、9 次 Draw Calls、1,356 三角面、峰值 RSS 266,780,672 B，重評仍因幀耗時回傳 1。Dummy 音效改測仍為 19.834 ms。獨立原生輸入工具的動作與畫面皆達標且零漏鍵，最後一次的注入排程晚到 23.940 ms，上限 16.667 ms。保持 M0 任務表供複審。
- **複驗**：以 Godot 4.8 在專案根目錄執行 `GODOT_MCP_RUNTIME=0 godot --headless --path . res://tests/test_scene.tscn`。改用 `--disable-vsync --max-fps 0` 取代 `--headless` 可重跑整合畫面延遲。以 `--script res://tests/perf_audit.gd -- --profile m1 --scene res://tests/m0_benchmark.tscn --capture user://m0_samples.json --seconds 5` 搭配 M1 視窗 `--resolution 1334x750 --disable-vsync --max-fps 0` 重測效能。可將同一次 `/usr/bin/time -l` 的峰值 RSS 透過 `--peak-memory-bytes` 傳給 `--samples` 重評。
- **工具判定**：M1 與 iPhone 7 模擬資料在門檻內均回傳 0，16.68 ms 超標資料均回傳 1。專用算繪執行緒診斷曾引發同步警告及結束時引擎錯誤，正式量測使用預設模式。iPhone 7 真機驗收由 `T-802` 執行。

### [2026-12-15 02:30] Task: T-011 | Agent: Codex-Engineering | Result: PASS (R3 Headless)
- **實際改動**：新增 `tests/stress_runner.gd` 與 `tests/test_scene.tscn`。接入兩支審查工具，總表列出 `PASS`、`FAIL` 與 `SKIPPED`，並支援 `--perf-samples=PATH` 重評完整 M1 效能紀錄。
- **驗證**：專案根目錄的 Godot 4.8 Headless 單指令回傳 0，場景執行零報錯。推力 0/-500/999999、零距離、同幀 100 彈（5,050 次命中）、delta=0.5 掃掠與當幀銷毀均通過。30 次高頻與 50 輪生成銷毀通過，孤兒增量 0。8 剛體測試的物理步進峰值 0.445 ms。120 次 60 Hz 輸入皆完成實際位移，最大動作延遲 0.156 ms，零漏鍵。超標紀錄重評正確回傳 1。
- **量測範圍**：效能基準獨立於混沌壓測與暖機統計。Headless 使用低延遲輸入設定驗證試驗場景的移動回呼。畫面呈現、GPU 與程序峰值記憶體需另取得量測資料，真機驗收歸 `T-802`。本批次保留日誌至 `T-099` 統一封存。

### [2026-12-15 02:28] Task: T-008 | Agent: Codex-008 | Result: PASS (R1)
- **實際改動**：完成 `DESIGN_ACTIVE.md` §5 的準備與頒獎流程、雙色 Profile、HUD、群組鏡頭、Epic／Hitstop／震動、Trail3D、特效與聲音清單。標示原版參考及本專案灰盒校準值。
- **驗證**：以 Ballistica `v1.8.7` 介面及 C++ 鏡頭／全局狀態、Godot 4.8 Trail3D 文件核對。§5 之外位元組一致，R1 文件審查通過，`spec_lint.py` 為 `EXIT 0`，`git diff --check` 通過。依 PO 指示暫留日誌，交 T-099 統一封存。

### [2026-12-15 02:25] Task: T-007 | Agent: Codex-007 | Result: PASS (R1)
- **實際改動**：完成 `DESIGN_ACTIVE.md` §4 的對戰與合作計分、時限、重生、物件復位、固定波次及勝負條件。文件明列原版 Football 的達陣旗、Runaround 的防線扣點與原版可選難度。
- **驗證**：核對 Ballistica `v1.8.7` 的模式程式與共用重生函式，複算兩種合作模式固定波次。§4 之外位元組一致，R1 文件審查通過，`spec_lint.py` 為 `EXIT 0`，`git diff --check` 通過。

### [2026-12-15 02:23] Task: T-006 | Agent: Codex-006 | Result: PASS (R1)
- **實際改動**：完成 `DESIGN_ACTIVE.md` §3 的七兵種、目標預測、生成與清波條件、懸崖／敵彈避險，以及六張地圖的原版錨點、盒體、高差與材質。標示重裝對照為帶盾拳手與原版 AI 的避彈限制。
- **驗證**：以 Ballistica `v1.8.7` 的 Bot／Map 與六份 mapdata 複算尺寸和高差。§3 之外位元組一致，R1 文件審查通過，`spec_lint.py` 為 `EXIT 0`，`git diff --check` 通過。

### [2026-12-15 02:23] Task: T-010 | Agent: Codex-Engineering | Result: PASS (R2)
- **實際改動**：新增六個強型別 Resource、其預設 `config/*.tres` 與 Godot UID。灰盒移動起點取現行設計值。爆炸計算檢查零距離與非有限輸入，推力限制為 120。`perf_budget.tres` 位元組相同。
- **驗證**：Godot 4.8 Headless 嚴格編譯及六份資源載入零報錯。0、負值、空參照、非有限值、30 次快速呼叫及 50 輪載入銷毀通過，各輪資源已釋放，孤兒節點增量 0。
