# ARCHITECTURE_CORE.md — 不變底層架構與物理合約

> 本文件定義專案的「鋼筋骨架」。無論未來玩法或美術風格如何改版，所有新增功能都必須遵守本合約，確保系統不耦合、不崩潰且滿足 iPhone XR/XS 平均 50fps 預算。

## 1. 空間座標與比例標準
- **比例單位**：`1 Godot unit = 1 meter`。
- **基準尺寸**：標準角色身高 `1.18m`（膠囊半徑 `0.36m`，原版 `0.30m`，PO 於 2026-12-18 指示加大 20% 以貼合模型），標準炸彈直徑 `0.60m`（原版大小，PO 於 2026-12-16 核准，`T-200b` 已套用至灰盒）。重力 `20 m/s²`（`project.godot`）。
- **統一朝向**：所有角色、武器與載具模型正面一律朝向 **`-Z`**（符合 Godot `look_at()` 與物理前進方向）。

## 2. 3D 碰撞層鎖定表（Layer 1–8，嚴禁私自更改）
| Layer | 名稱 | 用途與碰撞對象說明 |
| :--- | :--- | :--- |
| 1 | `world_solid` | 競技場地板、牆壁、固定障礙物（`StaticBody3D`） |
| 2 | `world_hazard` | 場外掉落死亡區、岩漿、電網等環境陷阱（`Area3D`） |
| 3 | `character_body` | 角色主控制剛體／物理膠囊（與 `world_solid`、`character_body`、`bomb_body` 碰撞；角色之間互相阻擋，PO 2026-12-18 指示） |
| 4 | `character_ragdoll` | 角色布娃娃肢體關節（設定互不碰撞，避免自身抖動爆開） |
| 5 | `bomb_body` | 炸彈與可投擲物理道具剛體 |
| 6 | `explosion_area` | 爆炸衝擊波偵測範圍（`Area3D`，僅掃描 Layer 3, 4, 5, 7） |
| 7 | `pickup_item` | 道具箱、增益球（`Area3D` 或輕量剛體） |
| 8 | `camera_blocker` | 鏡頭防穿牆與邊界限制專用層 |

## 3. Jolt Physics 避坑鐵律
1. **禁止非等比縮放碰撞體**：所有 `CollisionShape3D` 及其父級物理節點的 `scale` 必須永遠維持 `Vector3(1, 1, 1)`。調整大小一律修改 Shape 本身的 `radius`、`height` 或 `size`。
2. **Area3D 偵測靜態地形**：Godot 自 4.5 起移除 `physics/jolt_physics_3d/simulation/areas_detect_static_bodies`。Godot 4.8 的 Jolt 預設回報 `Area3D` 與 `StaticBody3D` 的重疊。黏性彈或地雷若需偵測靜態地板，須在 `Area3D` 的碰撞遮罩納入 Layer 1（`world_solid`）。[Godot 遷移說明](https://docs.godotengine.org/en/4.8/tutorials/migrating/upgrading_to_godot_4.5.html)
3. **安全物理衝力公式**：
   - 計算爆炸方向前，必須檢查距離平方 `dist_sq = origin.distance_squared_to(target)`。若 `dist_sq < 0.0001`，強制使用 `Vector3.UP` 作為方向，嚴禁對零向量呼叫 `.normalized()`（會產生 `NaN`）。
   - 所有施加給剛體的脈衝（Impulse）與速度必須經過 `clamp()` 限制最大上限（預設 `MAX_IMPULSE = 120.0`），防止極端參數把角色射出浮點數邊界。

## 4. 可擴充架構模式（先模仿、後自由疊加）
- **元件化實體（Composition over Inheritance）**：角色根節點只負責協調，具體能力拆為獨立子節點元件（`MovementComponent`、`CarryComponent`、`HealthComponent`、`RagdollComponent`、`AbilitySlotComponent`）。未來新增原創技能只需掛載新元件。
- **資料驅動（Resource-Driven）**：
  - `FeelConfig`：存放移動加速度、轉向阻尼、投擲倍率、Hitstop 時長、震動強度。
  - `WeaponResource`：存放炸彈引信秒數、爆炸半徑、推力、仰角係數、特殊狀態效果（冰凍／黏著／連鎖）。
  - `ThemeConfig`：存放環境光、主光源色溫、邊緣光強度、材質調色盤與後期濾鏡。
- **全域事件匯流排（`EventBus`）**：爆炸發生、角色受擊、掉出場外、道具拾取、回合結束一律透過 `EventBus` 發送訊號，UI 與音效系統只監聽訊號，禁止與玩法邏輯互相直接參照。

## 5. 歷史避坑精華（從 DEV_LOG 提煉之永久教訓）
- **[初始化基線]** 任何計時器（`SceneTreeTimer`）或延遲回呼（`await`）恢復執行後，存取任何節點前必須先檢查 `is_instance_valid(node)` 與 `is_inside_tree()`。
- Godot 4.8 的 Jolt `get_process_info()` 固定回傳 0。效能審查須以場景內未凍結、未休眠的 `RigidBody3D`，以及正在模擬且未休眠的 `PhysicalBone3D` 計算活躍剛體。[Godot 4.8 Jolt 原始碼](https://github.com/godotengine/godot/blob/4.8-stable/modules/jolt_physics/jolt_physics_server_3d.cpp#L1568-L1570)
- **[字型記憶體]** UI 文字一旦含中日韓字元，Godot 會載入作業系統的 CJK 後備字型。M1 實測峰值 RSS 因此增加約 90 MB（灰盒主場景 368 → 275 MB），超出 350 MB 預算。中文 UI 須內嵌只含所需字元的子集字型，並以 `perf_audit.gd` 重新量測峰值記憶體。
