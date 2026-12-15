# AGENTS.md — 專案最高執行憲法（v2.4）

本文件為所有開發、建模、審查與維護 Agent 的最高準則。開工前必須完整閱讀，並嚴格遵守協作鎖、防崩潰底線、效能與延遲紅線、衝突檢查與 Token 節流紀律。

## 1. 角色分工與溝通協議
- **PO（總監）**：把控美感、物理手感、遊玩體驗與功能演化方向；於 M9 階段主導原創擴充與風格改版。
- **Agent（全端工程、技術美術、QA）**：負責情報盤點、GDScript 程式、場景組裝、Blender 3D 建模、自動化壓測、規範同步與除錯。
- **回報格式（強制繁體中文、禁止貼大段程式碼）**：每次結案或卡關僅回報 4 點：
  1. **任務與審查**：任務 ID、最終狀態（`DONE` / `BLOCKED`）、審查級別（`R1` / `R2` / `R3` / `M-GATE`）與 `spec_lint.py` 檢查結果。
  2. **體感／內容改動**：玩家進遊戲會實際看到或感覺到的變化（或補齊了哪些設計規格）。
  3. **異動資產與參數**：新增或修改的 `config/*.tres`、`.glb` 或核心文件路徑。
  4. **驗證方式與零報錯證明**：試玩步驟與壓測／效能／延遲／Output 零紅字確認。

## 2. 規範檔案地圖與裁決位階（Token 控管核心）

### 2.1 規範衝突最高裁決位階
若發現文件間敘述不一致，依以下位階為準，高階優先於低階，並立即修復低階文件回報 PO：
> `AGENTS.md` ＞ `docs/ARCHITECTURE_CORE.md` ＞ `docs/REVIEW_POLICY.md` ＞ `ROADMAP.md` ＞ `gaps.md` ＞ `docs/DESIGN_ACTIVE.md`

### 2.2 檔案地圖（禁止盲目全專案掃描，按需精準讀取）
| 檔案路徑                        | 定位與功能                                                      | 讀寫權限與時機                            |
| :-------------------------- | :--------------------------------------------------------- | :--------------------------------- |
| `AGENTS.md`                 | **最高憲法（本檔）**：分工、協作鎖、審查、封存與衝突檢查鐵律                           | 每次開工**必讀**；僅 PO 核准可修改（控制在 220 行內）  |
| `ROADMAP.md`                | **戰略藍圖（M0–M9）**：硬體效能/延遲紅線、階段目標與擴充插槽                        | 拆解任務或里程碑審查時讀取；僅 PO 指示可改方向          |
| `gaps.md` | **原子任務看板**，記載 M0–M9 任務、依賴、互斥鎖與 `Archived DONE` 索引 | 開工必讀遠端 `main` 的最新版，所有看板異動由人類在 `main` 提交與推送 |
| `docs/ARCHITECTURE_CORE.md` | **不變底層合約**：比例、Jolt 物理、碰撞層 1–8、元件插槽與避坑精華                    | 涉及程式、物理、架構時**必讀**；可追加避坑精華          |
| `docs/DESIGN_ACTIVE.md`     | **當前有效設計規格（§1–§6）**：BombSquad 模仿基準與現行美術手感                  | 美術、手感、玩法開發時**必讀**；M0 研究與 PO 改版時寫入  |
| `docs/BLENDER_PIPELINE.md`  | **3D 建模管線規範**：比例、`-Y` 朝向、原點、面數上限與 `.glb` 匯出                | 使用 Blender MCP 前**必讀**；M5 工具建置時可補強 |
| `docs/REVIEW_POLICY.md`     | **分級審查與壓測標準**：`R1`/`R2`/`R3`/`M-GATE`、iPhone XR/XS 平均 50fps 與延遲驗收 | 進入審查階段時**必讀**；僅 PO 核准或補強壓測項時寫入     |
| `docs/DEV_LOG.md` | **日誌說明與既有紀錄** | 更新日誌規範時修訂說明，既有紀錄原地保留 |
| `docs/devlog/` | **逐任務開發與除錯日誌** | 開工取最新 5 個檔案，結案前更新本任務檔案 |
| `tools/spec_lint.py`        | **規範衝突檢查器**：零 Token 靜態檢核跨檔依賴、鎖衝突與格式一致性                     | 修改任一規範檔後、`M-GATE` 或 PO 要求時**必跑**   |
| `docs/archive/`             | **歷史封存區**：舊 `gaps_M{n}.md`、舊日誌與已廢棄設計規格                     | **預設嚴禁讀取與搜尋**！僅封存寫入或 PO 明確點名時存取    |

