# DESIGN_ACTIVE.md — 當前有效玩法與美術規格（BombSquad 模仿基準）

> **文件狀態**：活躍規格（Active）。
> **M0 任務指令**：`T-004` 至 `T-008` 需透過檢索與遊戲機制分析，將 BombSquad 的完整設計細節填入以下五大章節（`§1`–`§5`），作為 M1–M8 開發的唯一依據。未來 PO 決定大幅改版時，將本檔備份至 `docs/archive/deprecated_specs/` 後覆寫。

---

## 1. 核心操作、物理手感與隱藏細節（由 `T-004` 補全）

**研究基準**取 Ballistica `v1.8.7` 的 SceneV1 C++ 物理與公開 `main` 的 Python 角色、裝置規則。原版每個模擬步為 8 ms。教學回放沿用舊版肢體與部分舊參數。下列原版數值沿用來源單位，M1 採 Godot 公尺制與 60 Hz 物理步進。 [版本標籤](https://github.com/efroemling/ballistica/releases/tag/v1.8.7) [模擬步長](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/scene_v1.h#L526-L546) [肢體與教學相容分支](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L7334-L7369)

### 1.1 四鍵、移動與跑步慣性

| 操作 | BombSquad 一般角色 |
| --- | --- |
| 移動 | 二軸方向與力度。新版移動輸入限制向量長度為 1，避免滿推斜向額外加速。 |
| 跳躍 | 按下觸發一次起跳。跳鍵也可依裝置同時送出奔跑訊號。 |
| 拳擊 | 空手出拳，持物時投出手上物件。 |
| 炸彈 | 空手時生成可用炸彈並拿在手上，持物時按下投出。 |
| 抓取 | 空手發出近身抓取判定，再按投出手上物件。 |

鍵盤四個動作鍵同時更新 `run`，其他符合鍵位規則的按鍵也可供奔跑。手把可配置奔跑鍵及類比扳機。續按奔跑與移動會逐步加速。 [角色輸入](https://github.com/efroemling/ballistica/blob/main/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L315-L468) [持物分支](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L1017-L1165) [鍵盤](https://github.com/efroemling/ballistica/blob/main/src/ballistica/base/input/device/keyboard_input.cc#L246-L365) [手把](https://github.com/efroemling/ballistica/blob/main/src/ballistica/base/input/device/joystick_input.cc#L1106-L1128)

- **加速與煞車**。原版以軀幹下方的滾球馬達驅動。在平地，目標角速度量級為 `7.68 + 15 × gear × gas`，其中 `gear = clamp(平滑後的滾球速度 / 7, 0, 1)`，速度上升／下降時前值權重分別為 `0.985 / 0.94`。`gas` 以 `sqrt(run)` 為目標，方向輸入很小時再縮減目標。補油每步保留前值 `0.95`，同條件下約 360 ms 達到 90%。失去奔跑條件每步扣 `0.02`，持物與離地各可再扣 `0.05`。方向輸入與剩餘油門愈小，地面煞車愈強。放開方向後仍會短滑。半徑 `0.30` 的球在無滑移假設下，步行與滿檔滿油門兩端約為 `2.30 / 6.80` 長度單位／秒，僅供換算參考。 [油門與方向](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L1970-L2059) [滾球馬達與煞車](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L3023-L3109) [滾球尺寸](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L2910-L2926)
- **急轉滑步**。奔跑時把新方向的反向分量按 `gas` 削弱，再和上一步方向混合、恢復目標向量長度。前值權重為 `0.975 × (0.9 + 0.1 × gas)`，軀幹速度低於 2 時再乘 `速度 / 2`。所以低速能快轉，高速 90° 轉向有弧線，180° 換向會多走一小段。持物、固定站位及冰球模式會關閉一般奔跑，投擲後也需超過 200 ms 才可再加速。 [轉向、奔跑條件](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L1986-L2063)

### 1.2 跳躍、空中控制與硬直

- **原版起跳**。角色層冷卻 250 ms。一般跳躍把滾球的彈簧錨點往下移 `0.30`，維持 7 步（56 ms），目前肢體設定同時用原懸吊剛度的 `0.4`、阻尼的 `0.2`。點按也會完成完整的推蹬，落地反力決定起跳。這裡的 `0.30` 是推蹬行程，實際頂點高度須按同一平地與角色量測。離地後逐步失去平衡與驅動，常態地面煞車停用，保留起跳動量與有限的朝向微調。 [跳躍冷卻](https://github.com/efroemling/ballistica/blob/main/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L185-L201) [推蹬設定](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_physics_tuning.h#L242-L256) [懸吊、平衡與煞車](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L2618-L2646) [滾球驅動](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L2928-L3109)
- **衝刺與翻滾**。四鍵角色的衝刺由奔跑油門控制。讀到的基礎角色輸入與狀態沒有獨立 Dive/Roll、翻滾無敵幀或固定翻滾後搖。翻倒來自物理碰撞或失衡。新行為分支中，平滑後的偏航角速度絕對值超過 10 並累積逾 120 步會自暈，低於門檻時每步扣 2。普通跳躍冷卻、投擲後的奔跑限制及受擊倒地屬不同時間窗。初始無敵預設 1 秒。 [四鍵與無敵屬性](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L521-L574) [旋轉失衡](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L2602-L2651) [出生保護](https://github.com/efroemling/ballistica/blob/main/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L140-L168)

### 1.3 輕拳與助跑重拳

- **原版判定**。同一拳鍵，站定出拳以基礎威力為主，助跑或空中旋身用已有動量加成。拳擊計數 35 步（280 ms），按下後經過 `> 80 ms` 才建立半徑 `0.25` 的拳點球形區域，球心在拳點下移 `0.10`。一次出拳每個目標最多命中一次，倒地可中斷出拳。拳擊冷卻／威力倍率的預設回退值為 `400 ms / 1.2`，拳套為 `300 ms / 1.4`，兩組皆可由上游設定調整。 [拳的時序](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L3114-L3145) [計數常數](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L352-L355) [出拳與去重](https://github.com/efroemling/ballistica/blob/main/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1126-L1188) [拳套與冷卻](https://github.com/efroemling/ballistica/blob/main/src/assets/ba_data/python/bascenev1lib/actor/spazfactory.py#L225-L235)
- **蓄積與擊退公式**。令 `s = |軀幹線速度|`、`w = min(|偏航角速度|, 25)`。線／角蓄積量 `L / A` 和其變化量 `dL / dA` 每步依序更新如下。低速時，`L` 再乘 `0.9 + 0.1 × s/5`（`s < 5`），`A` 再乘 `0.8 + 0.2 × w/5`（`w < 5`）。`t` 為按下後經過的毫秒，`p` 在前 200 ms 為 `0.85 − 0.15 × cos(2πt/200)`，之後為 0。令 `k` 為威力倍率，`L有效` 在 `s < 0.01` 時為 0，其餘為 `L`。 [動量濾波](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L2080-L2123) [角動量基值](https://github.com/efroemling/ballistica/blob/main/src/ballistica/scene_v1/node/spaz_node.h#L197-L205) [線動量輸出](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L7404-L7423)
  - `dL ← 0.95 × (dL + 0.004 × s)`，`L ← 0.96 × (L + dL)`。
  - `dA ← 0.965 × (dA + 0.0004 × w)`，`A ← 0.92 × (A + dA)`。
  - 近身拳的力幅 `M = 110 × (k × p) × [k × (0.2 + A)] + 40 × (k × p) × L有效`，此式以受擊者的 `impact_scale = 1` 為例。擊退沿拳點速度方向，垂直分量乘 2，再整體乘 1.8。原始傷害 `D = 5 × M` 用於下節的 HP 與暈眩。若命中點最接近頭部則對頭部施力，其餘對軀幹施力。第一個有效命中時，出拳者有一筆逆向反作用。 [拳命中訊息](https://github.com/efroemling/ballistica/blob/main/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1146-L1206) [力幅與方向](https://github.com/efroemling/ballistica/blob/main/src/ballistica/scene_v1/dynamics/rigid_body.cc#L790-L834) [命中部位與傷害](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L1710-L1759)

### 1.4 抓取與甩彈動量

- **抓取判定**。角色頭與軀幹中心的中點，沿頭部前方偏移 `0.30`，建立半徑 `0.70` 的球形判定。從按下算起約 8 步（64 ms）後生效 1 步，空手再抓的計數總長 44 步（352 ms）。炸彈與符合碰撞規則的角色可被抓起，無敵角色拒絕抓取。一般角色可在清醒時被抓，抓起當下平衡歸零，持物由軀幹上的彈簧關節帶動。查閱到的基礎抓取流程沒有清醒目標專用的定時掙脫。持有者受實際 HP 傷害或死亡時掉落物件，物件消失時解除持有。 [抓取計數、範圍](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L3312-L3379) [抓取目標與受擊掉落](https://github.com/efroemling/ballistica/blob/main/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1045-L1059) [抓取篩選](https://github.com/efroemling/ballistica/blob/main/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1208-L1244) [關節與握點](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L7485-L7572)
- **原版投擲力**。投擲當下鎖住平滑後的方向輸入，令 `a` 為映射到單位圓後的力度，`T` 為持有至投擲的毫秒數。一般投擲係數 `P = 0.8 × (0.6 + 0.4 × a) × (0.4 + 0.6 × clamp(T/500, 0, 1))`。釋放關節後約 50 ms 內，物件受力約為 `1.15 × (P − 0.1) × F`（常態 `P ≥ 0.1`，垂直分量取正）。無方向輸入時，`F` 取軀幹局部 `(0, 60, 60)` 轉世界座標。有方向時朝鎖定的輸入方向施力，滿軸輸入為水平 50、向上 80（施力向量仰角約 58°），力度不滿 0.1 時與無輸入向量混合。仍按住炸彈鍵並用另一鍵投出時，水平力反向縮為 20%，向上力也縮為 20%。 [鎖定方向與短持修正](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L1525-L1568) [釋放及施力](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L2653-L2657) [投擲力與反向輕拋](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L3233-L3309)
- **速度如何疊加**。新生炸彈先繼承軀幹線速度，持有期間由關節傳遞角色平移與旋轉。忽略碰撞、重力與阻力時，施力窗後的速度近似 `v脫手 + Σ(F實際 × Δt) / m`。真正的出射仰角由最終速度的垂直與水平分量決定，助跑可延長同向投擲，跳起會帶入上升速度，轉身則可帶出切向速度。原版來源支持關節傳遞動量，旋轉加成無獨立的固定倍率。 [生成速度](https://github.com/efroemling/ballistica/blob/main/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1252-L1286) [軀幹速度來源](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L7262-L7268) [持有關節](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L7532-L7551)

### 1.5 HP、暈眩、倒地恢復與場外

- **原版雙軌**。標準 HP 為 1000，常規無盾衝擊扣 `int(0.22 × D)` HP，HP 歸零即死亡。一般角色的 `behavior_version ≥ 2` 分支以原始物理傷害 `D` 更新剩餘暈眩計數 `K ← min(26, max(K, int(0.02 × D) − 24))`。較小命中不累加到門檻。足以產生正數 `K` 的命中立即進入倒地，教學舊版使用 `40 / 20`（上限／扣除量）。落地撞擊另有平面傷害與獨立暈眩，例如強度 `i` 對應平面傷害 `50 × i` 與暈眩候選 `int(0.07 × 50 × i)`。 [角色預設、行為版本](https://github.com/efroemling/ballistica/blob/main/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L55-L169) [無盾傷害換算](https://github.com/efroemling/ballistica/blob/main/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L926-L950) [扣血與死亡](https://github.com/efroemling/ballistica/blob/main/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1071-L1108) [暈眩更新](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L1620-L1629) [常規衝擊暈眩](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L1741-L1764) [撞擊自身](https://github.com/efroemling/ballistica/blob/main/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1374-L1386)
- **倒地與起身**。倒地時平衡歸零、停止一般角色操作，站立關節的回正力消失，頸部變軟且支撐球縮小。落地時按場景步序每 5 步減一點 `K`，滯空時每 10 步減一點（40／80 ms）。常規 26 點約 1.04 秒落地或 2.08 秒滯空，實際依接觸切換與步進相位略異。計數清零後，由恢復的平衡、懸吊和站立關節把身體扶正，現行肢體設定有 25 步（0.20 秒）支撐球低摩擦滑移。死亡角色不減暈、不起身。 [倒地與回正](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L2593-L2651) [站立關節與支撐球](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L2874-L2940) [恢復摩擦](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L5564-L5570)
- **場外判定**。一般角色每步用頭部剛體位置檢查場景三軸界線。離開平台仍可在界內下墜或回到支撐面，一旦收到越界訊息即依 `FALL` 死亡，HP 及暈眩狀態不抵銷判定。基礎角色流程未見邊緣自動懸掛或越過死亡界線後的寬限。 [角色越界檢查](https://github.com/efroemling/ballistica/blob/v1.8.7/src/ballistica/scene_v1/node/spaz_node.cc#L3385-L3392) [場景界線](https://github.com/efroemling/ballistica/blob/main/src/ballistica/scene_v1/support/scene.cc#L260-L268) [墜落死亡](https://github.com/efroemling/ballistica/blob/main/src/assets/ba_data/python/bascenev1lib/actor/spaz.py#L1092-L1108)

### 1.6 M1 實作與驗收基準

以下數值作為首輪灰盒校準起點。由 `FeelConfig`、`CharacterConfig` 及對應武器資源供值。

| 任務 | 實作與驗收 |
| --- | --- |
| T-102 移動／跳躍 | 平地步行／跑步先取 `2.3 / 6.5 m/s`，水平驅動速度每步最多改變 `加速度 × Δt`。步行／跑步加速度起點 `18 / 12 m/s²`，奔跑轉向及放手保留平移慣性。跳躍頂點先取 `0.45 m` 與冷卻 `0.25 s`，以 `sqrt(2 × g × 0.45)` 求初始向上速度。空中水平改向加速度先取地面的 20%，無方向輸入時保留水平動量。對照站定起跳、助跑起跳、90°／180° 轉向、放手滑距與空中反向，記錄軌跡和輸入至動作延遲（≤ 16.67 ms）。 |
| T-103 HP／Stun | HP 扣傷與 Stun 累積分開。站立時 `Stun ← min(Stun上限, Stun + 本次暈眩量)`，未達上限時隨時間衰減，達上限立即進入倒地。倒地初始恢復計時可用 `1.0 s`，空中以地面一半速率倒數。起身時把關節驅動由 0 平滑恢復，確認落腳點及膠囊所需空間後重新接管，保留剩餘動量。死亡、進入死亡區或同幀銷毀時取消起身。驗收連續輕擊累至倒地、空中與地面恢復差異，以及起身時受擊。 |
| T-104 出拳 | 使用同一命中區域與每拳去重，按 `s = clamp(出拳前水平速度 / 奔跑目標速度, 0, 1)` 對擊退、暈眩各自從基礎至上限線性插值。比較原地、半速、滿速同距命中，倒地應中斷未結束的拳。 |
| T-106 抓取／投擲 | 先支援炸彈與暈眩對手。以持物點相對軀幹的世界向量 `r`、偏航角速度向量 `ω` 和水平瞄準單位向量 `n` 計算近似初速 `v₀ = V × (cos θ × n + sin θ × UP) + k移動 × v角色 + k旋轉 × (ω × r)`。水平無瞄準輸入時採角色前向。以 `throw_velocity_inherit_ratio` 調整 `k移動`，平移與旋轉項各加一次。比較站定、助跑、跳起和同向／反向旋身的脫手速度與落點，並驗證持有者受傷或目標銷毀時釋放。 |
| T-101／T-107 場外 | 由 Layer 2 `world_hazard` 的 `Area3D` 對有效角色發出一次 `EventBus.entity_fell_out`，以同一事件終結該生命，清掉持物並取消起身。驗收剛離邊仍可回到平台、進死亡區後只記一次死亡。 |

---

## 2. 全炸彈種類、道具箱（Powerups）與角色屬性（由 `T-005` 補全）
- **炸彈與投擲物清單**：
  - [ ] **標準黑球炸彈（Basic Bomb）**：引信秒數、爆炸半徑、推力與傷害衰減曲線。
  - [ ] **冰凍彈（Ice Bomb）**：凍結範圍、結冰持續時間、冰凍狀態下受擊碎裂／高擊飛倍率。
  - [ ] **黏性彈（Sticky Bomb）**：附著表面規則（地形／敵人身上）、引信時間。
  - [ ] **觸發彈（Impact Bomb）**：落地或撞擊敵人即爆的靈敏度門檻。
  - [ ] **地雷（Land Mine）**：部署啟動延遲、觸發半徑、可被撿起或引爆規則。
- **增益道具箱（Powerup Boxes）**：
  - [ ] 生成頻率、箱體落地彈跳與存在時限。
  - [ ] 拳套（Boxing Gloves）、能量護盾（Energy Shield）、三連彈（Triple Bombs）、速度靴（Speed Boots）、生命藥水（Health Pack）、詛咒箱（Curse，頭頂倒數爆炸需靠撿醫療包解除）。
- **角色差異化**：
  - [ ] 標準角色與特殊角色（如高血量重型、高跑速輕型、抗冰凍等）的參數配置表。

---

## 3. AI 兵種系統與經典競技場機關特性（由 `T-006` 補全）
- **7 大 AI 兵種行為邏輯**：
  - [ ] 拳擊手（Brawler）、標準炸彈兵（Bomber）、衝鋒兵（Charger）、黏性彈兵（Sticky Bot）、觸發彈兵（Trigger Bot）、自爆兵（Kamikaze）、重裝兵（Jugger）。
  - [ ] 懸崖邊界感知、躲避腳邊炸彈與投擲提前量邏輯。
- **經典競技場地形與機關**：
  - [ ] Doom Shroom 圓盤、Bridgit 窄橋、Hockey 滑溜冰場、Football 球場、Crag Castle 多層高台、Rampage 擂台的尺寸比例、高低差與物理材質參數。

---

## 4. 玩法模式、關卡規則與計分系統（由 `T-007` 補全）
- **對戰與合作模式**：
  - [ ] 混戰死鬥（Free-for-All / Elimination）、團隊死鬥（Team Deathmatch）。
  - [ ] 搶旗模式（Capture the Flag，旗幟掉落歸位時間與持旗減速）。
  - [ ] 山丘之王（King of the Hill，佔領圈計分與多人爭奪凍結規則）。
  - [ ] 佔物生存（Keep Away）與流星雨（Meteor Shower）。
  - [ ] 炸彈足球／冰球（Bomb Ball / Hockey，球體彈性與進球爆炸慶祝）。
  - [ ] 合作闖關波次（Onslaught 波次生存、Runaround 路徑防禦與 Rookie/Pro/Uber 難度曲線）。

---

## 5. UI/UX 介面架構、HUD、鏡頭、特效與音效清單（由 `T-008` 補全）
- **介面流程（UI Flow）**：
  - [ ] 主選單 → 模式與清單選擇 → 角色與雙色自訂 → 競技場預覽 → 對戰中 → 慢動作結算與 MVP 頒獎台。
- **局內 HUD 與空間提示（Diegetic UI）**：
  - [ ] 角色頭頂名牌／方向指示圈、受擊閃爍血條、詛咒倒數頭頂計時器。
  - [ ] 炸彈引信視覺提示（火花粒子、引爆前 0.5 秒快速膨脹閃紅）、冰凍結霜材質。
- **鏡頭語言、打擊回饋與音效**：
  - [ ] 動態群組鏡頭（Group Camera）平滑包圍盒縮放與懸崖邊界保留。
  - [ ] Hitstop 頓幀時長、爆炸距離衰減 Camera Shake、史詩慢動作（Epic Mode）、`Trail3D` 飛行尾跡、球體膨脹卡通煙塵與音高隨機化音效清單。

---

## 6. PO（總監）手感翻譯字典（Director Prompt Dictionary）
- 「爆炸不夠爽」→ 調高 `feel_config.tres` 的 `explosion_impulse` +20%、`upward_lift` +15%、微增 `hitstop_duration`。
- 「丟炸彈手感太死板」→ 提高 `throw_velocity_inherit_ratio`（速度繼承比例），強化甩動加成。
- 「鏡頭太晃／太遠看不清」→ 降低 `camera_shake_max`、縮小鏡頭包圍盒 `padding_margin`。
