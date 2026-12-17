# Blender 模型工具

把 Tripo 這類 AI 產生的高面數 `.glb`，整理成遊戲用的低面數 `.glb`（`assets/models/`）。規格見 `docs/BLENDER_PIPELINE.md`。

| 檔案 | 用途 |
| :--- | :--- |
| `lowpoly_bake.py` | 減面、烘焙貼圖、縮放、轉向、匯出，並算出預覽圖 |
| `glb_inspect.py` | 不開 Blender，直接讀出 `.glb` 的面數、貼圖與各部分大小 |

需要 Blender 5.3（`C:\Program Files\Blender Foundation\Blender 5.3\blender.exe`）和 Python 3。

## 先看檔案為什麼大

```powershell
python -I glb_inspect.py "原檔.glb"
```

## 減面

```powershell
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" -b --factory-startup --python lowpoly_bake.py -- "輸入.glb" "輸出.glb" "預覽圖資料夾" --turn 2
```

| 選項 | 預設 | 說明 |
| :--- | :--- | :--- |
| `--tris` | 2900 | 面數上限。角色上限是 3,000，預留一點空間 |
| `--tex` | 1024 | 貼圖邊長（像素） |
| `--height` | 1.18 | 模型高度（公尺），角色是 1.18 |
| `--turn` | 0 | 匯出前繞垂直軸轉幾個 90° |
| `--no-renders` | 關 | 不算預覽圖，省約 10 秒 |

模型、材質和貼圖的名稱會用輸出檔名，例如 `penguin_lowpoly.glb` 裡的網格就叫 `penguin_lowpoly`。

## 怎麼確認正面方向

規範要求正面朝向 Godot 的 `-Z`。跑完後看預覽圖：

- `low_back.png` 是臉：方向正確。
- `low_front.png` 是臉：方向反了，把 `--turn` 加 2（0 改 2，2 改 0）。
- 臉出現在 `low_left.png` 或 `low_right.png`：把 `--turn` 加 1 或減 1 再試。

Tripo 的模型目前都用 `--turn 2`。

## 拆成六個部件

規範要求角色拆成 `Head`、`Torso`、`Hand_L`、`Hand_R`、`Foot_L`、`Foot_R`。先用 `lowpoly_bake.py` 減面（拆件會因切口和補面多出約 700 面，所以減到 `--tris 2000`），再拆件：

```powershell
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" -b --factory-startup --python split_parts.py -- "減面後.glb" "拆件後.glb" parts_penguin.json "預覽圖資料夾"
```

- 切割位置寫在 JSON 裡（例：`parts_penguin.json`），單位是公尺，軸向用 Godot 的（y 朝上、正面 -Z、角色左手在 -X）。
  - `foot_y`：這個高度以下是腳。
  - `head_y`：這個高度以上是頭。
  - `hand`：手臂所在的高度範圍，以及從這條斜線往外算手。
  - `pivots`：各部件的旋轉中心（關節），`Hand`、`Foot` 只寫右邊，左邊自動對稱。
- 先用 `python -I glb_profile.py 模型.glb 30` 印出各高度的寬度，找出脖子、手臂、腳的位置。
- 腳本會沿平面切開、補上切口、把原點放在關節，並檢查總面數不超過 3,000。
- 預覽圖：`parts_front.png`／`parts_side.png` 每個部件一種顏色，`parts_exploded.png` 把部件拉開，可以看切口。

## Tripo 已分好部件的模型（附骨架）

Tripo 有時會輸出多個部件加上 Mixamo 骨架。這種模型不用切，改用 `prep_parts.py`：

```powershell
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" -b --factory-startup --python glb_look.py -- "模型.glb" "預覽圖資料夾"
```

先用 `glb_look.py` 算圖，並列出每個部件的名稱、面數、位置與骨頭，看清楚哪個部件是頭、手、腳。再寫設定檔（例：`parts_emperor_chick.json`）：

```powershell
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" -b --factory-startup --python prep_parts.py -- "模型.glb" "輸出.glb" parts_emperor_chick.json "預覽圖資料夾"
```

- `groups`：哪些部件合成 Head／Torso／Hand／Foot，左右會依轉向後的位置自動判斷。
- `pivot_bones`：用哪根骨頭當各部件的關節。
- 腳本會拿掉骨架、焊接頂點、每個部件同比例減面，把所有貼圖烘成一張 1024 貼圖、一個材質。
- 預覽圖 `*_front.png` 應該看到臉；看到背面就把 `turn` 改成另一個值。

## 處理流程

