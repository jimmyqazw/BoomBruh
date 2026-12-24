# 毛絨玩具熊驗收報告（T-502a，Phase A–G）

> 2026-12-20 已依 PO 的新參考圖改版（2,428 tris，加上爪子）。以下是改版前的數據，新版尚未重測，改動見 `docs/devlog/2026-12-19_T-502a.md`。

## 數據

| 項目 | 結果 |
| :--- | :--- |
| 原始檔 | `tools/blender/sources/teddy_bear/teddy_bear.blend`（Blender 5.3.1，貼圖在 `textures/`） |
| 遊戲檔 | `assets/models/characters/teddy_bear/teddy_bear.glb`（495 KB）＋ `teddy_bear_colliders.json` |
| Mesh 數 | 原始檔 7 個，匯出時合併為 1 個（2 個 surface） |
| 頂點／面數 | 1,004 頂點、1,868 tris（現有角色約 2,900） |
| 材質 | 原始檔 6 個，匯出 2 個：布料與眼睛共用一個，透明眼罩一個 |
| 貼圖 | 3 張 1024×1024（顏色、法線、粗糙度） |
| 骨骼 | 8 根：Body → Head、UpperArm_L/R → LowerArm_L/R、Leg_L/R |
| 碰撞代理 | 8 個，與骨骼一對一：身體凸包、頭球形、手臂膠囊 ×4、腳方塊 ×2，皆不渲染 |
| 尺寸 | 高 1.18 m，A-pose 寬 1.04 m，腳底在地面，遊戲內正面為 `-Z` |

## 檢查結果

| 檢查 | 結果 |
| :--- | :--- |
| 權重 | PASS：682 個身體頂點全部有權重，每頂點最多 3 根骨頭，總和誤差 1e-16 |
| 站姿還原 | PASS：與 PO 確認的外形最大差 2.8 mm、平均 0.08 mm |
| 參考圖比對 | 綁骨後剪影重疊率：正面 96.1 %、側面 96.1 %（先對齊攝影機角度、縮放與水平位置） |
| 關節變形（10 個姿勢） | PASS：0 個塌陷面，體積 99.0–100 %，眼鼻嘴距離變化 < 0.001 mm。單一邊線最大拉長 2.78 倍（手舉過頭的腋下） |
| 代理重疊 | 只有相連部位重疊：手肘約 31 %（兩個膠囊共用關節球端）、髖 9 %、肩 4 %、前臂與身體 4 % |
| 匯出規格 | `kit_utils.py check`：PASS（做法 C，8 根骨頭） |
| Godot 匯入 | PASS：零錯誤 |
| Godot 物理 | 見下節 |

圖片已於 2026-12-24 刪除（可從 Git 歷史 `28808e4` 取回，或用 `render_views.py`、`pose_test.py` 重新產生），原本在 `renders/`：`phase_g_front／side／back／three_quarter`、`phase_g_wireframe`、`phase_g_armature`、`phase_g_proxies`、`phase_g_poses`、`phase_g_compare_*`、`phase_g_godot_physics`。

## Godot 物理測試（Jolt，`tests/test_teddy_ragdoll.tscn`）

| 項目 | 結果 |
| :--- | :--- |
| 癱軟落下 1.5 m | 停穩、不散架，落地瞬間腳最深陷入地面 31 mm（1 步），靜止時 10 mm |
| 主動站立 10 秒 | 最大傾斜 1.9°，漂移 0.1 mm，被推後自己站穩 |
| 關節 | 手肘彎 90° 誤差 1.4°，反折停在 5.6°；平舉、前伸、轉頭、懸空擺腿正常 |
| 四方向擊倒 | 約 0.6 秒站起 |
| 遊戲內基本炸彈 ×3 個位置 | 飛 2.9–4.3 m 後站起。爆炸瞬間關節最多拉開 143 mm，飛行中 66 mm，落地後 1 mm 內 |
| 極端壓測 | 推力 0／-500／999999、零距離爆炸、百彈同爆、0.5 秒長幀、受擊當幀刪除、NaN 質量、無限速度：無 NaN、無崩潰 |
| 生成銷毀 50 次 | 0 個孤兒節點 |
| `arena_crag` 場地 | 落地後站起，腳貼地 |
| 8 隻同場 | 64 個剛體（預算 80），物理每步平均 0.3–0.6 ms（預算 1.5 ms，M1） |
| 穩定性 | 79 項檢查。關閉垂直同步連跑 16 次全過；開啟垂直同步時曾有 2 次卡住沒跑完，見未解決第 7 項 |

## 未解決與未驗證

1. **遊戲內倒地用的是現有的 6 部位布娃娃**：`model_animator.gd` 已支援 8 根骨頭，可在 `tests/play_models.tscn` 試玩。8 個碰撞代理與手肘物理還沒接進 `ragdoll_comp.gd`，上面的站立控制器只在 `tests/`。
2. **物理驅動的走路沒有測**：擺腿是懸空測的。遊戲內走路是 `model_animator.gd` 的程式動畫。
3. **測試總重 8 kg 是測試值**（每個部位平均 1 kg）。炸彈會對每個部位各給一次衝量，遊戲設定是 1 kg，接入時要重調。
4. **爆炸瞬間關節會短暫拉開**（最多 143 mm），接入時應把衝量分散到全身。
5. 耳朵、嘴巴、鼻子沒有碰撞體，會穿進牆或地面。增加代理會超過 8 個的上限。
6. 沒有在 iPhone XR/XS 真機量測。
7. **Jolt 偶發警告**：物理測試開視窗且開垂直同步時，偶爾出現「job system exceeded the maximum number of jobs」，其中 2 次測試卡住沒跑完。原因未查明，1 隻熊時也會發生。`test_m2_bombs` 跑 8 次沒有出現。

## 引擎接入

- 讀 `teddy_bear_colliders.json` 的 `bone_local`（骨頭空間）建立碰撞體，CollisionShape 縮放維持 1。
- 手肘用 Hinge，軸是骨頭的 X，範圍 -130° 到 5°。其他關節用 ConeTwist，限制值見 `tests/teddy_ragdoll_rig.gd`。
- 腳的質量約占 12 %。8 % 時落地會陷入地面 55 mm。
- 限速時只在超速才寫回 `linear_velocity`，否則會抹掉同一幀的衝量。主動站立時要關掉 `can_sleep`。

## 重新產生

`blockout.py` → `model_mesh.py` → `model_build.py` → `rig_build.py` → `pose_test.py`，最後以背景模式執行 `export_game.py`（不會動到原始檔）。
