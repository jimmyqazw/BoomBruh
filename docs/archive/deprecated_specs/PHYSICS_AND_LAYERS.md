# PHYSICS_AND_LAYERS.md — Jolt 物理與碰撞標準

## 1. 空間與比例標準
- 統一比例：`1 Godot unit = 1 meter`。
- 標準角色身高：`1.6m`，標準炸彈直徑：`0.45m`。
- 角色正面一律朝向 `-Z`（符合 Godot `look_at()` 預設）。

## 2. 3D 碰撞層鎖定表（嚴禁任意更改）
| Layer | 名稱 | 用途 |
| :--- | :--- | :--- |
| 1 | `world_solid` | 競技場地板、牆壁、不可破壞障礙物 |
| 2 | `world_hazard` | 場外掉落死亡區、岩漿、陷阱 Area3D |
| 3 | `character_body` | 角色主控制膠囊體／核心剛體 |
| 4 | `character_ragdoll` | 角色布娃娃肢體（避免與自身碰撞抖動） |
| 5 | `bomb_body` | 炸彈本體剛體 |
| 6 | `explosion_area` | 爆炸衝擊波偵測範圍 Area3D |
| 7 | `pickup_item` | 可撿取道具、增益箱 |
| 8 | `camera_blocker` | 鏡頭防穿牆阻擋（若有需要） |

## 3. Jolt Physics 避坑鐵律
- **禁止非等比縮放碰撞體**：所有 `CollisionShape3D` 與其父級物理節點的 `scale` 必須維持 `(1, 1, 1)`，調整大小一律修改 Shape 的 `radius` / `size` / `height`。
- **Area3D 偵測靜態地形**：專案設定中 `physics/jolt_physics_3d/simulation/areas_detect_static_bodies` 需保持開啟（若需製作接觸地面觸發的黏性彈或地雷）。
- **爆炸擊飛規範**：
  - 爆炸推力需依距離做線性或曲線衰減，並額外加上「向上仰角分量（Upward Lift）」以製造 BombSquad 式的拋物線飛出場外效果。
  - 爆炸瞬間切換目標角色為受擊暈眩／Ragdoll 狀態，倒地冷卻後自動執行彈性起身。