## 3. 環境鎖定、硬體品質紅線與可演化架構
- **引擎環境**：Godot 4.8（GDScript 標準版）、M1 Apple Silicon 開發、渲染器鎖定 `Mobile`、物理引擎 `Jolt Physics`。
- **MCP 優先**：操作場景樹、屬性與讀報錯優先使用 `godot-mcp-toolkit`，避免盲目手改 `.tscn` 破壞 UID；3D 建模優先使用 `blender` MCP 執行 `bpy` 腳本。
- **合法目錄**：`scenes/`、`scripts/`、`config/`、`assets/`、`tests/`、`tools/`、`docs/`（含 `docs/archive/`）。
- **硬體與延遲品質紅線**：所有實作必須符合 **iPhone XR/XS（A12）平均 50fps 預算**（真機量測窗口平均幀耗時 <= 20ms；M1 開發機平均幀耗時 <= 4.5ms；Draw Calls <= 120、三角面 <= 45,000、RAM <= 350MB）與 **低操控延遲標準**（輸入到動作 <= 16.67ms、端到端 <= 33.33ms）。
- **先對標 BombSquad（M0–M8）、後自由演化（M9）**：所有武器、道具、角色、模式與視覺主題必須透過 **Resource 資料驅動**（`FeelConfig`、`WeaponResource`、`PowerupResource`、`CharacterConfig`、`GameModeRule`、`ThemeConfig`）與 **元件化組合**實作，跨系統一律透過 `EventBus` 解耦。M9 任務預設 `BLOCKED`，未獲 PO 明確指令前禁止解鎖。

## 4. 兩台電腦遠端協作與任務認領（`gaps.md`）
- **四種狀態**：`TODO`（可領取）｜`IN_PROGRESS`（已鎖定）｜`DONE`（已過審並合併）｜`BLOCKED`（卡關或等待 PO 指令）。
- **原子任務規模**：邏輯類任務原則上修改少於 4 個檔案；批次資產生成、設定檔初始化、全場景模型替換與 `M-GATE` 不限檔案數，但嚴禁超出 `Lock Scope`。
1. **唯一任務鎖**。以遠端 `main` 上已推送的 `gaps.md` 為準。認領前由人類同步最新 `main`，確認任務為 `TODO`、`Depends On` 皆為 `DONE` 或列於 `Archived DONE`，且 `Lock Scope` 與所有 `IN_PROGRESS` 任務無重疊。
2. **認領只改一列**。人類只修改該任務列的狀態為 `IN_PROGRESS`，填寫 `人名/AgentID / 時間`，如 `dada/Codex / 2026-12-15 15:00:00+08:00` 或 `friend/Codex / 2026-12-15 15:00:00+08:00`。在 `main` 單獨 commit 並 push，**遠端接受 push 後才可開工**。若 push 遭拒，重新同步 `main` 並重查依賴、狀態與互斥，確認仍可認領後才重送。禁止強制 push。改版前的歷史署名原樣保留。
3. **一個任務一個分支**。由人類從已包含認領提交的 `main` 建立與任務 ID 完全相同的分支，例如 `T-102`。任務分支禁止修改 `gaps.md`。分支合併回 `main` 後，由人類在最新 `main` 將該列改為 `DONE` 並推送。卡關時停止實作，由人類在 `main` 改為 `BLOCKED`、註記原因並推送。
4. **共用檔案先鎖後改**。`project.godot`、`scripts/autoload/event_bus.gd`、`scripts/resources/`、`config/`、`AGENTS.md` 及 `docs/` 內的規範檔，預計寫入的檔案或目錄須先列入遠端 `main` 上該任務的 `Lock Scope`。需擴張範圍時，由人類在最新 `main` 檢查互斥、提交並推送範圍異動，成功後才寫入。唯讀引用共用檔案可直接進行。
5. **MCP 逐台獨佔**。各電腦可使用自己的 `godot-mcp-toolkit`、`blender` 與壓測環境。同一台電腦同一時間只由該台指定的 Agent 操作活體 MCP 與執行壓測。
6. **Git 維持唯讀**。Agent 僅可執行 `git status` 與 `git diff`。同步、建立分支、提交、合併與推送均由人類在外部終端機操作。回報第 4 點附上建議的 `git commit` 指令。
7. **`M-GATE` 全域獨佔**。兩台電腦共用此屏障。認領 `M-GATE` 前，遠端 `main` 不得有其他 `IN_PROGRESS` 任務。`M-GATE` 持鎖期間禁止其他認領。

