# DEV_LOG.md — 開發與除錯日誌

> **寫入規範**：每次執行任務無論 `PASS`、`FAIL` 或 `BLOCKED`，都必須在**最上方**新增一筆紀錄。
> **封存規範**：當本檔紀錄超過 **15 筆**時，將最舊的 10 筆剪下並歸檔至 `docs/archive/devlog_NNN.md`（編號依序遞增），僅保留最新 5 筆供後續 Agent 參考避坑。

---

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

### [2026-12-15 02:21] Task: T-005 | Agent: Codex-005 | Result: PASS (R1)
- **實際改動**：完成 `DESIGN_ACTIVE.md` §2 的五種炸彈與連鎖、九種原版道具、冰凍碎裂門檻及一般角色基準。標示速度靴與特殊職業屬性為本專案擴充，原版預設權重為零。
- **驗證**：依 Ballistica `v1.8.7` 的 Bomb、PropNode、Spaz 與 Powerup 原始碼交叉核對，§2 之外位元組一致。R1 文件審查通過，`spec_lint.py` 為 `EXIT 0`，`git diff --check` 通過。

### [2026-12-15 01:50] Task: T-004 | Agent: Codex-T004 | Result: PASS (R1)
- **實際改動**：補全 `docs/DESIGN_ACTIVE.md` §1 的四鍵與奔跑、滑步轉向、跳躍、輕拳／重拳、抓取甩彈、HP／暈眩、彈性起身與場外死亡規格。§2–§6 無差異。
- **資料基準**：交叉查閱 Ballistica `v1.8.7` C++ 與公開 `main` Python 規則。原版的暈眩使用剩餘計數，M1 沿用看板要求的 Stun 閾值累積。將跳高、加速度等 Godot 數值明列為灰盒校準起點。
- **驗證**：以 8 ms 原版步長複算出拳、抓取、跳躍與暈眩時間，核對數值與章節範圍，`spec_lint.py` 回傳 `EXIT 0`（零錯誤、零警告）。本輪為文件審查，未啟動遊戲、活體 MCP 或執行 Git 提交。

### [2026-12-15 01:47] Task: T-009 | Agent: Codex-T009 | Result: PASS (R2)
- **實際改動**：補齊 `scenes/`、`assets/`、`scripts/autoload/`，註冊強型別 `EventBus`。核心訊號涵蓋爆炸、受擊、場外掉落、道具拾取與回合結束。核對 Mobile、Jolt 與碰撞層 1–8，關閉自動回退至 OpenGL 相容模式。
- **引擎避坑**：Godot 4.8 的 Jolt 預設依碰撞遮罩偵測 `Area3D` 與靜態剛體的重疊，舊 `areas_detect_static_bodies` 自 4.5 移除。已同步修訂架構規範與看板驗收條件。
- **驗證**：Godot 4.8 Headless 編譯與場景執行零報錯。驗證五項訊號、無效資料、靜態剛體碰撞遮罩、50 ms 內連發 30 次及 50 輪生成銷毀，孤兒節點增量為 0。MCP 本機連線受沙箱限制，編輯器匯入曾回報 macOS 系統 CA 存取訊息。暫存驗證場景已清除。

### [2026-12-15 00:58] Task: AGENTS-v2.3 | Agent: Codex-Architect | Result: PASS (R1)
- **版控與規範**：PO 已外部完成首次提交並修訂 Git 執行權限。`AGENTS.md` v2.3 第 4、7 節規定 Agent 僅能唯讀執行 `git status` 與 `git diff`。結案或批次完成時，回報第 4 點提供建議的提交指令，由 PO 在外部終端機執行。
- **任務確認**：`T-001` 與 `T-002` 均已標記為 `DONE`。iPhone 7 真機 60fps 效能驗收及留存量測結果已納入 `T-802`。

### [2026-12-14 23:38] Task: AGENTS-v2.2 | Agent: Codex-Architect | Result: BLOCKED
- **修訂內容**：核對根目錄 `AGENTS.md` 已為 PO 核准的 v2.2 正文。第 4 節明列多終端機寫入前重讀、MCP 單埠獨佔及 Git 延遲統一提交，第 7 節已同步執行流程。
- **規範驗證**：R1 文件審查通過。正文共 75 行，低於 220 行上限。`python3 tools/spec_lint.py` 回傳 `EXIT 0`，零錯誤、零警告。
- **提交卡關**：重試 `git init` 時，工作區對 `.git` 回傳 `Operation not permitted`。本地提交存檔點尚未建立。

