# gaps_M1.md — M1 任務封存

> 封存日期 2026-12-16。共 9 筆，全數 `DONE`。結案紀錄見 `docs/devlog/2026-12-16_T-199.md`。

## M1 分析與原子任務：核心物理與灰盒戰鬥閉環
- **拆解分析**：`T-100` 先在 `project.godot` 統一登錄輸入動作，再啟動 `T-101`（場地）與 `T-102`（角色移動）。`T-105`（基礎炸彈）接在場地之後，角色依序完成 `T-103`（HP／Stun）及 `T-106`（舉起甩彈），最後由 `T-107` 整合。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-100 | 在 `project.godot` 一次建立全部已規劃的輸入動作 | DONE | R1 | T-099 | `project.godot` | dada/Codex / 2026-12-15 21:32:16+08:00 | 集中設定 Input Map。涵蓋兩位本地玩家的方向移動、奔跑、跳躍、出拳、抓取／投擲、炸彈，以及已定義的選單確認、返回和暫停動作。逐一確認動作名稱、預設按鍵和玩家鍵位分區，後續任務沿用同一組名稱。 |
| T-101 | 建立灰盒懸浮競技場與場外死亡判定區 | DONE | R1 | T-099, T-100 | `scenes/arenas/arena_graybox.tscn`, `scripts/arenas/hazard_zone.gd`, `scripts/arenas/hazard_zone.gd.uid` | dada/Codex / 2026-12-15 21:37:22+08:00 | Layer 1 平台與 Layer 2 掉落區正常觸發 `EventBus.entity_fell_out` |
| T-102 | 實作角色元件化移動、奔跑慣性與跳躍控制器 | DONE | R2 | T-099, T-100 | `scripts/components/movement_comp.gd`, `scripts/components/movement_comp.gd.uid`, `scenes/characters/player_graybox.tscn`, `tests/test_m1_movement_latency.gd`, `tests/test_m1_movement_latency.gd.uid` | dada/Codex / 2026-12-15 21:44:17+08:00 | 讀 `feel_config.tres`，具微滑步轉向慣性與跳躍手感，通過 `input_latency_audit.gd` <= 16.67ms 檢測 |
| T-103 | 實作雙軌 HP/Stun 系統與 Active Ragdoll 倒地起身 | DONE | R3 | T-102 | `scripts/components/health_comp.gd`, `scripts/components/health_comp.gd.uid`, `scripts/components/ragdoll_comp.gd`, `scripts/components/ragdoll_comp.gd.uid`, `scenes/characters/player_graybox.tscn`, `tests/test_m1_health_ragdoll.gd`, `tests/test_m1_health_ragdoll.gd.uid`, `tests/test_m1_health_ragdoll.tscn` | dada/Codex / 2026-12-15 22:00:08+08:00 | 暈眩值滿切換布娃娃倒地、計時彈性起身，受擊當幀銷毀不崩潰 |
| T-104 | 實作速度加成近戰出拳系統（Punch） | DONE | R3 | T-103 | `scripts/components/punch_comp.gd`, `scripts/components/punch_comp.gd.uid`, `scripts/resources/feel_config.gd`, `config/feel_config.tres`, `scenes/characters/player_graybox.tscn`, `tests/test_m1_punch.gd`, `tests/test_m1_punch.gd.uid`, `tests/test_m1_punch.tscn` | dada/Codex / 2026-12-15 22:15:45+08:00 | 奔跑衝刺出拳推力與暈眩值依速度線性放大，防狂按狀態卡死且通過低延遲檢測 |
| T-105 | 實作基礎炸彈拋射、引信倒數與距離衰減爆炸 | DONE | R3 | T-101 | `scripts/weapons/bomb_base.gd`, `scripts/weapons/bomb_base.gd.uid`, `scenes/weapons/bomb_basic.tscn`, `tests/stress_runner.gd` | dada/Codex / 2026-12-15 21:56:49+08:00 | 具仰角擊飛與距離衰減，通過零距離重疊引爆與 100 顆同爆 `R3` 壓測 |
| T-106 | 實作舉起/投擲系統（炸彈、暈眩敵人）與甩彈動量加成 | DONE | R3 | T-103, T-105 | `scripts/components/carry_comp.gd`, `scripts/components/carry_comp.gd.uid`, `scripts/components/ragdoll_comp.gd`, `scenes/characters/player_graybox.tscn`, `tests/test_m1_carry.gd`, `tests/test_m1_carry.gd.uid`, `tests/test_m1_carry.tscn` | dada/Codex / 2026-12-15 22:25:25+08:00 | 舉起物件隨頭頂同步，移動與旋轉速度疊加投擲初速，抓握目標突被銷毀不報錯 |
| T-107 | 組裝灰盒雙人對戰測試場景與基礎重生閉環 | DONE | R2 | T-101, T-104, T-106 | `scenes/main_graybox.tscn`, `scripts/systems/graybox_loop.gd`, `scripts/systems/graybox_loop.gd.uid`, `project.godot`, `tests/test_m1_graybox_loop.gd`, `tests/test_m1_graybox_loop.gd.uid`, `tests/test_m1_graybox_loop.tscn` | dada/Claude / 2026-12-16 00:42:50+08:00 | 可完整遊玩移動、打拳、丟炸彈炸飛、掉落計分與自動重生 |
| T-199 | **M1 里程碑深度審查**：核心戰鬥極端壓測、延遲檢測與封存 | DONE | M-GATE | T-107 | 全專案（唯讀壓測 + `docs/archive/`）, `gaps.md`, `tests/test_m1_gate_soak.gd`, `tests/test_m1_gate_soak.gd.uid`, `tests/test_m1_gate_soak.tscn`, `tests/m1_gate_chaos.tscn`, `scripts/systems/graybox_loop.gd`, `docs/ARCHITECTURE_CORE.md`（PO 2026-12-16 核准） | dada/Claude / 2026-12-16 01:04:40+08:00 | 通過 5 輪混戰壓測、`perf_audit.gd`、`input_latency_audit.gd` 與 `spec_lint.py`，封存 M1 `DONE` 任務 |
