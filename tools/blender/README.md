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
blender -b --factory-startup --python merge_arm_bones.py -- 舊的13根版.glb assets/models/characters/角色/角色.glb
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

- `shiba.glb`（0.43 MB、2,898 tris、9 根骨頭）已封存於 `sources/archived_characters/`，遊戲不再使用。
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

結果：`bear.glb`（0.46 MB、2,898 tris、9 根骨頭）已封存於 `sources/archived_characters/`；`bear_parts.glb` 放到 `tools/prototype/floppy/`。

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

實例：紅、藍旗（Tripo，旗桿和旗面分兩個零件，共 9,254 面，高 0.98 m，和 `game_flag.tscn` 的 1 m 旗桿相同）

旗子由多個零件組成、貼圖已經對好，不用 `lowpoly_bake.py`，直接用 `prop_export.py` 的選項：

```
blender -b --factory-startup --python tools/blender/prop_export.py -- "red flag 3d model.glb" assets/models/items/flag_red.glb --max-tris 1400 --tex 512 --cloth-x --no-normal-map
```

- `--max-tris`：每個零件先合併 UV 接縫的重複點，再各自減到總數的平分額度。沒先合併的話，減面會把旗桿和旗面撕破。
- `--no-normal-map`：減面後原本的法線貼圖對不上，旗面會出現黑斑，所以拿掉。
- `--cloth-x`：讓旗面朝 +x，和灰盒的旗面方向一致。
- 名稱含 `flag` 的模型，檢核工具用「旗桿」規則：原點在旗桿底部中心，而不是整面旗的中心，這樣灰盒套在旗桿上的碰撞圓柱才會對齊。灰盒的 RigidBody 原點在旗桿中段，換模時模型要往下移 0.5 m（T-506）。
- Tripo 會把零件放在 ROOT 空物件底下，`prop_export.py` 會先拿掉它，讓網格本身就在原點。

結果：每面 1,398 面，約 0.16 MB。

## 場地：arena_build.py

場地不用 AI 整張生成，因為尺寸和碰撞必須和 `scenes/arenas/` 的灰盒完全一致（M3 已照原版調好手感）。做法是**碰撞不動、只換外觀**，六張全部由腳本產生，沒有外部素材：

```
blender -b --factory-startup --python tools/blender/arena_build.py -- all
blender -b --factory-startup --python tools/blender/arena_build.py -- football|hockey|bridgit|rampage|shroom|crag
```

- 風格是原創的，以寫實泰迪熊的質感為準：短絨毛、燈芯絨、皮革、人字紋羊毛、針織和木地板，搭配和角色相同的虛線縫線。PO 2026-12-21 要求不要太可愛明亮，也不要髒：不畫污漬、補丁和雜色拼布，一個物件只用一種材質和一個顏色，彩度由 `natural()` 統一壓低。左邊（西）是藍隊、右邊是紅隊，和比賽一致。踩的地面用中間調，深色角色才看得清楚。最早的明亮版在 `sources/archived_arenas/`。
- 能走的表面高度等於灰盒頂面。沒有碰撞的裝飾都在場外，隔著溝槽或放在地面以下。
- 每張輸出兩個網格：`Arena_*`（角色碰得到的）和 `Backdrop_*`（背景，T-506 可以關掉它的陰影）。
- 絨毛、布料四合一（絨毛、燈芯絨、皮革、人字紋）、木地板、針織、毛線、球場、冰場、針插貼圖都用 numpy 產生。絨毛由 `fur()` 沿毛流方向拉出毛絲。每塊布的顏色差異和環境遮蔽烘在頂點色，所以每張場地最多 10 個材質面。
- 匯出時地面移到 y 0（`BLENDER_PIPELINE.md` §1）。**T-506 換模時，模型節點要放回 `GROUND` 表的高度**：rampage 4.41、crag 6.93、shroom 1.72，其餘 0。
- 大平面必須用平面著色，只有倒角平滑。倒角若把大面的法線帶圓，Godot Mobile 會在邊緣畫出青色細線。
- 整幀三角面約為 29,000（8 隻角色）加背景面數，再加 2.15 倍的 `Arena_*` 面數（含陰影）。前提是 `Backdrop_*` 關掉陰影。

