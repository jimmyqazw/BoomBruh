# BLENDER_PIPELINE.md — 3D 資產與 Blender MCP 建模規範

> 所有透過 Blender MCP 執行的 `bpy` 腳本必須遵守本規範，確保模型匯入 Godot 4.8 後比例、軸向、關節、材質與 iPhone XR/XS 平均 50fps 面數預算完全一致。

## 1. 空間、原點與命名規範
- **單位與比例**：Blender 場景單位設為 `METRIC`（`1.0 = 1m`），角色總高 `1.18m`，標準炸彈直徑 `0.60m`（原版大小）。
- **正面朝向**：模型正面必須朝向 **`-Y`（Blender）**，匯出 `.glb` 時勾選 `+Y Up`，轉進 Godot 後即精準對應 **`-Z` 前方**。
- **原點（Origin）位置**：
  - 角色、道具箱、競技場：原點設在**底部中心 `(0, 0, 0)`**（腳底貼齊地面）。
  - 炸彈與球體投擲物：原點設在**幾何中心 `(0, 0, 0)`**。
- **匯出路徑與命名**：統一匯出至 `res://assets/models/<類別>/<名稱>.glb`（例如 `res://assets/models/bombs/bomb_basic.glb`），全小寫蛇形命名（`snake_case`）。

## 2. BombSquad 風格化建模與 iPhone XR/XS 面數預算
- **幾何造型**：採用圓潤低多邊形（Low-Poly + Bevel 倒角或 Subdivision Level 1），單一角色總面數控制在 **`<= 3,000 tris`**，單張競技場控制在 **`<= 15,000 tris`**，確保 iPhone XR/XS（A12）同屏 8 角色與大量爆炸時平均達 50fps 以上。
- **角色結構規範（主動 ragdoll，PO 2026-12-20）**：角色由獨立剛體分件組成，**不使用蒙皮、Armature 或骨頭**。每個網格對應一個剛體，直接跟著該剛體移動。
  - **分件名稱**（13 件）：`Head`、`Torso`、`Pelvis`、`UpperArm_L`、`LowerArm_L`、`UpperArm_R`、`LowerArm_R`、`UpperLeg_L`、`LowerLeg_L`、`UpperLeg_R`、`LowerLeg_R`、`Foot_L`、`Foot_R`。左側在 `-X`。
  - **手**：原版的手沒有自己的剛體，網格併入 `LowerArm_*`。耳朵、尾巴、爪子等裝飾併入所屬分件。
  - **原點**：設在該剛體的中心，尺寸與位置以 `docs/DESIGN_ACTIVE.md` §1.6 為準。
  - **封閉與重疊**：每件都是封閉網格，關節兩側各留圓頭並互相埋入，彎到底也不露縫。
  - **滾球與站立體**沒有網格。
  - 全部分件合計 `<= 3,000 tris`，並共用同一個材質，讓同款角色可以合批。
  - 舊的骨架做法（六骨、八骨）封存於 `docs/archive/deprecated_specs/2026-12-20_kinematic_character.md`。既有模型已由 `T-518` 重切。
  - **工具**：`tools/blender/ragdoll_parts.py` 把蒙皮原檔（`tools/blender/sources/skinned/`）切成 13 件，各角色的參數在 `ragdoll_parts.json`。完成後跑 `kit_utils.py check`，再跑 `tests/view_characters.tscn -- --check` 看動起來是否露縫。
- **材質規範**：
  - 可使用嵌入 `.glb` 的貼圖，或直接使用 `Principled BSDF` 程序化材質。採程序化材質時：
    - 玩具塑膠／黏土質感：`Roughness = 0.38–0.52`，`Specular IOR Level = 0.5`。
    - 金屬引信／炸彈外殼：`Metallic = 0.75`，`Roughness = 0.28`。

## 3. `bpy` 腳本自動化匯出檢查清單
每次執行 `bpy.ops.export_scene.gltf()` 前，腳本必須自動執行：
1. 清除場景預設的 Camera 與 Light（避免污染 Godot 場景）。
2. 全選網格執行 `bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)`，確保所有物件縮放歸一為 `(1, 1, 1)`。
3. 競技場靜態碰撞物若需自動生成碰撞體，可在網格名稱加上 Godot 官方後綴 `-col`（精確三角網格）或 `-convcol`（凸包）。
4. 用 `tools/blender/kit_utils.py` 匯出與檢核：
   - `bpy` 腳本呼叫 `kit_utils.export_glb(路徑)`，會依序清除鏡頭、燈光與骨頭顯示用的網格，套用旋轉縮放，依類別設定原點，以 `+Y Up` 匯出，再跑一次檢核；檢核失敗就中止。
   - 不需要 Blender 也能檢核：`python -I tools/blender/kit_utils.py check assets/models`，有任何模型不合格就回傳 1。
   - 檢核項目：蛇形檔名、類別資料夾、沒有鏡頭與燈光、縮放全為 `(1, 1, 1)`、面數上限、原點；角色另查高度 `1.18m`（±2%）、§2 的部位或骨頭命名與層級、骨頭數與每頂點權重數、左右（`_L` 在 `-X`）以及正面（由腳掌判斷腳尖朝 `-Z`）。
   - 類別依 `assets/models/` 下的資料夾：`characters`、`arenas`、`items` 的原點在底部中心；`weapons`、`bombs` 與檔名含 `bomb`、`ball`、`puck` 的投擲物在幾何中心；有引信等凸出物時（高度超過寬度 5%），以底部球體的中心為準，與 `SphereShape3D` 碰撞體同心。`bomb_*`（地雷除外）另查彈體直徑 `0.60m`（±3%）。