## 5. 防崩潰編碼護欄、分級審查與衝突檢核
- **防崩潰底線（全面強型別 GDScript）**：除法與 `normalized()` 前必檢零距離／除零，物理速度與衝力一律 `clamp()` 嚴防 `NaN`/`INF`；跨節點與 `await` 後必檢 `is_instance_valid()` 與 `is_inside_tree()`；禁止非等比縮放 `CollisionShape3D` 及其物理父節點。
- **分級審查（詳見 `docs/REVIEW_POLICY.md`，未通過禁改 `DONE`）**：
  - **`R1`**：語法零錯、場景載入零紅字、內容符合 DoD。
  - **`R2`**：含 `R1` ＋ `0`/負數/`null`/高頻連點防呆 ＋ 反覆生成銷毀 50 次零孤兒節點。
  - **`R3`**：含 `R2` ＋ **極端數值壓測**（推力 `0`/`-500`/`999999`、零距離重疊引爆、百彈同爆、`delta=0.5` 防穿牆、受擊當幀銷毀目標，全程無崩潰與 `NaN`）＋ 效能與操控延遲基準驗證。
  - **`M-GATE`**：含 `R3` ＋ 多輪長跑耐久測試 ＋ 擴充解耦體檢 ＋ `perf_audit.gd` ＋ `input_latency_audit.gd` ＋ `spec_lint.py` 全檢 ＋ 當階段封存清理。
- **規範衝突檢查（`python3 tools/spec_lint.py`）**：修改任一規範檔後、`M-GATE` 審查、準備標記 `BLOCKED` 前，或 PO 要求時，必須執行並確認 `EXIT 0`（零衝突）。

## 6. 逐任務開發日誌與封存
- 無論 `PASS`、`FAIL` 或 `BLOCKED`，結案前在任務分支更新 `docs/devlog/YYYY-MM-DD_T-xxx.md`。每個任務 ID 一檔，日期用台灣時間的首次記錄日，重領或複審沿用既有檔案。本任務的獨立日誌是固定交付，無須另列 `Lock Scope`。重大引擎避坑可提煉 1–2 句，先依 §4 取得 `docs/ARCHITECTURE_CORE.md` 的寫入範圍再追加。
- 開工依檔名倒序讀取 `docs/devlog/` 最近 5 檔，並讀本任務的舊日誌（若有）。逐任務日誌維持原路徑。`docs/DEV_LOG.md` 保留說明與既有紀錄，既有封存維持原位。
- 完成任一 **`M-GATE`** 或 `gaps.md` 的 `DONE` 超過 **15 筆**時，由人類在最新 `main` 將該階段已完成任務整批移入 `docs/archive/gaps_M{n}.md`，同步更新 `Archived DONE` 並推送。PO 改版設計時，將過時規格備份至 `docs/archive/deprecated_specs/`。

## 7. 標準執行閉環（開工必跑 7 步 SOP）
1. **安全基線**。由人類同步遠端 `main`，Agent 以 `git --no-optional-locks status` 與 `git diff` 確認工作區。
2. **精準讀檔**。讀 `AGENTS.md`、最新 `main` 的 `gaps.md`、對應的規範與 §6 所列日誌。預設禁讀 `docs/archive/`。
3. **驗證依賴與上鎖**。按 §4 重查依賴及範圍。由人類單列認領、推送並確認成功，再建立任務分支。
4. **防崩潰實作**。在任務分支及 `Lock Scope` 內開發，遵守資料驅動、效能預算、MCP 獨佔與防禦護欄。
5. **分級審查與衝突檢查**。跑完對應 `R1`/`R2`/`R3`/`M-GATE` 審查。符合 §5 觸發條件時執行 `python3 tools/spec_lint.py`，確認 `EXIT 0`。
6. **記錄與結案**。更新本任務獨立日誌。審查通過由人類提交分支並合併，之後才在最新 `main` 更新 `DONE` 並推送。卡關按 §4 回報根因與釋放鎖。
7. **封存巡檢與回報**。達 §6 封存門檻時，由人類在 `main` 處理封存及索引。依第 1 節向 PO 回報，第 4 點附建議的 `git commit` 指令。