| 場地 | 面數 | 內容 |
| :--- | ---: | :--- |
| football | 9,816 | 短絨毛球場、奶油色炸彈標誌、人字紋達陣區，外圍靠墊、線軸與鋼針，木地板 |
| hockey | 10,316 | 乾淨的冰面、針織護欄、毛線球門，外圍靠墊、線軸與針織松樹，灰藍絨毯 |
| bridgit | 9,524 | 兩疊毛衣中間架一條有流蘇的圍巾，背景毛線球、棒針與鈕扣，木地板 |
| rampage | 10,956 | 淺色皮革床墊架在棉花上，背景深藍絨布、鈕扣與鋼針 |
| shroom | 9,230 | 紅色絨布針插、皮革圓心，架在線軸上，背景木桌、線軸與鈕扣 |
| crag | 7,954 | 皮革與燈芯絨靠墊堡壘、針織毯走道與斜坡，背景線軸與大頭針，木地板 |

### 看場地與檢查對齊

```
godot --path . res://tests/view_arenas.tscn
godot --headless --path . res://tests/view_arenas.tscn -- --check
```

第一行開展示場景（1–6 換場地、拖曳旋轉、滾輪縮放、G 切換灰盒）。第二行往下打射線，逐點比對模型與灰盒碰撞的高度。`-- --shots=資料夾` 會輸出截圖。

## 中、高精度版本

低版是原本的檔案。中、高版放在同一個資料夾，檔名加 `_medium`、`_high`，遊戲用 `ModelQuality.path()` 選檔。

```
blender -b --factory-startup --python tools/blender/ragdoll_parts.py -- 原檔.glb assets/models/characters/plush_dog/plush_dog_high.glb tools/blender/ragdoll_parts.json
blender -b --factory-startup --python tools/blender/arena_build.py -- all --quality high
```

- 角色的各級設定在 `ragdoll_parts.py` 的 `TIERS`，個別角色可在 `ragdoll_parts.json` 的 `"medium"`、`"high"` 修正。
- 泰迪熊的原檔用 `sources/skinned/teddy_bear_<級別>.glb`，由 `TIER=high` 跑 `sources/teddy_bear/tripo_build.py` 產生。
- `kit_utils.py check` 對中、高版放寬面數上限為 2 倍、4 倍。
- 高版貼圖的匯入設定是 `compress/mode=2`、`high_quality=false`。開啟 `high_quality` 會讓整個專案匯入多花約 9 分鐘。

## 炸彈與道具（`prop_build.py`）

`blender -b --factory-startup --python tools/blender/prop_build.py -- all --quality low|medium|high`

一次產生冰凍彈、黏性彈、觸發彈、地雷、球、冰球與 10 種道具箱，也可只給名稱（逗號分隔）。外形直接用灰盒場景的碰撞尺寸長出來，尺寸寫在 `PROPS`，碰撞體改了要同步改。`bomb_basic` 與旗子不是這支腳本做的。新貼圖第一次匯入後，把 `.import` 的 `compress/mode` 設為 2，法線圖的 `compress/normal_map` 設為 1，再匯入一次。

檢查：`godot --headless --path . res://tests/view_props.tscn -- --check`。

## theme_masks.py — 角色主題的分色遮罩與布料紋理

```
blender -b --factory-startup --python theme_masks.py -- masks|patterns|all
```

- `masks`：替每個角色 `.glb` 在旁邊產生 `<同名>_mask.png`。紅色區換主色，綠色區換副色，黑色區保留原色（眼睛、鼻子、嘴喙、臉部斑紋）。
- 角色貼圖或模型重做後要重跑一次。新角色先在 `KINDS` 填入它的主色、副色和保留色。
- `patterns`：產生 `assets/materials/patterns/` 的布料紋理。

## flag_build.py — 紅、藍、白旗

```
blender -b --factory-startup --python tools/blender/flag_build.py -- all --quality low
```

- 每支旗子有 `Pole` 與 `Cloth` 兩個網格。`Cloth` 是攤平的厚布，遊戲中由 `flag_cloth.gdshader` 依 `scripts/components/flag_cloth.gd` 算出的 8 × 5 個點彎折。
- 旗面尺寸 `WIDTH`、`HEIGHT`、`BOTTOM`、`SCALE` 若有更改，要同步改 `flag_cloth.gd` 的 `SIZE`、`BOTTOM`。
- 前面「紅、藍旗（Tripo）」的實例是舊版，模型已封存於 `sources/archived_items/`。