1. 匯入，縮放到指定高度，原點移到腳底中心，依 `--turn` 轉向。
2. 用 3 mm 的體素重建成封閉表面，再減面到 `--tris` 以內。
3. 重新展開 UV，從原本的高面數模型烘焙顏色、粗糙度和法線三張貼圖。
4. 只匯出低面數網格（`+Y Up`，貼圖用 JPEG）。
5. 算出原檔的正面、左、右，以及減面後的四個方向預覽圖。

## 已知限制

- 很薄的部位（例如企鵝翅膀尖端）可能有很小的深色烘焙斑點。
- 補起來的切口是平的、單一顏色，部件甩開時看得到，不是規範要求的「球形圓潤」接縫。

## 實例

`penguin 3d model.glb`（140.8 MB、4,775,914 tris）→ 減面 `--tris 2000`（1,950 tris）→ 拆件後 `penguin.glb`（0.94 MB、2,668 tris，六個部件），合計約 1.5 分鐘。

## find_joints.py — 找出部件真正接在身體的位置

```
blender -b --factory-startup --python find_joints.py -- penguin.glb
```

列出頭、手、腳和身體重疊的區域中心，以及建議的關節位置（Godot 座標）。
沒有骨架的模型，把建議值填進設定檔的 `pivots`，再跑一次 `prep_parts.py`。
關節放在部件中間（而不是根部）會讓部件轉動時跟身體分開。

## glb_holes.py — 檢查部件有沒有開口

```
python glb_holes.py penguin.glb
```

每個部件的開口數應該是 0。不是 0 的話，部件甩開時會看到裡面是空的；生成時請勾選部件補全。

## 骨架版（規範 §2 做法 A）：一整塊網格＋六根骨頭

兩步：

```
blender -b --factory-startup --python lowpoly_bake.py -- 原檔.glb body.glb renders --turn 2
blender -b --factory-startup --python rig_skin.py -- body.glb 原檔.glb parts_penguin_v3.json penguin_skinned.glb --renders renders_w
```

1. `lowpoly_bake.py` 會把多個部件合併，再用 voxel remesh 融成一整塊封閉的皮，減面並烘焙貼圖。
2. `rig_skin.py` 依設定檔的 `pivots` 建六根骨頭（Torso 為根），每個頂點取最近的原始部件當骨頭，
   再把權重在接縫處抹開（`--smooth` 越大，彎曲的範圍越寬）。`--renders` 會輸出每根骨頭一個顏色的權重圖。
   - 會先把 UV 接縫上被拆開的頂點焊回去；不焊的話，接縫兩邊權重不同，彎曲時皮會裂開。
   - 只保留顏色貼圖，粗糙度固定（預設 0.7），跟分件版一致。

## rig_tripo.py — Tripo 自動綁定（Mixamo 骨架）轉成遊戲骨架

```
blender -b --factory-startup --python lowpoly_bake.py -- 綁好骨架的原檔.glb body.glb renders --turn 2
blender -b --factory-startup --python rig_tripo.py -- body.glb 綁好骨架的原檔.glb penguin.glb --renders renders_w
```

把 Tripo 的權重複製到融合後的一整塊網格，再把 46–65 根 Mixamo 骨頭併成 9 根：
六根主骨頭（Torso、Head、Hand_L/R、Foot_L/R，對應布娃娃剛體）加上三根次要骨頭
（Torso_Spine、Torso_Chest、Head_Top，只做視覺晃動）。對照表寫在腳本開頭。

- 手臂只有一根骨頭 `Hand_X`：頭端在真正的肩關節（Mixamo 的 `Arm`），整隻手臂（上臂、前臂、手掌）一起從肩膀轉。
- 鎖骨（Mixamo 的 `Shoulder`）的權重併進 `Torso_Chest`，肩膀跟著胸口，手臂擺動時肩膀不會被擠進去。
- 加 `--arm-joints` 會得到舊的 13 根版（鎖骨、上臂、前臂三段）。舊版的手臂主骨頭是鎖骨，從脖子旁邊轉，站姿會把肩膀擠變形，不建議使用。

### merge_arm_bones.py — 舊的 13 根版轉成 9 根

沒有 Tripo 原檔時，可以直接轉換已經做好的 13 根版角色，結果與 `rig_tripo.py` 相同的骨架結構：

```
blender -b --factory-startup --python merge_arm_bones.py -- 舊的13根版.glb assets/models/characters/角色.glb
```

鎖骨權重併進 `Torso_Chest`，上臂和前臂併成 `Hand_X`（頭端在肩關節），匯出前會跑 `kit_utils` 檢核。柴犬就是這樣轉的（原檔已不在）。

