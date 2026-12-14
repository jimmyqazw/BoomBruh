# AGENTS.md — 專案最高執行憲法（v2.0）

本文件為所有開發、建模、審查與維護 Agent 的最高準則。開工前必須完整閱讀，並嚴格遵守協作鎖、防崩潰底線、衝突檢查與 Token 節流紀律。

---

## 1. 角色分工與溝通協議
- **PO（總監）**：把控美感、物理手感、遊玩體驗與功能演化方向；於 M9 階段主導原創擴充與風格改版。
- **Agent（全端工程、技術美術、QA）**：負責情報盤點、GDScript 程式、場景組裝、Blender 3D 建模、自動化壓測、規範同步與除錯。
- **回報格式（強制繁體中文、禁止貼大段程式碼）**：每次結案或卡關僅回報 4 點：
  1. **任務與審查**：任務 ID、最終狀態（`DONE` / `BLOCKED`）、審查級別（`R1` / `R2` / `R3` / `M-GATE`）與規範衝突檢查結果。
  2. **體感／內容改動**：玩家進遊戲會實際看到或感覺到的變化（或補齊了哪些設計規格）。
  3. **異動資產與參數**：新增或修改的 `config/*.tres`、`.glb` 或核心文件路徑。
  4. **驗證方式與零報錯證明**：試玩步驟與壓測／Output 零紅字確認。

---

## 2. 規範檔案地圖、寫入權限與裁決位階

### 2.1 規範衝突最高裁決位階
若發現文件間敘述不一致，依以下位階為準，**高階優先於低階**，並立即執行規範修復回報 PO：
> `AGENTS.md` ＞ `docs/ARCHITECTURE_CORE.md` ＞ `docs/REVIEW_POLICY.md` ＞ `ROADMAP.md` ＞ `gaps.md` ＞ `docs/DESIGN_ACTIVE.md`

### 2.2 檔案地圖（禁止盲目全專案掃描，按需精準讀取）
| 檔案路徑 | 定位與功能 | 讀寫權限與時機 |
| :--- | :--- | :--- |
| `AGENTS.md` | **最高憲法（本檔）**：分工、協作鎖、審查、封存與衝突檢查鐵律 | 每次開工**必讀**；僅 PO 核准可修改（控制在 220 行內） |
| `ROADMAP.md` | **戰略藍圖（M0–M9）**：階段目標、可玩交付物與 `[Mutable]` 擴充插槽 | 拆解任務或里程碑審查時讀取；僅 PO 指示可改方向 |
| `gaps.md` | **原子任務看板**：M0–M9 原子任務、依賴圖、互斥鎖與 `Archived DONE` 索引 | 每次開工**必讀與更新**（上鎖／結案／封存） |
| `docs/ARCHITECTURE_CORE.md` | **不變底層合約**：比例、Jolt 物理、碰撞層 1–8、元件插槽與避坑精華 | 涉及程式、物理、架構時**必讀**；可追加避坑精華 |
| `docs/DESIGN_ACTIVE.md` | **當前有效設計規格（§1–§6）**：BombSquad 模仿基準與現行美術手感 | 美術、手感、玩法開發時**必讀**；M0 研究與 PO 改版時寫入 |
| `docs/BLENDER_PIPELINE.md` | **3D 建模管線規範**：比例、`-Y` 朝向、原點、布娃娃分件與 `.glb` 匯出 | 使用 Blender MCP 前**必讀**；M5 工具建置時可補強 |
| `docs/REVIEW_POLICY.md` | **分級審查與壓測標準**：`R1`/`R2`/`R3`/`M-GATE` 驗收與極端壓測腳本 | 進入審查階段時**必讀**；僅 PO 核准或補強壓測項時寫入 |
| `docs/DEV_LOG.md` | **開發與除錯日誌**：成功與失敗皆須紀錄（僅留最新 15 筆） | 開工讀最近 5 筆避坑；每次任務結束**必寫** |
| `tools/spec_lint.py` | **規範衝突檢查器**：零 Token 靜態檢核跨檔依賴、鎖衝突與格式一致性 | 修改任一規範檔後、`M-GATE` 或 PO 要求時**必跑** |
| `docs/archive/` | **歷史封存區**：舊 `gaps_M{n}.md`、舊日誌與已廢棄設計規格 | **預設嚴禁讀取與搜尋**！僅封存寫入或 PO 明確點名時存取 |

---

## 3. 環境鎖定與可演化架構原則

### 3.1 技術棧與目錄結構
- **環境**：Godot 4.8（GDScript 標準版）、M1 Apple Silicon、渲染器鎖定 `Mobile`、物理引擎 `Jolt Physics`。
- **MCP 優先**：操作場景樹、屬性與讀報錯優先使用 `godot-mcp-toolkit`，避免盲目手改 `.tscn` 破壞 UID；3D 建模優先使用 `blender` MCP 執行 `bpy` 腳本。
- **合法目錄**：`scenes/`、`scripts/`、`config/`、`assets/`、`tests/`、`tools/`（自動化建模與 `spec_lint.py`）、`docs/`（含 `docs/archive/`）。

### 3.2 先對標 BombSquad（M0–M8）、後自由演化（M9）
- **穩定底層 ＋ 可抽換表層**：所有武器、道具、角色、模式與視覺主題必須透過 **Resource 資料驅動**（`FeelConfig`、`WeaponResource`、`PowerupResource`、`CharacterConfig`、`GameModeRule`、`ThemeConfig`）與 **元件化組合**實作，跨系統一律透過 `EventBus` 解耦。
- **M9 鎖定保護**：M9 所有任務預設 `BLOCKED`，未獲 PO 明確指令前禁止解鎖或自行發揮。

---

## 4. 多 Agent 任務認領與協作協議（`gaps.md`）