### [2026-12-14 23:34] Task: T-003 | Agent: Codex-T003 | Result: PASS (R2)
- **實際改動**：新增 `tests/input_latency_audit.gd`。以微秒時間戳記錄每次 InputEventAction 注入，由物理動作回報與 RenderingServer 繪製訊號量測 16.67／33.33 ms 門檻，並輸出 60 Hz 漏鍵率、注入排程延遲與 JSON 結果。正式場景可載入 Probe 量測指定動作。
- **驗證**：Godot 4.8 嚴格編譯與隔離場景驗證零警告、零報錯。120 次 60 Hz 注入零漏鍵，50 ms 內注入 30 次全部收到，故意漏 1/4 次和延遲 45 ms 均正確判為 FAIL。50 輪含按下後銷毀的測試，孤兒節點增量 0。
- **量測限制**：受控場景使用 240 Hz 物理步進驗證成功路徑。Headless 原始設定的獨立範例全收 120 次，最慢物理回應為 21.699 ms，工具正確回報超標。無畫面算繪訊號回歸測試收到 120 筆繪製回報。Mobile 視窗在本工作環境啟動時無法註冊 macOS 應用程式，實際 GPU 提交、iPhone 7 效能與延遲尚未量測。

### [2026-12-14 23:17] Task: T-002 | Agent: Codex-Architect | Result: PASS (R2)
- **實際改動**：建立 `tests/perf_audit.gd` 與 `config/perf_budget.tres`。支援指定場景量測、匯出與重評 JSON、iPhone 7 與 M1 預算，以及可供其他 GDScript 呼叫的評估函式。缺測、超標或無效資料回傳 `FAIL`。
- **引擎避坑**：Godot 4.8 的 Jolt 活躍物件監測固定回傳 0，已改為追蹤場景內活躍剛體及物理骨骼並補記於架構規範。粒子可接入精確計數，預設採發射器容量上界。程序峰值記憶體由場景監測或同次外部測量提供。
- **驗證**：Godot 4.8 編譯及 Headless Jolt 場景量測零報錯。27 個重評案例、7 個命令列失敗路徑、30 次高頻評估與 50 輪節點生成銷毀通過，孤兒節點增量 0。Mobile 的 Metal 與 Vulkan 在本工作環境皆無法啟動，真機與實際 GPU 效能尚未驗收。

### [2026-12-14 22:59] Task: T-001 | Agent: Codex-Architect | Result: PASS (R2)
- **實際改動**：經 PO 授權，將 `project.godot` 的 3D 碰撞層 1–8 對齊 `ARCHITECTURE_CORE.md` §2，並補齊 `.gitignore` 中的生成檔規則。`T-009` 維持 `TODO`，保留其環境與 EventBus 職責。
- **封存**：逐一比對兩份舊規格與八份治理改版前的 Markdown 檔，確認正本均已保存在 `docs/archive/deprecated_specs/` 後移除暫存備份。
- **驗證**：六項靜態檢查回傳 `EXIT 0`，零錯誤、零警告。Godot 4.8 在隔離副本讀取全部八個碰撞層名稱，使用測試專用 CA 憑證設定後零報錯。Git 忽略規則也已在隔離儲存庫驗證。
- **Git 基線**：專案的 `.git` 受工作區寫入權限限制，`git init` 回傳 `Operation not permitted`。首次提交待執行。

### [2026-12-14 22:53] Task: T-001 | Agent: Codex-Architect | Result: BLOCKED
- **實際改動**：以 Python 3 標準函式庫實作六項靜態規範檢查。兩份未登錄的舊規格已移入 `docs/archive/deprecated_specs/`。
- **驗證**：29 個暫存案例與 50 輪建立、執行及清理通過，其中 30 次為高頻執行。循環依賴、互斥鎖與 `M-GATE` 衝突均回傳 `EXIT 1`。碰撞層名稱吻合的暫存副本回傳 `EXIT 0`，零錯誤、零警告。
- **卡關根因**：正式專案的 `project.godot` 缺少 3D 碰撞層 1–8 名稱，Check 5 回傳 8 項錯誤、零警告。該檔屬 `T-009` 的 `Lock Scope`，等待 PO 授權同步。

### [2026-12-14 22:45] Task: INIT | Agent: System-Architect | Result: PASS
- **實際改動**：建立完整專案治理架構（`AGENTS.md`、`ROADMAP.md`、`gaps.md` 及 `docs/` 專責規範文件），置入三大前置審查工具任務（`T-001`～`T-003`）、BombSquad 全要素蒐集任務（`T-004`～`T-008`）與 M0–M9 原子任務看板。
- **經驗與規則**：所有後續開發必須嚴格遵守 `gaps.md` 依賴與互斥鎖規則，任何規範檔修改後必跑 `python3 tools/spec_lint.py`。