注意：
- 焊接頂點後要清掉 glTF 帶來的自訂法線，不然全身會出現暗色皺摺（腳本已處理）。
- `lowpoly_bake.py` 預設 64 samples、margin 64，避免毛的細節和 UV 小島邊緣變成暗紋。

試玩頁（軟趴趴手感原型）在 `tools/prototype/floppy/`，用法見該資料夾的 `README.md`。

## 實例：柴犬

Tripo 輸出（4.3 MB、13,956 tris、7 個部件、52 根 Mixamo 骨頭）：

```
blender -b --factory-startup --python lowpoly_bake.py -- 原檔.glb shiba_body.glb renders --turn 2
blender -b --factory-startup --python rig_tripo.py -- shiba_body.glb 原檔.glb shiba.glb --renders renders_w
blender -b --factory-startup --python prep_parts.py -- 原檔.glb shiba_parts.glb parts_shiba.json renders_parts
```

- `shiba.glb`（0.43 MB、2,898 tris、9 根骨頭）放到 `assets/models/characters/`。
- `shiba_parts.glb`（六分件，給試玩頁算物理）放到 `tools/prototype/floppy/`。
- 腿的部件從臀部開始，所以 `parts_shiba.json` 的 Foot 關節用 `UpLeg`（髖關節），不是腳踝。

## 沒有骨架的模型：`rig_skin.py --bones13`

Tripo 有時輸出沒有骨架的模型，這時不能用 `rig_tripo.py`，改用 `rig_skin.py --bones13`：

```
blender -b --factory-startup --python prep_parts.py -- 原檔.glb 分件.glb 設定.json renders_parts
blender -b --factory-startup --python find_joints.py -- 分件.glb
blender -b --factory-startup --python lowpoly_bake.py -- 原檔.glb body.glb renders --turn 2
blender -b --factory-startup --python rig_skin.py -- body.glb 原檔.glb 設定.json 角色.glb --bones13 --renders renders_w
```

1. 設定檔用 `pivots`（關節座標）。先用猜的值跑 `prep_parts.py`，再用 `find_joints.py` 的建議值修正，重跑一次。
2. `--bones13` 依部件的形狀切出跟 `rig_tripo.py` 一樣的 13 根骨頭：
   - 身體依高度分成 Torso（骨盆）、Torso_Spine、Torso_Chest。
   - 頭的上半部是 Head_Top。
   - 手臂沿長度切成肩膀（前 15 %）、上臂（到 50 % 的手肘）、前臂加手掌。
   - 腳各一根。
3. 輸出仍是 13 根版，做完請再跑 `merge_arm_bones.py` 轉成 9 根。
4. 權重是從形狀算的，比 Tripo 自動綁定粗。可以的話，請在 Tripo 生成 Mixamo 骨架，改用 `rig_tripo.py`。

## 實例：棕熊

Tripo 輸出（3.6 MB、13,857 tris、6 個部件、65 根 Mixamo 骨頭），跟柴犬同一套流程：

```
blender -b --factory-startup --python lowpoly_bake.py -- 原檔.glb bear_body.glb renders --turn 2
blender -b --factory-startup --python rig_tripo.py -- bear_body.glb 原檔.glb bear.glb --renders renders_w
blender -b --factory-startup --python prep_parts.py -- 原檔.glb bear_parts.glb parts_bear.json renders_parts
```

結果：`bear.glb`（0.46 MB、2,898 tris、9 根骨頭）放到 `assets/models/characters/`；`bear_parts.glb` 放到 `tools/prototype/floppy/`。

## 道具：炸彈、道具箱、球

道具不需要骨架，用 `lowpoly_bake.py` 減面烘焙，再用 `prop_export.py` 放進遊戲。`prop_export.py` 會刪掉減面留下的零星三角形，再交給 `kit_utils.export_glb` 設定原點並檢核。

`--height` 是含凸出物的總高。炸彈要讓彈體直徑等於 0.60 m，所以總高 = 0.60 ÷ 原檔彈體寬 × 原檔總高。

實例：基本炸彈（Tripo，14,671 面，彈體寬 0.734、總高 1.0，總高縮成 0.8174）

```
blender -b --factory-startup --python tools/blender/lowpoly_bake.py -- bomb.glb baked.glb renders --tris 1000 --tex 512 --height 0.8174
blender -b --factory-startup --python tools/blender/prop_export.py -- baked.glb assets/models/weapons/bomb_basic.glb
python -I tools/blender/kit_utils.py check assets/models
```

結果：996 面、0.10 MB，網格封閉，原點在球心（與 `bomb_basic.tscn` 半徑 0.3 的碰撞球同心），引信頂端在 y 0.51 m。
