# DEV_LOG.md — 開發與除錯日誌（僅保留最新 15 筆）

> 規範：每次任務執行無論 PASS、FAIL 或 BLOCKED 皆須於「最上方」新增一筆。
> 超過 15 筆時，將最舊的 10 筆移入 `docs/archive/devlog_NNN.md`。

---
### [2026-12-14 21:30] Task: T-103 | Agent: Codex-2 | Result: FAIL
- **嘗試內容**：實作炸彈爆炸 `Area3D` 掃描剛體並施加 `apply_central_impulse`。
- **失敗現象**：極端壓測時，當炸彈與角色座標完全重疊（距離為 0），計算方向向量出現 `NaN`，導致角色瞬間消失且 Jolt 報錯。
- **根因與防呆教訓**：`direction = (target - origin).normalized()` 在零距離會出錯；修正必須先檢查 `length_squared() < 0.0001` 並給予預設向上向量 `Vector3.UP`。
- **後續動作**：已修復並重跑 R3 壓測中。

### [2026-12-14 21:05] Task: T-101 | Agent: Codex-1 | Result: PASS (R1)
- **實際改動**：建立 `scenes/arena_base.tscn` 20x20m 平台與 `y = -10m` 死亡區。
- **審查驗證**：Godot 載入零報錯，角色落地與掉落訊號正常觸發。