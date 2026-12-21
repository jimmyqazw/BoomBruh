# DESIGN_ACTIVE.md — 當前有效玩法與美術規格（BombSquad 模仿基準）

> **文件狀態**：活躍規格（Active）。
> **M0 任務指令**：`T-004` 至 `T-008` 需透過檢索與遊戲機制分析，將 BombSquad 的完整設計細節填入以下五大章節（`§1`–`§5`），作為 M1–M8 開發的唯一依據。未來 PO 決定大幅改版時，將本檔備份至 `docs/archive/deprecated_specs/` 後覆寫。

---

## 1. 核心操作、物理手感與隱藏細節（由 `T-004` 補全）

**研究基準**取 Ballistica `v1.8.7` 的 SceneV1 C++ 物理與 Python 角色、裝置規則。**尺寸與重力**：站立身高 `1.18`（腳底到頭頂，實測 1.162）、重力 `20`（實測 19.9），長度與速度直接沿用原版數字。原版每個模擬步為 8 ms（125 Hz），本專案取 120 Hz（8.33 ms，PO 2026-12-20）。以「步」計的原版數字先換成秒，平滑係數依 `係數^(Δt/8ms)` 換算。 [版本標籤](https://github.com/efroemling/ballistica/releases/tag/v1.8.7)

**角色是主動 ragdoll（PO 2026-12-20）**：身體每個部位都是剛體，姿勢、走路、出拳與倒地都由關節彈簧和馬達產生，不使用 `CharacterBody3D`，也沒有程序動作或骨架動畫。身體結構見 §1.6。舊規格封存於 `docs/archive/deprecated_specs/2026-12-20_kinematic_character.md`。

### 1.1 四鍵、移動與跑步慣性

| 操作 | BombSquad 一般角色 |
| --- | --- |
| 移動 | 二軸方向與力度。新版移動輸入限制向量長度為 1，避免滿推斜向額外加速。 |
| 跳躍 | 按下觸發一次起跳。跳鍵也可依裝置同時送出奔跑訊號。 |
| 拳擊 | 空手出拳，持物時投出手上物件。 |
| 炸彈 | 空手時生成可用炸彈並拿在手上，持物時按下投出。 |
| 抓取 | 空手發出近身抓取判定，再按投出手上物件。 |

鍵盤四個動作鍵同時更新 `run`，其他符合鍵位規則的按鍵也可供奔跑。手把可配置奔跑鍵及類比扳機。續按奔跑與移動會逐步加速。 [角色輸入](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L315-L468) [持物分支](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L1017-L1165) [鍵盤](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/base/input/device/keyboard_input.cc#L246-L365) [手把](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/base/input/device/joystick_input.cc#L1106-L1128)

- **加速與煞車**。原版以軀幹下方的滾球馬達驅動。在平地，目標角速度量級為 `7.68 + 15 × gear × gas`，其中 `gear = clamp(平滑後的滾球速度 / 7, 0, 1)`，速度上升／下降時前值權重分別為 `0.985 / 0.94`。`gas` 以 `sqrt(run)` 為目標，方向輸入很小時再縮減目標。補油每步保留前值 `0.95`，同條件下約 360 ms 達到 90%。失去奔跑條件每步扣 `0.02`，持物與離地各可再扣 `0.05`。方向輸入與剩餘油門愈小，地面煞車愈強。放開方向後仍會短滑。半徑 `0.30` 的球在無滑移假設下，步行與滿檔滿油門兩端約為 `2.30 / 6.80` 長度單位／秒，僅供換算參考。 [油門與方向](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L1970-L2059) [滾球馬達與煞車](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L3023-L3109) [滾球尺寸](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L2910-L2926)
- **急轉滑步**。奔跑時把新方向的反向分量按 `gas` 削弱，再和上一步方向混合、恢復目標向量長度。前值權重為 `0.975 × (0.9 + 0.1 × gas)`，軀幹速度低於 2 時再乘 `速度 / 2`。所以低速能快轉，高速 90° 轉向有弧線，180° 換向會多走一小段。持物、固定站位及冰球模式會關閉一般奔跑，投擲後也需超過 200 ms 才可再加速。 [轉向、奔跑條件](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L1986-L2063)

### 1.2 跳躍、空中控制與硬直

- **原版起跳**。角色層冷卻 250 ms。一般跳躍把滾球的彈簧錨點往下移 `0.30`，維持 7 步（56 ms），目前肢體設定同時用原懸吊剛度的 `0.4`、阻尼的 `0.2`。點按也會完成完整的推蹬，落地反力決定起跳。這裡的 `0.30` 是推蹬行程，實際頂點高度須按同一平地與角色量測。離地後逐步失去平衡與驅動，常態地面煞車停用，保留起跳動量與有限的朝向微調。 [跳躍冷卻](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L185-L201) [推蹬設定](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_physics_tuning.h#L242-L256) [懸吊、平衡與煞車](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L2618-L2646) [滾球驅動](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L2928-L3109)
- **衝刺與翻滾**。四鍵角色的衝刺由奔跑油門控制。讀到的基礎角色輸入與狀態沒有獨立 Dive/Roll、翻滾無敵幀或固定翻滾後搖。翻倒來自物理碰撞或失衡。新行為分支中，平滑後的偏航角速度絕對值超過 10 並累積逾 120 步會自暈，低於門檻時每步扣 2。普通跳躍冷卻、投擲後的奔跑限制及受擊倒地屬不同時間窗。初始無敵預設 1 秒。 [四鍵與無敵屬性](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L521-L574) [旋轉失衡](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L2602-L2651) [出生保護](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L140-L168)

### 1.3 輕拳與助跑重拳

- **原版判定**。同一拳鍵，站定出拳以基礎威力為主，助跑或空中旋身用已有動量加成。拳擊計數 35 步（280 ms），按下後經過 `> 80 ms` 才建立半徑 `0.25` 的拳點球形區域，球心在拳點下移 `0.10`。一次出拳每個目標最多命中一次，倒地可中斷出拳。拳擊冷卻／威力倍率的預設回退值為 `400 ms / 1.2`，拳套為 `300 ms / 1.4`，兩組皆可由上游設定調整。 [拳的時序](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L3114-L3145) [計數常數](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L352-L355) [出拳與去重](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1126-L1188) [拳套與冷卻](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spazfactory.py#L225-L235)
- **蓄積與擊退公式**。令 `s = |軀幹線速度|`、`w = min(|偏航角速度|, 25)`。線／角蓄積量 `L / A` 和其變化量 `dL / dA` 每步依序更新如下。低速時，`L` 再乘 `0.9 + 0.1 × s/5`（`s < 5`），`A` 再乘 `0.8 + 0.2 × w/5`（`w < 5`）。`t` 為按下後經過的毫秒，`p` 在前 200 ms 為 `0.85 − 0.15 × cos(2πt/200)`，之後為 0。令 `k` 為威力倍率，`L有效` 在 `s < 0.01` 時為 0，其餘為 `L`。 [動量濾波](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L2080-L2123) [角動量基值](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.h#L197-L205) [線動量輸出](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L7404-L7423)
  - `dL ← 0.95 × (dL + 0.004 × s)`，`L ← 0.96 × (L + dL)`。
  - `dA ← 0.965 × (dA + 0.0004 × w)`，`A ← 0.92 × (A + dA)`。
  - 近身拳的力幅 `M = 110 × (k × p) × [k × (0.2 + A)] + 40 × (k × p) × L有效`，此式以受擊者的 `impact_scale = 1` 為例。擊退沿拳點速度方向，垂直分量乘 2，再整體乘 1.8。原始傷害 `D = 5 × M` 用於下節的 HP 與暈眩。若命中點最接近頭部則對頭部施力，其餘對軀幹施力。第一個有效命中時，出拳者有一筆逆向反作用。 [拳命中訊息](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1146-L1206) [力幅與方向](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/dynamics/rigid_body.cc#L790-L834) [命中部位與傷害](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L1710-L1759)

### 1.4 抓取與甩彈動量

- **抓取判定**。角色頭與軀幹中心的中點，沿頭部前方偏移 `0.30`，建立半徑 `0.70` 的球形判定。從按下算起約 8 步（64 ms）後生效 1 步，空手再抓的計數總長 44 步（352 ms）。炸彈與符合碰撞規則的角色可被抓起，無敵角色拒絕抓取。一般角色可在清醒時被抓，抓起當下平衡歸零，持物由軀幹上的彈簧關節帶動。查閱到的基礎抓取流程沒有清醒目標專用的定時掙脫。持有者受實際 HP 傷害或死亡時掉落物件，物件消失時解除持有。 [抓取計數、範圍](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L3312-L3379) [抓取目標與受擊掉落](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1045-L1059) [抓取篩選](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1208-L1244) [關節與握點](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L7485-L7572)
- **原版投擲力**。投擲當下鎖住平滑後的方向輸入，令 `a` 為映射到單位圓後的力度，`T` 為持有至投擲的毫秒數。一般投擲係數 `P = 0.8 × (0.6 + 0.4 × a) × (0.4 + 0.6 × clamp(T/500, 0, 1))`。釋放關節後約 50 ms 內，物件受力約為 `1.15 × (P − 0.1) × F`（常態 `P ≥ 0.1`，垂直分量取正）。無方向輸入時，`F` 取軀幹局部 `(0, 60, 60)` 轉世界座標。有方向時朝鎖定的輸入方向施力，滿軸輸入為水平 50、向上 80（施力向量仰角約 58°），力度不滿 0.1 時與無輸入向量混合。仍按住炸彈鍵並用另一鍵投出時，水平力反向縮為 20%，向上力也縮為 20%。 [鎖定方向與短持修正](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L1525-L1568) [釋放及施力](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L2653-L2657) [投擲力與反向輕拋](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L3233-L3309)
- **速度如何疊加**。新生炸彈先繼承軀幹線速度，持有期間由關節傳遞角色平移與旋轉。忽略碰撞、重力與阻力時，施力窗後的速度近似 `v脫手 + Σ(F實際 × Δt) / m`。真正的出射仰角由最終速度的垂直與水平分量決定，助跑可延長同向投擲，跳起會帶入上升速度，轉身則可帶出切向速度。原版來源支持關節傳遞動量，旋轉加成無獨立的固定倍率。 [生成速度](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1252-L1286) [軀幹速度來源](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L7262-L7268) [持有關節](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L7532-L7551)

### 1.5 HP、暈眩、倒地恢復與場外

- **原版雙軌**。標準 HP 為 1000，常規無盾衝擊扣 `int(0.22 × D)` HP，HP 歸零即死亡。一般角色的 `behavior_version ≥ 2` 分支以原始物理傷害 `D` 更新剩餘暈眩計數 `K ← min(26, max(K, int(0.02 × D) − 24))`。較小命中不累加到門檻。足以產生正數 `K` 的命中立即進入倒地，教學舊版使用 `40 / 20`（上限／扣除量）。落地撞擊另有平面傷害與獨立暈眩，例如強度 `i` 對應平面傷害 `50 × i` 與暈眩候選 `int(0.07 × 50 × i)`。 [角色預設、行為版本](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L55-L169) [無盾傷害換算](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L926-L950) [扣血與死亡](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1071-L1108) [暈眩更新](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L1620-L1629) [常規衝擊暈眩](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L1741-L1764) [撞擊自身](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1374-L1386)
- **倒地與起身**。倒地時平衡歸零、停止一般角色操作，站立關節的回正力消失，頸部變軟且支撐球縮小。落地時按場景步序每 5 步減一點 `K`，滯空時每 10 步減一點（40／80 ms）。常規 26 點約 1.04 秒落地或 2.08 秒滯空，實際依接觸切換與步進相位略異。計數清零後，由恢復的平衡、懸吊和站立關節把身體扶正，現行肢體設定有 25 步（0.20 秒）支撐球低摩擦滑移。死亡角色不減暈、不起身。 [倒地與回正](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L2593-L2651) [站立關節與支撐球](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L2874-L2940) [恢復摩擦](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L5564-L5570)
- **場外判定**。一般角色每步用頭部剛體位置檢查場景三軸界線。離開平台仍可在界內下墜或回到支撐面，一旦收到越界訊息即依 `FALL` 死亡，HP 及暈眩狀態不抵銷判定。基礎角色流程未見邊緣自動懸掛或越過死亡界線後的寬限。 [角色越界檢查](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L3385-L3392) [場景界線](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/support/scene.cc#L260-L268) [墜落死亡](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1092-L1108)

### 1.6 主動 ragdoll 身體結構（`T-510` 起的實作基準）

原版 v1.8.7 有兩套肢體。目前連線協定把四肢放在背景模擬，主物理只留頭、軀幹、骨盆、滾球與站立體。舊協定把四肢也放進主物理，用 `kSpazPhysicsTuningLegacyLimbs`。本專案要全身物理，因此採後者的整組數值。以下行號指本機 `ballistica-ref` 的 `v1.8.7`，省略 `src/ballistica/scene_v1/node/`。

| 剛體 | 碰撞形狀 | 質量形狀與密度 | 來源 |
| --- | --- | --- | --- |
| 頭 | 球 `0.23` | 球 `0.28`，密度 `1` | `spaz_node.cc:751` |
| 軀幹 | 球 `0.15`（依角色） | 球 `0.20`，密度 `3` | `spaz_node.cc:1473`、`7077` |
| 骨盆 | 盒 `0.25×0.16×0.10` | 盒 `0.25×0.16×0.16`，密度 `5` | `spaz_node.cc:1479`、`307` |
| 滾球 | 球 `0.30` | 球 `0.30`，密度 `0.1` | `spaz_node.cc:776`、`3099` |
| 站立體 | 不碰撞、無重力 | 每步重設姿勢的參考體 | `spaz_node.cc:780`、`2886` |
| 上臂 ×2 | 膠囊 `0.06`，長 `0.16` | 同碰撞形狀，密度 `2` | `spaz_node.cc:795` |
| 下臂（含手）×2 | 膠囊 `0.06`，長 `0.13` | 膠囊 `0.06`，長 `0.16`，密度 `2` | `spaz_node.cc:805` |
| 大腿 ×2 | 膠囊 `0.04`，長 `0.12` | 膠囊 `0.05`，長 `0.12`，密度 `2` | `spaz_node.cc:1494`、`7272` |
| 小腿 ×2 | 膠囊 `0.07`，長 `0.12` | 膠囊 `0.07`，長 `0.12`，密度 `2` | `spaz_node.cc:1500`、`7273` |
| 腳 ×2 | 球 `0.075` | 同碰撞形狀，密度 `0.5` | `spaz_node.cc:848` |

- 實際密度為表列值乘 5（`../dynamics/rigid_body.cc:747`）。全身約 `1.39`。
- **手不是剛體**。原版把手畫在下臂前端 `0.04` 處（`characterrig.py` 的 `hand_offset`），本專案照做，模型分件時手併入下臂或作為下臂的子網格。
- **關節限制**：原版沒有角度上下限。每個關節都是線性加角度的彈簧（`../../base/dynamics/joint_fixed_ef.cc`），以剛度與阻尼拉向靜止角度。
- **驅動**：滾球馬達推動全身、站立關節把軀幹扶正、四肢以 IK 彈簧追目標點（`spaz_pose.cc`）。倒地與冰凍時平衡歸零，站立關節失去力量，滾球縮小。
- **驗收方式**：以玩家看得到的結果比較（速度、跳高、擊退距離、倒地秒數），不比較內部節點型別。`config/po_feel.json` 的值永遠優先。
- 出界仍由 Layer 2 `world_hazard` 的 `Area3D` 判定，以頭部剛體為準，每條命只發出一次 `EventBus.entity_fell_out`。
- 暈眩累積是本專案設計，原版輕擊不累積。是否保留待 PO 列為 D 類。

---

## 2. 全炸彈種類、道具箱（Powerups）與角色屬性（由 `T-005` 補全）

### 2.1 五種投擲武器

以下為 Ballistica `v1.8.7` 的標準玩家基準。表中 `R` 是爆發半徑，`M` 是交給 ODE 物理的傷害幅值，兩者採來源單位。開局空手按炸彈鍵會生成並拿起物件，有彈藥時優先取地雷。 [角色生成炸彈](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1338-L1400) [炸彈定義與半徑](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/bomb.py#L713-L926)

| 類型 | R／M | 引信與觸發 |
| --- | --- | --- |
| 標準黑球 | `2.0 / 2000` | 生成即點火，`3.0 s` 引信在手上也繼續。碰地彈跳，通常的角色拳擊可打飛但不點爆。 |
| 冰凍彈 | `2.4 / 1000` | `3.0 s` 引信。對命中物件先發送衝擊，再發送凍結，冰凍與爆發共用命中區域。 |
| 黏性彈 | `2.0 / 2000` | `3.0 s` 引信不因黏附重設。靜態接觸以阻尼黏住，預設黏性下每個接觸步保留約 20% 線速度且停止自轉。接觸動態剛體時以彈性固定關節跟隨，排除角色滾球與彈板。脫手 `0.25 s` 後才可黏到原持有者。 |
| 觸發彈 | `1.4 / 2000` | `20.0 s` 保底引信，最後 `1.7 s` 預警。接觸引爆材質從生成起存在，雙方都須大於 `200 ms` 且形成有效接觸。排除投擲者與同投擲者的觸發彈。引爆靠材質與接觸條件，來源未設通用碰撞速度門檻。 |
| 地雷 | `1.4 / 5000` | 無倒數引信。可抓取，脫手 `1.25 s` 開始啟動提示，再過 `0.25 s` 加入感應材質。雙方物件大於 `200 ms` 且有效接觸才觸發，目標為玩家／一般物件，排除帶地雷防互爆材質的物件。感應用雷體接觸（原版盒體 `0.70 × 0.18 × 0.70`），`1.4` 是爆發半徑。直接命中分支可先於接觸啟動引爆。 |

接觸規則與直接受擊是不同路徑。觸發彈和地雷可被拳擊直接觸發。非拳擊命中可引爆五類武器，原版排入 `0.1–<0.2 s` 的隨機連鎖延遲並傳遞有效的肇事玩家。爆發球心比物件爆點低 `0.10`，區域維持 `0.05 s`。對區域內各剛體，距離衰減 `a = max(0, 1 − d/R)`，原始物理傷害幅值按 `M × a × 剛體質量` 累計。水平力分量乘 `0.5`，向上的分量乘 `2`，只改變施力向量。普通角色 HP 換算沿用 §1.5。 [接觸材質及爆發區域](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/bomb.py#L192-L271) [爆發命中](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/bomb.py#L360-L374) [幅值](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/bomb.py#L672-L698) [啟動、脫手與連鎖](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/bomb.py#L958-L1143) [距離施力](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/dynamics/rigid_body.cc#L887-L945) [黏附與雷體](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/prop_node.cc#L621-L689) [雷體尺寸](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/prop_node.cc#L311-L322)

### 2.2 道具箱與狀態交互

- **生成與領取**。標準模式開局便投放，之後每 `8 s` 在地圖錨點投放。預設箱在 `5.5 s` 開始閃爍，`7.0 s` 觸發消失，縮小演出 `0.1 s`。箱是可掉落彈跳的剛體，箱受一般拳擊保留，其他類型命中可摧毀。玩家接觸並回覆接受後才消耗箱子。抽選權重為三連、冰、拳、觸發、黏性各 3，地雷、盾各 2，醫療、詛咒各 1。正常抽選在詛咒後強制接醫療。 [投放排程](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1/_gameactivity.py#L1208-L1231) [權重](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1/_powerup.py#L43-L57) [相依抽選與箱生命週期](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/powerupbox.py#L145-L174) [箱體與領取](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/powerupbox.py#L249-L320)

| 道具 | 原版結果 |
| --- | --- |
| 拳套 | 出拳係數預設 `1.2 → 1.4`、冷卻 `400 → 300 ms`。一般玩家有時效時在 18 s 預警、20 s 恢復預設拳。 |
| 能量盾 | 補為 `650` 盾 HP。標準道具路徑有衰減，每 `0.5` 秒扣 `10`，即每秒 `20`，滿盾約 32.5 秒消失。護盾先吸收衝擊，破盾額外緩衝 `500` 傷害，超出才按剩餘比例衰減後傳入角色。尚有盾時拒絕凍結。 |
| 三連彈 | 同場容量從 1 提至 3，可用數依已在場的炸彈扣除。武器消失回補，時效結束按容量差額恢復。 |
| 冰／觸發／黏性箱 | 替換之後生成的彈種，原版一般玩家時效 20 s，先前已生成的炸彈保留自身屬性。地雷箱另加最多 3 個可用地雷。 |
| 醫療包 | HP 回滿，清除詛咒標記、材質和頭頂倒數，重置受擊統計。解凍由凍結計時控制。 |
| 詛咒箱 | 戴上詛咒後開始預設 5 s 頭頂倒數，同一詛咒不重啟。與另一名玩家有效接觸可提早自爆，實際扣 HP 的受擊排入約 0.05 s 的提前爆發。詛咒爆發半徑 `3.0`，醫療包先到則解除。 |
| 速度靴 | `v1.8.7` 的預設九種道具及箱型分派沒有速度靴。保留為本專案 `PowerupResource` 的擴充條目，原版對標權重為 0。 |

[角色道具分派](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L695-L839) [拳與盾預設](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spazfactory.py#L245-L260) [護盾計算](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L625-L660) [破盾溢傷](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L919-L990) [接觸詛咒](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spazfactory.py#L181-L195) [詛咒爆發](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1399-L1418)

- **冰凍與碎裂**。預設 `5 s`，冰凍中再次接到凍結訊息不續時。無敵或有盾拒絕凍結，冰爆先破盾時，之後的凍結按剩餘盾狀態判定。凍結後單次實扣傷害 `> 200`、HP 歸零或劇烈物理撞擊可直接碎裂死亡。冰彈的 `0.5×` 是初次爆發的幅值，碎裂是死亡分支，未見統一的冰凍受擊／擊飛倍率。M2 的加乘可作為可調校參數，對標起點保留 `1.0×` 的同等外加衝量，以碎冰及散開的剛體表現碎裂。 [凍結時間](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1/_messages.py#L179-L186) [凍結／解凍](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L842-L870) [碎裂條件](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1142-L1162) [物理碎裂條件](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L2431-L2476)

### 2.3 角色屬性與 M2 驗收

原版一般玩家共用 `1000 HP`、`impact_scale = 1.0`、容量 `1`、爆發基礎半徑 `2.0` 與同一移動邏輯。外型樣式可有不同碰撞體形狀，例如舊樣式 `frosty` 軀幹半徑 0.30、`pirate` 為 0.25、`kronk` 為 0.20。這些外型差異不賦予高血量、速度或抗冰凍。重型、輕型、抗冰等差異留作 `CharacterConfig` 可調欄，普通對標值均為 `HP倍率 1.0 / 速度倍率 1.0 / 冰凍時間倍率 1.0`。 [角色基礎數值](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L55-L104) [外型物理](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L7178-L7201)

在 Godot 以 `WeaponResource`、`PowerupResource` 與 `CharacterConfig` 保存規則。爆炸區以既定 Layer 6 遮罩偵測角色與道具，由 `EventBus` 發送爆炸事件供 Layer 5 的炸彈判斷連鎖。驗收比較中心、半徑中點、半徑外的結果，驗證冰爆破盾先後、凍結中再命中、地雷啟動前後、黏附目標銷毀、詛咒倒數與醫療包同時到達，以及容量回退時已有炸彈仍在場。單顆炸彈與單個道具只提交一次爆發或領取結果。

---

## 3. AI 兵種系統與經典競技場機關特性（由 `T-006` 補全）

### 3.1 AI 兵種與共用決策

以 Ballistica `v1.8.7` 的一般型為基準。表中距離為原版平面長度單位，「拳／投」指滿足攻擊條件後單次決策抽樣機率。分值欄為 `points_mult`，實際得分由模式決定。

| 專案兵種／原版參照 | 原版行為與數值 |
| --- | --- |
| 拳擊手／BrawlerBot | 步行貼近，輸入量 1.0，拳 0.90。投擲區間為空，黏在近戰距離內追拳。Lite 降為 0.60 移動與 0.30 拳。 |
| 標準炸彈兵／BomberBot | 普通彈容量 3，投擲區 `5–<9`，投 0.70、拳 0.30，投擲倍率 1.0。遠時接近，離手後撤。Lite 投 0.10、倍率 0.70，Pro 用拳套、跑動與倍率 1.30。 |
| 衝鋒兵／ChargerBot | 跑動、拳 1.00，最低起衝距離 10。過近且未在追擊可先拉開，原版近邊緣時可改為追擊。防近距亂轉。無投擲，分值 2。 |
| 黏性彈兵／StickyBot | 黏性彈容量 3，投擲區 `0–<4`，投 1.00、倍率 2.0；追擊區 `4–10`，會跑、拳 0.90，分值 3。 |
| 觸發彈兵／TriggerBot | 觸發彈容量 3，投擲區 `3.5–<5.5`，投 0.70、拳 0.75，走速輸入 0.30–0.50，分值 2。Pro 加入快步、拳套和倍率 1.30。 |
| 自爆兵／ExplodeyBot | 開局即詛咒，跑向目標，5 s 到期或遇玩家接觸可爆。無投擲，分值 4。另有取消倒數與加盾的既有變體。 |
| 重裝兵／BrawlerBotProShielded | 原版以重裝拳手作為對照。跑動、拳套、出生盾 `650`、拳 0.95，跑動門檻 4，分值 3。原版基礎類別沒有名為 Jugger 的獨立高 HP 規則，重裝先以盾與拳套辨識。 |

[基礎兵種參數與目標選擇](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spazbot.py#L67-L188) [炸彈兵、拳手、衝鋒兵與重裝參照](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spazbot.py#L577-L737) [觸發、黏性與自爆兵](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spazbot.py#L784-L906)

- **目標與提前量**。選最近活玩家，略過比自己低 5 以上的目標。選定後將位置、速度投影至 XZ。瞄點 `p目標 + v目標 × 距離 × 0.3 × lead`，通常遠投 `lead = 0.4–1.0`、近投 `0.1–0.5`。進入投擲狀態後，預定等待 `(0.8–<2.1 s) / throw_rate`，投擲距離大於 5 時先跳，再由抓取鍵釋放。攻擊距離小於 1.2（跑動 1.6）才抽拳擊。靜態兵在等待狀態只短暫調整朝向。 [目標高度、預測與放手](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spazbot.py#L161-L184) [投擲狀態](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spazbot.py#L266-L351) [狀態轉移與出拳](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spazbot.py#L398-L483)
- **懸崖與閃避**。原版以地圖 `is_point_near_edge` 輔助決定追擊／撤退，另有投彈離手後遠離目標的行為。所查共用決策未掃描腳邊炸彈或計算敵彈引信。M3 以可走區域與前方落腳探測限制追擊、後撤和側閃，探測距離至少覆蓋煞車距離 `v²/(2a) + 膠囊半徑`。當當前位置落在預測的爆發區且可安全抵達區外，優先選最短的安全側向路徑，避免被逼下懸崖。對無安全出口的案例，優先守住有支撐的有效路徑。
- **生成與波次接口**。原版 `SpazBotSet` 預設有 3 s 出生預告，出生後才納入活動清單。全清條件同時考慮存活與等待生成的 Bot。AI 每 `0.05 s` 更新五組中的一組，每組約 `0.25 s`。本專案由波次資料決定兵種、生成點與預告延遲，離場時取消延後生成與投擲。驗收擊倒最後一名現存 Bot、下一名仍在預告時，波次不得提前結束。 [地圖邊緣接口](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1/_map.py#L324-L337) [Bot 集合、生成與排程](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spazbot.py#L970-L1114)

### 3.2 六張經典競技場的量化參照

下表取原版地圖資料盒的全尺寸，以 `X × Z` 表示。關注盒供鏡頭使用，場外盒供越界判斷，兩者皆獨立於實際地表。高度是生成或旗座錨點的 Y 值。原版碰撞網格另載，橋面淨寬與坡面角度無法從關注盒或出生錨點直接推得。 [地圖資料與界線](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1/_map.py#L210-L324) [地形與材質](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/maps.py)

| 競技場 | 關注盒／場外盒 X×Z | 高低差、機關與地表 |
| --- | --- | --- |
| Doom Shroom | `21.35×14.67 / 27.75×22.99` | 出生錨點 `Y 2.30–2.40`，隊伍錨點橫距 `12.32`。圓盤邊緣以半軸 `8×5` 的橢圓判斷，奔跑時縮至 `1/1.4`。普通支撐地表，下方柄部碰撞屬死亡材質。 [錨點](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/mapdata/doom_shroom.py) |
| Bridgit | `19.15×8.44 / 27.42×19.52` | 兩側出生錨點橫距 `11.03`、高度差約 `0.05`。窄橋兩側有掉落區，特定路段配獨立彈擋。橋面為普通支撐，`friction=10` 套在下方帶死亡材質的背景碰撞。 [錨點](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/mapdata/bridgit.py) |
| Hockey Stadium | `30.80×13.88 / 35.16×21.53` | 近水平冰面，出生錨點 `Y 0.02–0.04`。左右球門區各約 `0.43×1.60×3.00`（XYZ）。冰面材質摩擦參數 `0.01`，開啟角色冰球移動分支。 [錨點與球門盒](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/mapdata/hockey_stadium.py) |
| Football Stadium | `29.82×18.89 / 42.10×29.77` | 隊伍出生錨點橫距 `19.86`、高度差約 `0.01`。近水平一般支撐面，兩端達陣區的 X 厚、Y 高均約 `2.0`，Z 寬為 `12.97／13.12`，AI 邊界盒 `22.48×8.99`。 [錨點與達陣區](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/mapdata/football_stadium.py) |
| Crag Castle | `16.74×11.60 / 22.96×14.18` | 低處出生約 `Y 7.55–7.58`，高處旗座／附近出生約 `Y 9.32–9.36`，相差約 `1.8`。普通支撐，另有邊緣彈擋碰撞。 [高低層錨點](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/mapdata/crag_castle.py) |
| Rampage | `19.90×8.16 / 23.55×12.08` | 長條屋頂擂台，AI 安全盒 `12.58×3.61`，出生高度約 `Y 5.05`、隊伍橫距 `10.58`。普通支撐，屋頂有獨立彈擋與場外下墜判定。 [錨點與安全盒](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/mapdata/rampage.py) |

### 3.3 M3 灰盒驗收

- 以尺寸比例、通道瓶頸、易墜邊緣、低摩擦與跨高度通行設計本專案的場地。雙向窄通道起點可取 `1.5 m`（兩個直徑 0.70 m 膠囊與餘量），高台起點可取約 `1.8 m` 的總高差，以斜坡或多段落腳點銜接。量測通行淨寬、各段高度與落點，驗證雙向會車、連續斜坡和可落腳的跳躍連結，場外由既定死亡區處理。
- 以相同放手速度比較一般地表與冰場滑距，再以冰球或物件撞板回彈驗證材質。建圖時將出生、道具、球門及 AI 安全邊緣保存於場地資料，逐一檢查支撐面、死亡區、出生點重疊與兩端可達性。八名 Bot 在地圖群上使用預算內的分組更新，跑動探測與待爆區優先於攻擊輸入。

---

## 4. 玩法模式、關卡規則與計分系統（由 `T-007` 補全）

### 4.1 死鬥、淘汰與重生

- **Death Match** 支援混戰與雙隊。開局以「每人擊殺目標（預設 5）× 最大隊伍人數（至少 1）」定隊分門檻。敵隊擊殺 +1。混戰自殺 −1，預設最低 0。雙隊自殺／誤殺己隊時對方 +1。死亡事件若無有效擊殺者，仍安排重生。首隊達門檻後約 `0.5 s` 結算，保留近同時擊殺形成平手的可能。時限預設關閉，可選 1／2／5／10／20 分鐘。 [死鬥設定、計分與結束](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/deathmatch.py#L41-L206)
- **Elimination** 預設每人 1 命，可選 1–10。死亡扣一命，存量歸零停止重生。雙隊可選平衡總命數、或 Solo 輪替讓每隊同時只有一名上場。存活隊伍少於 2 時，等待約 `0.5 s` 再結算。結果以隊伍存活時間表示，被淘汰隊記錄自開局到全隊耗盡生命的整秒，存活隊保留未淘汰狀態。 [淘汰設定與總命數](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/elimination.py#L222-L385) [死亡、輪替與結束](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/elimination.py#L550-L646)
- **共用重生**。會使用標準計時器的模式，以隊伍人數 `1／2／3／≥4` 對應 `3／5／6／7 s`，乘 `Respawn Times`（預設 1），至少 1 s 並取整秒。結束後取消待重生。模式使用個別重生策略時以各節為準。 [標準重生函式](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1/_gameactivity.py#L1071-L1117)

### 4.2 旗幟與佔領模式

| 模式 | 原版計分與邊界 |
| --- | --- |
| Capture the Flag | 雙隊，預設 3 次奪旗勝出。敵旗進己方基地且己旗在家 +1，若敵旗已在基地，己旗歸位時也可成立。離基地且無人持有才扣閒置倒數（預設 30 s），己隊觸碰掉落己旗預設立即歸位，可設定每 0.1 s 檢查的觸碰時間。掉出場外或回收後約 0.1 s 重新立旗，得分後清理離基地的旗與計分狀態。持旗沿用持物禁一般奔跑，未見固定的 CTF 速度倍率。 |
| King of the Hill | 中央固定旗區（一般球形半徑 1.8），預設每隊累積 30 s。每秒檢查活人，有且僅有一隊佔區時該隊計時 −1 s，多隊爭奪或無人時保留進度。隊員數不倍率加速，角色多部位接觸須去重。先到 0 的隊伍獲勝，時限到以累積佔領時間排名。 |
| Keep Away | 中央生成可抓取中立旗。只有一個隊伍持旗時每秒使隊伍計時 −1 s，多隊共同持有或無人持有停止計時。預設累積 30 s，旗放下 20 s 或掉出界後重置至起點，個人持有統計與隊伍倒數分開。 |

[CTF 設定與計分](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/capturetheflag.py#L105-L179) [落旗、接觸與歸位](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/capturetheflag.py#L316-L428) [回收狀態](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/capturetheflag.py#L461-L542) [山丘占領](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/kingofthehill.py#L175-L319) [Keep Away](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/keepaway.py#L152-L303) [中立旗逾時](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/flag.py)

### 4.3 球類與流星雨

- **Football／本專案炸彈足球**。原版雙隊 Football 在 Football Stadium 使用可搬運的旗當作球，旗進入對手達陣區便給進攻方 `+7`，預設 21 分（3 次達陣）。得分物件鎖定，1 s 後移除，依旗的死亡原因走立即或 3 s 的重開分支。掉旗 20 s 回收，最後持有者如屬得分方獲個人 50 分。原版的得分演出有閃光、隊伍慶祝與歡呼。M4 的 Bomb Ball 以可受爆炸推力的球體表現這個模式，達陣體積沿 §3 的尺寸參照設計，球體彈性由資源校準，進球煙花只作演出。 [達陣物件與設定](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/football.py#L55-L120) [得分與重置](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/football.py#L250-L355)
- **Hockey**。球門區只接收冰球，本方防守端進球由對方 +1，預設先得 1 分勝。冰球為低摩擦場上的圓柱（球體材質摩擦設定 `0.5`、冰面 `0.01`），只能用碰撞、拳或爆發推動，抓取事件被排除。進球鎖定該冰球，1 s 後移除，尚未結束時約 3 s 後於中心再開球。冰球出界直接回原點，無入門得分；得分隊的最後觸球者可得個人 100 分。 [冰球物件與設定](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/hockey.py#L39-L135) [材質與球門](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/hockey.py#L174-L228) [得分與回球](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/hockey.py#L313-L427)
- **Meteor Shower**。原版 Rampage 上禁拳、炸彈與抓取，死亡不重生，禁止中途加入。一般速度開局 3 s 後啟動第一組的計時排程。每組 1–2 顆普通彈，相隔 `0.1 s`，出現高度 `Y=11`，向場中央有速度偏置。組間時間 `(1.0–<1.2) × T`，`T` 初值 2 s，依人數每 `2.5 s`（1–2 人）或 `5 s`（>2 人）乘 `0.9`，下限 `0.01 s`。Epic 將起始及加速排程的延遲乘 `0.25`。對戰剩一隊或合作無人存活即結束，各隊以最長個人存活毫秒數記分；仍存活者在結算有 1 s 的排名修正。原版未見落點預警圈，M4 可加地面危險圈並限制同時活躍物件，讓加速曲線維持可讀。 [流星雨資格、節奏、掉落與計分](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/meteorshower.py#L33-L276)

### 4.4 合作波次與難度

| 關卡 | 原版固定波次規則 |
| --- | --- |
| Onslaught Rookie | Courtyard，6 波。先用衝鋒兵，之後混入輕型拳手和定點投彈手，多人時增加若干指定生成。無 TNT，首個錨點道具為地雷，排除一般詛咒抽選。 |
| Onslaught Pro | Doom Shroom，6 波。從普通拳手、炸彈兵混隊開始，以較高威脅的觸發、衝鋒／帶盾變體進階。啟用 TNT，排除一般詛咒抽選。 |
| Onslaught Uber | Courtyard，6 波。定點 Pro 炸彈兵與自爆兵開場，混入衝鋒與帶盾變體。首個錨點投詛咒箱，啟用 TNT，允許全部原版道具。 |
| Runaround Pro／Uber | Tower D，各 6 波。每個 Bot 選高、中或低路徑，從對應引導區前往出口。Pro 從普通炸彈兵起步，Uber 從觸發彈兵與 Pro 拳手施壓，後段混合帶盾、黏彈及自爆。原版無 Runaround Rookie 預設，M4 可用較疏的單線波次作入門資料。 |

[Onslaught 地圖映射](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/onslaught.py#L171-L184) [Rookie／Pro／Uber 波次與道具](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/onslaught.py#L374-L789) [Runaround 難度](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/runaround.py#L50-L64) [Runaround 固定波次](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/runaround.py#L225-L486)

- **Onslaught 生存與計分**。出怪預告第一波約 3.973 s、後續約 2.648 s（另計波次內間隔），最後待出生與活動敵人都消失才清波。全員死亡判敗。陣亡者在波次小於 10 時最快下一波重生，波次 10–14 等兩波，從第 15 波起等三波。擊殺積分取敵人的 `points_mult` × 5 或 10（依其受擊統計），另有時間和無傷加分。時間獎金初值為該波 `Σ(points_mult × 20)`，每秒剩 `int(舊值 × 0.93)`；仍存活且沒受傷的玩家可獲 `Σ(points_mult × 5)` 的無傷獎勵。 [波次結算與獎金](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/onslaught.py#L1049-L1261) [擊殺與延後重生](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/onslaught.py#L1475-L1555) [全滅](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/onslaught.py#L1633-L1639)
- **Runaround 防線與計分**。開局 10 點防線。活的 Bot 到出口時移除該 Bot、扣 1 點防線、不給擊殺分並取消當波無漏怪獎勵。防線歸零失敗，固定波次全清且防線存續即勝利。個人死亡等待 `2 + 初始玩家數` 秒後重生。剩餘防線在成功結算時每點加 30 分。 [出口與防線](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/runaround.py#L538-L578) [清波與防線獎金](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/runaround.py#L742-L853) [路徑及重生](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/runaround.py#L1234-L1345)

M4 由 `GameModeRule` 決定計分、重生、地圖資格與波次資料。驗收同幀互殺、最後一命、兩隊同時入佔領區、己旗最後歸位、球門持續重疊、最後一個 Bot 尚在生成、漏怪與清波同幀。回合結果經 `EventBus.round_ended` 一次鎖定。

---

## 5. UI/UX 介面架構、HUD、鏡頭、特效與音效清單（由 `T-008` 補全）

### 5.1 由主選單到結算

| 階段 | BombSquad `v1.8.7` 參照 | 本專案 M6–M7 |
| --- | --- | --- |
| 主選單與模式 | 遊玩入口分單人／合作、雙隊及混戰。對戰瀏覽預設與自訂清單，可由清單縮圖和播放選項查看將使用的地圖。合作各關顯示進度及對應難度。 | 主選單提供遊玩、設定和操控說明。遊玩依三種對局類型切換，列出有效清單、地圖縮圖、隊伍／分數條件及 Epic 開關。無相容地圖時鎖定開始並說明原因。 |
| 加入與角色 | 選定對局選項後進入加入／準備畫面。各裝置的選角器選隊伍和角色設定檔並確認；角色預覽與圖示反映隊色、身體色和強調色。 | 清單和競技場預覽後，最多八名玩家以各自裝置加入、切隊、選角／雙色、準備或取消。主控開始後才鎖定名單；掉線解除該席準備狀態，返回可保留既有選擇。 |
| 開場、對局、暫停 | 進入活動後由模式顯示規則、記分與倒數。遊戲內選單提供繼續，依身分提供離開玩家、離開派對或結束對局。 | 顯示短規則與開場讀秒，同一回合的計時、重生及得分皆由模式資料掌管。暫停頁可繼續、調音量及畫質、改鍵或離開；回到遊戲時把焦點交還原裝置。 |
| 單局結算、系列結算 | 回合結果接計分畫面，雙隊顯示當局和系列積分、玩家擊殺與死亡紀錄。系列勝利頁在團隊組別顯示勝隊 MVP，另以最高擊殺及死亡統計給獎。 | 終局先鎖定成績，再做慢動作／鏡頭演出。單局可繼續清單；系列終局進原創 3D 頒獎台，依排名列前三名，有效名次少於三人時只用已有席位。分列 MVP、最多擊殺與趣味獎項，平手依模式規則保留並明示。可略過演出、再戰或回主選單。 |

[原版遊玩入口](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bauiv1lib/playdocui.py#L207-L242) [清單預覽](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bauiv1lib/playlist/browserdocui.py#L521-L556) [裝置準備流程](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1/_lobby.py#L1016-L1146) [暫停、退出與繼續](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bauiv1lib/ingamemenu.py#L442-L507) [系列輪播與回合結果](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1/_multiteamsession.py#L235-L307) [原版系列獎項](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/activity/multiteamvictory.py#L172-L323)

**配色與焦點**。原版圖示與角色材質具獨立 `color`、`highlight` 欄。有隊色的房間會用隊色作基本辨識，並調整高光避免與敵隊過近。本專案用雙通道遮罩分配主色與點綴色，低光、冰凍或受擊閃白時仍保留隊伍外框或方向標記。預覽、局內和頒獎台使用同份 `CharacterConfig` 與本機 Profile，`ThemeConfig` 控環境光與介面配色，由 `user://` 保存。主選單、準備與結算均以鍵盤、手把、觸控／滑鼠提供確認與返回，同一動作避免雙重觸發。 [雙色設定檔](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bauiv1lib/profile/edit.py#L906-L944) [保存雙色](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bauiv1lib/profile/edit.py#L1026-L1070) [隊色與高光](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1/_lobby.py#L1379-L1422)

### 5.2 局內空間 HUD

- **頭頂資訊**。原版有名牌／隊色、計分跳字、詛咒整秒倒數及受傷後才顯示的生命條。生命條普通淡出 `2.0 s`、碎裂時 `1.0 s`，受擊後 `0.1 s` 顯示舊值至新值的差，平滑傷勢在 `0.4 s` 後開始追上。死亡名牌淡出，旗與中立目標以動態色與倒數表示歸屬。 [詛咒顯示](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L4863-L4895) [名牌與受擊條](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L5044-L5199) [旗區狀態](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/kingofthehill.py#L270-L301)
- **專案 HUD**。頭頂顯示名牌、受擊血條、盾量與詛咒。腳下隊色方向圈提供方向與角色識別。投影前檢查鏡頭前向深度，鏡頭後方或遮蔽時隱藏空間標籤。旗或球離屏時才以安全框內的箭頭提示方位，避免鏡頭後方投影反轉。固定 HUD 顯示隊伍分數、時限、重生、模式進度、波次或防線。詛咒、旗返、倒計時和引信均從已存在的狀態時間推導。
- **炸彈與凍結提示**。原版常規三秒彈的引信長度由 1 線性降至 0，繩端位置與紅色亮斑跟著炸彈，每步更新至引信頭。觸發彈最後 1.7 s 另有預警音和亮燈，地雷以啟動閃爍區分可感應時機。M6 在一般倒數彈最後 `0.5 s` 追加小幅縮放與紅色脈衝，配合火花提示；結冰用冷色材質與輪廓和碎裂粒子區分，顯示依遊戲狀態，演出不得延長引信或凍結時間。 [引信及預警](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/bomb.py#L849-L926) [引信節點與亮斑](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/bomb_node.cc#L63-L101)

### 5.3 動態群組鏡頭

- **原版策略**。鏡頭以 `AreaOfInterest` 球的中心／半徑取界限，先把中心約束至關注盒且保留半徑，再用相機空間估計各關注球的水平及垂直角域。按實際長寬比選限制較嚴的一軸，平滑跟隨目標與 FOV。外擴 FOV 權重約為內收的 2.5 倍。無關注球回關注盒中心，基礎 FOV 取水平 45°、垂直 30°；地圖關注盒只限制鏡頭，不判定死亡。 [AOI 取界與角域](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/base/graphics/support/game_camera.cc#L229-L520) [平滑係數](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/base/graphics/support/game_camera.cc#L601-L645) [長寬比與 FOV](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/base/graphics/support/game_camera.cc#L901-L948)
- **專案構圖與縮放**。以有效存活玩家的碰撞體與關鍵目標取包圍盒，優先包含側邊落差與可走路徑。用 `padding_margin` 擴出讀圖空間，灰盒起點為 `1.0 m` 或視窗內約 8% 邊距。以水平與垂直 FOV 兩個約束取足以框住包圍盒的較遠相機距離，較窄畫面單獨重算。灰盒起點使用外擴半衰期 `0.12 s`、內收 `0.35 s`，以 `1 − 2^(−Δt/t半衰)` 平滑距離，截切前優先外擴。只有一名玩家時保留最小取景尺寸；全員死亡或等待重生時平滑返回場地構圖。用 Layer 8 `camera_blocker` 取得安全目標位，地形遮擋使角色裁切時改用備用機位，避免用劇烈搖晃補償。驗收多人分散到四角、邊緣墜落、單人、全滅及窄長比切換。

### 5.4 Hitstop、震動、慢動作與特效

- **原版回饋**。普通爆發呼叫全局震動幅值 1，TNT 為 5。鏡頭以阻尼衰減並可關閉。切換 Epic 時原版主機模擬速度 `0.32×`、聲效全局音高 `0.4×`。擊中以音效、閃白、火花與反衝呈現，查閱的基礎拳擊／爆發流程未設每擊固定 Hitstop 時間，震動呼叫也未依距離傳參。 [爆發震動](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/bomb.py#L642-L649) [相機阻尼](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/base/graphics/support/game_camera.cc#L712-L737) [慢動作與音高](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/globals_node.cc#L495-L513)
- **專案校準起點**。輕／重擊的 Hitstop 先取約 `16.7／33.3 ms`，只延後受擊表現層及鏡頭恢復，保持遊戲輸入與物理動作可在目標時間處理。鏡頭衝量先用 `A × clamp(1 − d/R, 0, 1)²`（`d` 為事件到鏡頭關注點的距離，`R>0` 為可感知範圍），同幀合併後限制在 `camera_shake_max`，玩家可調強度或停用。Epic 全局模擬以 `0.32×` 為基準。非 Epic 的終結演出先取 `0.45×`、`0.35 s` 真實時間，以結果鎖定後的表現為主，切場、取消或跳過演出時恢復 `Engine.time_scale = 1.0`。倒數與視聽提示採各自指定的時鐘，重設時一併還原。
- **尾跡及粒子**。原版爆炸分別產生快速增亮與擴大的光源、衝擊光、火花、煙塵與碎屑。M6 用 Godot `Trail3D` 在炸彈脫手後與重拳有效窗顯示短尾跡，優先用時間限制（炸彈約 `0.20 s`、拳約 `0.10 s`）。原地停住、接觸或判定窗結束即停止產生，物件池重用前清除上一段尾跡。爆發用短閃光、球體膨脹煙團及少量火花；冰爆與碎裂使用冰晶噴濺，受擊只閃白必要材質。事件同幀合併並限制活躍粒子（≤400），效能降級先減少煙屑、次要光源與透明層，保留引信、危險區與命中提示。 [原版爆發光與碎屑](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/bomb.py#L376-L639) [冰碎裂](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1420-L1471) [Godot 4.8 Trail3D](https://docs.godotengine.org/en/4.8/classes/class_trail3d.html)

### 5.5 音效、音樂與驗收

| 聲音分類 | 觸發與層次 |
| --- | --- |
| 角色與物理 | 腳步、急轉滑步、起跳、落地、出拳揮空、輕／重命中、受擊、墜落叫聲、重生。位置音效與局部衝擊強度對應，保留無敵格擋的獨立音色。 |
| 武器與道具 | 炸彈滾動／觸地、持續引信、觸發彈預警、地雷啟動、黏附、爆響及掉落碎屑；冰爆嘶聲、凍住、碎裂；拾取、治療、增益結束、盾開／受擊／破盾及詛咒。 |
| 比賽提示 | 開局、最後倒數、爭奪、得分、達陣／冰球汽笛、清波、勝負與頒獎。優先播報需立即反應的事件，遠距同類撞擊合併。 |
| 音樂與混音 | 主選單、一般對戰、Epic、合作攻防、最後 `15 s` 與結算配置音樂狀態。專案首輪以 `0.35 s` 淡入淡出、局部重複音效音高 `0.95–1.05×` 為校準值。播報、基本計時訊號維持可辨識的音高，重要提示優先於物件碎屑。同一聲源離場歸池，不留下音效循環。 |

**PO 聲音決定（2026-12-17，適用 `T-604`、`T-605`）**

- **素材來源**。准許下載 CC0（可商用、免署名）素材，並在音檔所在資料夾的 `CREDITS.md` 逐檔記錄檔名、來源網址與授權。找不到合適素材就用程式合成，不得停工。禁止使用 BombSquad 原版音檔或授權不明的素材。
- **配樂**。主選單、一般對戰、Epic、合作攻防、最後 `15 s` 與結算各一首，共 6 首，風格為輕快搞笑的派對風。
- **播報員語音**。先用英文，只做倒數、開始、勝負。其餘比賽提示用音效，不配語音。

原版爆炸從多個樣本抽選，出拳與腳步亦有分級或樣本變體。專案以 `EventBus` 事件驅動 SFX 池與畫面元素，音效與音樂依上述 PO 決定取材，特效造型使用本專案素材。 [武器音效樣本](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/bomb.py#L139-L285) [角色與護盾](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/actor/spazfactory.py#L115-L227) [冰球音效](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/hockey.py#L173-L206) [合作波次音效](https://github.com/efroemling/ballistica/blob/v1.8.7/src/assets/ba_data/python/bascenev1lib/game/onslaught.py#L186-L191)

M6／M7 驗收時逐一跑過三種玩法入口、裝置離開與重新加入、窄／寬視窗、局內切換暫停、顏色保存及系列終局。測試多處同時爆發、快切場與終結瞬間輸入，驗證鏡頭與音效回收、幀預算與輸入延遲；完整 iPhone XR/XS 平均 50 fps 仍依里程碑真機規則驗證。

---

## 6. PO（總監）手感翻譯字典（Director Prompt Dictionary）

手感字典統一維護在 `docs/parity/PLAN.md` §12.4，避免兩份不同步。PO 已微調的數值見 `config/po_feel.json`，優先於本文件。
