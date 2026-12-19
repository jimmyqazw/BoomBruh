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
- **角色結構規範（支援 Active Ragdoll）**：角色必須能分成 `Head`、`Torso`、`Hand_L`、`Hand_R`、`Foot_L`、`Foot_R` 六個部位，讓布娃娃逐部位驅動。以下做法擇一（A、B 用這六個部位，C 用 8 個部位，手臂分成上下兩段）：
  - **A. 單一網格＋骨架（建議）**：一個網格綁定一副 Armature。
    - **主骨頭**：恰為上述六根，名稱完全相同，每根對應一個布娃娃剛體。`Torso` 為根骨頭，頭端在骨盆附近；`Head`、`Hand_L`、`Hand_R` 的頭端放在脖子、肩膀關節處，`Foot_L`、`Foot_R` 的頭端放在腳踝。
    - **次要骨頭（可選）**：可在主骨頭之下再加骨頭，讓翅膀、脖子、身體多一段彎曲，命名為 `<主骨頭>_<名稱>`（例如 `Hand_L_Mid`、`Hand_L_Tip`、`Head_Top`、`Torso_Chest`）。次要骨頭只做視覺上的彈簧晃動，不建剛體、不參與碰撞，因此物理成本不變。全身骨頭總數 `<= 16`。
    - **權重**：關節附近的頂點由相鄰骨頭分配權重，彎曲時接縫像皮膚一樣延展，不露縫也不破面。每個頂點最多受 4 根骨頭影響。
    - **匯出**：勾選 Skinning，不匯出動畫。可用 Tripo 等工具自動綁定的骨架（例如 Mixamo 骨架）轉換，手指、腳趾等多餘骨頭併入所屬的主骨頭或次要骨頭。
  - **B. 分件網格**：拆成六個獨立子物件，名稱同上。每個部件必須是封閉網格（沒有開口），原點設在它接身體的關節處。根部要埋進相鄰部件，轉動時不露縫。
  - **C. 單一網格＋8 根骨頭（有手肘，PO 於 2026-12-19 核准）**：骨頭恰為 `Body`（根）、`Head`、`UpperArm_L`、`LowerArm_L`、`UpperArm_R`、`LowerArm_R`、`Leg_L`、`Leg_R`，每根對應一個布娃娃剛體，不加次要骨頭。`LowerArm_*` 的父骨頭是同側的 `UpperArm_*`，其餘都接在 `Body` 下。權重與匯出規則同 A。遊戲端的 `model_animator.gd` 目前只認 A 的骨頭名稱，採用 C 的角色要先完成對應才能上場。
  - 各做法的總面數都計入單一角色 `<= 3,000 tris`。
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