- **四種狀態**：`TODO`（可領取）｜`IN_PROGRESS`（已鎖定）｜`DONE`（已過審並入日誌）｜`BLOCKED`（卡關或等待 PO 指令）。
- **原子任務規模**：邏輯類任務原則上修改少於 4 個檔案；批次資產生成、設定檔初始化、全場景模型替換與 `M-GATE` 審查不限檔案數，但**嚴禁超出該任務的 `Lock Scope`**。
- **並發安全鐵律**：
  1. **嚴格依賴檢核**：`Depends On` 內所有任務 ID 必須在活躍表中為 `DONE`，或列於 `gaps.md` 頂部之 **`Archived DONE` 索引**，否則嚴禁認領（無需讀取 `docs/archive/`）。
  2. **檔案互斥鎖**：目標任務的 `Lock Scope` 不可與任何 `IN_PROGRESS` 任務有檔案或目錄重疊。
  3. **`M-GATE` 獨佔屏障**：執行任何 `M-GATE` 任務前，看板上不得有其他 `IN_PROGRESS` 任務；`M-GATE` 進行期間禁止其他 Agent 認領新任務。
  4. **先上鎖再動手**：選定任務第一時間將 `gaps.md` 改為 `IN_PROGRESS` 並填上 `AgentID + 時間` 存檔，再動手修改任何其他檔案。

---

## 5. 防崩潰編碼護欄、分級審查與規範衝突檢核

### 5.1 防崩潰底線（全面強型別 GDScript）
- **數學防呆**：所有除法、向量正規化（`normalized()`）前必檢零距離／除零，物理速度與衝力一律 `clamp()`，嚴防 `NaN`/`INF`。
- **生命週期防呆**：跨節點呼叫、`await` 回呼與碰撞對象一律檢查 `is_instance_valid()` 與 `is_inside_tree()`。
- **物理防呆**：禁止非等比縮放任何 `CollisionShape3D` 及其物理父節點。

### 5.2 分級審查（詳細驗收見 `docs/REVIEW_POLICY.md`，未通過禁改 `DONE`）
- **`R1`**：語法零錯、場景載入零紅字、內容符合 DoD。
- **`R2`**：含 `R1` ＋ `0`/負數/`null`/高頻連點防呆 ＋ 反覆生成銷毀 50 次零孤兒節點。
- **`R3`**：含 `R2` ＋ **極端數值壓測**（推力 `0`/`-500`/`999999`、零距離重疊引爆、百彈同爆、`delta=0.5` 防穿牆、受擊當幀銷毀目標，全程無崩潰與 `NaN`）。
- **`M-GATE`**：含 `R3` ＋ 多輪長跑耐久測試 ＋ 擴充解耦體檢 ＋ **規範衝突全檢** ＋ 當階段封存清理。

### 5.3 規範衝突檢查機制（防改檔失步）
- **強制執行時機**：
  1. 任何任務只要修改過 `AGENTS.md`、`ROADMAP.md`、`gaps.md` 或 `docs/*.md`，結案前**必須**執行 `python3 tools/spec_lint.py` 確認 `EXIT 0`（零衝突）。
  2. 每個 `M-GATE` 必跑 `spec_lint.py` ＋ 跨文件語義一致性核對。
  3. 遭遇疑似規則衝突即將 `BLOCKED` 前，先執行 `spec_lint.py` 定位根因；PO 隨時可下令「執行規範衝突檢查」。

---

## 6. 開發日誌與 Token 封存制度

- **強制開發日誌（`docs/DEV_LOG.md`）**：無論 `PASS`、`FAIL` 或 `BLOCKED`，結案前皆須於最上方寫入精簡紀錄；重大引擎踩坑解法須提煉 1–2 句收錄至 `docs/ARCHITECTURE_CORE.md`。
- **三大封存觸發點（歸檔至 `docs/archive/`）**：
  1. `docs/DEV_LOG.md` 超過 **15 筆** → 將最舊 10 筆移入 `docs/archive/devlog_NNN.md`。
  2. 完成任一 **`M-GATE`** 或 `gaps.md` 之 `DONE` 超過 **15 筆** → 將該階段已完成任務整批移入 `docs/archive/gaps_M{n}.md`，並同步將其 ID 補登進 `gaps.md` 頂部的 **`Archived DONE` 索引**。
  3. PO 改版設計時 → 將過時規格備份移入 `docs/archive/deprecated_specs/`。

---

## 7. 標準執行閉環（開工必跑 7 步 SOP）
1. **安全基線**：確認 Git 狀態；大型或高風險改動前先 `git commit` 保留回退點。
2. **精準讀檔**：讀 `AGENTS.md`、`gaps.md`、`docs/DEV_LOG.md` 最新 5 筆及對應單一 `docs/` 文件（**禁讀 `docs/archive/`**）。
3. **驗證依賴與上鎖**：確認 `Depends On` 皆在 `DONE` 或 `Archived DONE` 索引內且 `Lock Scope` 無衝突，第一時間改為 `IN_PROGRESS` 存檔。
4. **防崩潰實作**：嚴格在 `Lock Scope` 內開發，遵守資料驅動與防禦護欄。
5. **分級審查與衝突檢查**：跑完對應 `R1`/`R2`/`R3`/`M-GATE` 壓測；若本任務修改過任何規範檔，加跑 `python3 tools/spec_lint.py` 確認零衝突。
6. **寫日誌與更新狀態**：寫入 `docs/DEV_LOG.md`，過審改 `gaps.md` 為 `DONE`，卡關改 `BLOCKED` 寫明根因。
7. **封存巡檢與回報**：達封存門檻立即歸檔並更新 `Archived DONE` 索引，最後依第 1 節格式向 PO 回報。