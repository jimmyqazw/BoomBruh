# gaps_M0.md — M0 任務封存

> 封存日期 2026-12-15。共 12 筆，全數 `DONE`。結案紀錄見 `docs/devlog/2026-12-15_T-099.md`。
> T-002 等列保留當時的 iPhone 7 敘述。現行標準為 iPhone XR/XS 平均 50fps，見 `ROADMAP.md`。

## M0 分析與原子任務：三大自動化審查工具、BombSquad 情報蒐集與地基骨架
- **拆解分析**：最優先放置三項零依賴的自動化審查工具任務（`T-001` 規範衝突審查工具、`T-002` iPhone 7 60fps 效能審查工具、`T-003` 操控延遲表現審查工具），搭配可並行的 BombSquad 情報盤點（`T-004`–`T-008`）與 Godot 4.8 專案初始化（`T-009`）。最多可同時容納 5 位 Agent 零衝突開工，最後全數匯流至 `T-099`。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-001 | **【工具 1】建立規範衝突自動審查工具（`spec_lint.py`）** | DONE | R2 | - | `tools/spec_lint.py` | Codex-Architect / 2026-12-14 22:57:23+08:00（PO 核准） | 靜態檢核檔案地圖、DAG 無循環依賴、互斥鎖衝突、章節編號與碰撞層同步，輸出 `EXIT 0/1` 報告 |
| T-002 | **【工具 2】建立 iPhone 7（60fps）效能審查工具與硬體預算檔** | DONE | R2 | - | `tests/perf_audit.gd`, `config/perf_budget.tres`, `docs/ARCHITECTURE_CORE.md` | Codex-Architect / 2026-12-14 23:07:17+08:00 | 定義 iPhone 7（A10/2GB RAM）60fps 預算（幀耗時 <= 16.67ms / M1 等效 <= 4.5ms、Draw Calls <= 120、面數 <= 45k、RAM <= 350MB），支援自動量測輸出 PASS/FAIL |
| T-003 | **【工具 3】建立操控延遲表現審查工具（Input-to-Frame 檢測器）** | DONE | R2 | - | `tests/input_latency_audit.gd` | Codex-T003 / 2026-12-14 23:09:24+08:00 | 注入高精度時間戳輸入事件，量測輸入至物理動作（<= 16.67ms）與畫面呈現（<= 33.33ms）延遲及 60Hz 連點漏鍵率 |
| T-004 | 蒐集 BombSquad 四鍵操作、物理慣性與隱藏手感公式 | DONE | R1 | - | `docs/DESIGN_ACTIVE.md` | Codex-T004 / 2026-12-15 01:42:55+08:00 | 盤點移動慣性、跳躍、速度加成出拳與甩彈公式、雙軌 HP/Stun、Ragdoll 倒地起身規則並寫入 §1 |
| T-005 | 蒐集 BombSquad 全 5 種炸彈與全道具箱互動規則 | DONE | R1 | T-004 | `docs/DESIGN_ACTIVE.md` | Codex-005 / 2026-12-15 02:19:39+08:00 | 盤點標準/冰凍/黏性/觸發/地雷參數，及拳套/護盾/三連/醫療/詛咒箱與冰凍碎裂規則並寫入 §2 |
| T-006 | 蒐集 BombSquad 全 AI 兵種與經典競技場機關特性 | DONE | R1 | T-005 | `docs/DESIGN_ACTIVE.md` | Codex-006 / 2026-12-15 02:21:45+08:00 | 盤點 7 種 Bot 行為邏輯、生成波次與至少 6 張經典地圖地形尺寸、冰面/窄橋/高台特徵並寫入 §3 |
| T-007 | 蒐集 BombSquad 全玩法模式（FFA/團隊/合作）與計分規則 | DONE | R1 | T-006 | `docs/DESIGN_ACTIVE.md` | Codex-007 / 2026-12-15 02:23:45+08:00 | 盤點死鬥、搶旗、山丘、Keep Away、足球/冰球、流星雨、Onslaught、Runaround 規則並寫入 §4 |
| T-008 | 蒐集 BombSquad UI 流程、HUD、鏡頭、特效與音效清單 | DONE | R1 | T-007 | `docs/DESIGN_ACTIVE.md` | Codex-008 / 2026-12-15 02:25:50+08:00 | 盤點選單流程、空間 HUD、群組鏡頭、史詩慢動作、粒子、音效與角色配色清單並寫入 §5 |
| T-009 | 初始化 Godot 4.8 專案結構、碰撞層 1–8 與 EventBus | DONE | R2 | - | `project.godot`, `scripts/autoload/event_bus.gd`, `scripts/autoload/event_bus.gd.uid`, `scenes/.gitkeep`, `assets/.gitkeep`, `docs/ARCHITECTURE_CORE.md` | Codex-T009 / 2026-12-15 01:42:19+08:00 | 鎖定 Mobile 渲染器與 Jolt 物理，核對 Layer 1–8 與核心訊號，驗證 `Area3D` 能依碰撞遮罩偵測靜態剛體 |
| T-010 | 建立全套可擴充 Resource 基底腳本與預設 `.tres` | DONE | R2 | T-009 | `scripts/resources/`, `config/` | Codex-Engineering / 2026-12-15 02:19:09+08:00 | 建立 `FeelConfig`、`WeaponResource`、`PowerupResource`、`CharacterConfig`、`GameModeRule`、`ThemeConfig` |
| T-011 | 建立 Headless 極端數值壓測總控並整合效能／延遲工具 | DONE | R3 | T-002, T-003, T-009, T-010 | `tests/stress_runner.gd`, `tests/test_scene.tscn`, `tests/stress_runner.gd.uid` | Codex-Engineering / 2026-12-15 02:23:30+08:00 | 串接 `perf_audit.gd`、`input_latency_audit.gd` 與極值/`NaN`/孤兒節點檢測，支援單一指令全自動執行 |
| T-099 | **M0 里程碑審查**：三大審查工具驗收、規範零衝突與藍圖總檢 | DONE | M-GATE | T-001, T-008, T-011 | `docs/DESIGN_ACTIVE.md`, `tests/`, `docs/archive/` | Codex-T099 / 2026-12-15 14:30:14+0800（首輪 BLOCKED）；dada/Claude / 2026-12-15 21:10:22+08:00（複審通過，提交 `a2cf682`） | 執行 `spec_lint.py` 零衝突、跑通效能與延遲審查工具、確認 `DESIGN_ACTIVE.md` 齊全並封存 M0 `DONE` 任務 |
