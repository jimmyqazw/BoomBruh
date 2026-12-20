# gaps.md — 全專案里程碑拆解與多 Agent 原子任務看板

Archived DONE: T-001, T-002, T-003, T-004, T-005, T-006, T-007, T-008, T-009, T-010, T-011, T-099, T-100, T-101, T-102, T-103, T-104, T-105, T-106, T-107, T-199, T-200, T-200a, T-200b, T-201, T-202, T-203, T-204, T-205, T-206, T-207, T-298, T-299, T-301, T-302, T-303, T-304, T-305, T-306, T-307, T-398, T-399, T-401, T-402, T-403, T-404, T-405, T-406, T-407, T-498, T-499, T-601, T-602, T-603, T-604, T-605, T-698, T-699

## 遠端協作與階段封存

- 每個里程碑或功能從最新 `main` 開一個分支（如 `M1`），可連續完成多個任務，全部完成後在 GitHub 合併。任務鎖以該分支遠端版本的本檔為準。
- Agent 直接在開發分支更新本檔。認領者填 `人名/AgentID / 時間`，例如 `dada/Codex / 2026-12-15 15:00:00+08:00`。多人共用分支時，認領須先推送才可開工。
- **四種狀態**為 `TODO`（可領取）、`IN_PROGRESS`（已鎖定）、`DONE`（審查通過）及 `BLOCKED`（真正卡關，或 M9 等待 PO 指令）。等待提交、合併或 PO 看手感都不標 `BLOCKED`。完整流程見 `AGENTS.md` §4。
- **原版對照**：M2–M9 各有一個「原版對照與調整」任務，排在 `M-GATE` 之前，做法見 `docs/parity/PLAN.md` §4。
- **手感不等 PO**：數值預設依 BombSquad。PO 隨時可在手感調整室儲存微調，Agent 依 `config/po_feel.json` 繼續開發，規則見 `docs/parity/PLAN.md` §12。
- **里程碑可並行**：`Depends On` 只列實際需要的成果，不代表里程碑順序。依賴任務在自己的分支上顯示 `DONE`（含已由 `main` 併入者）即可開工。M2–M7 的 `M-GATE` 只擋自己的里程碑與 M8。
- **跨分支共用檔案**：`tools/parity/`、`tests/parity/` 與 `scenes/main_graybox.tscn` 只由對照任務（`T-298`、`T-398`…`T-798`）修改，全專案同時只能有一個對照任務進行中，前一個合併回 `main` 後才認領下一個。功能任務用獨立場景驗收，由對照任務接進主場景。
- 完成 `M-GATE` 或 `DONE` 超過 15 筆時，由 Agent 在開發分支將該階段已完成的列封存至 `docs/archive/gaps_M{n}.md`，並同步更新 `Archived DONE`。

---

## M0 分析與原子任務：三大自動化審查工具、BombSquad 情報蒐集與地基骨架
- 已於 2026-12-15 通過 `T-099`，12 筆任務全數封存至 `docs/archive/gaps_M0.md`。

---

## M1 分析與原子任務：核心物理與灰盒戰鬥閉環
- 已於 2026-12-16 通過 `T-199`，9 筆任務全數封存至 `docs/archive/gaps_M1.md`。
- 原版對照與調整於 M2 開頭回補，見 `T-200`、`T-200a`、`T-200b`。

---

## M2 分析與原子任務：全炸彈、道具箱與狀態系統
- 已於 2026-12-16 通過 `T-299`，12 筆任務全數封存至 `docs/archive/gaps_M2.md`。

---

## M3 分析與原子任務：AI 兵種系統與多樣化經典競技場
- 已於 2026-12-16 通過 `T-399`，9 筆任務全數封存至 `docs/archive/gaps_M3.md`。

---

## M4 分析與原子任務：完整玩法模式套件（FFA / 團隊 / 合作）
- 已於 2026-12-16 通過 `T-499`，9 筆任務全數封存至 `docs/archive/gaps_M4.md`。

---

## M5 分析與原子任務：Blender MCP 3D 美術管線與多角色系統
- **拆解分析**：`T-501`–`T-503` 與 `T-505` 只需要已定案的尺寸，可與 M2–M4 並行。場地模型（`T-504`）須配合灰盒場地的形狀與碰撞。`T-506` 等場地尺寸定案（`T-398`）後才替換場景，避免換模後重做。PO 於 2026-12-20 決定角色改為主動 ragdoll，由 `T-510`–`T-519` 依序完成，`T-510` 的效能檢查未過則後續全部不開工。

| ID     | 任務名稱                                         | 狀態          | 審查     | Depends On                 | Lock Scope                                                                                                                                                                                                                                                                                                                                                                                                                                     | 認領者 / 時間                                      | 驗收條件（DoD）                                                                                                                                    |
| :----- | :------------------------------------------- | :---------- | :----- | :------------------------- | :--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | :-------------------------------------------- | :------------------------------------------------------------------------------------------------------------------------------------------- |
| T-501  | 建立 Blender MCP 程序化建模工具庫與 `.glb` 匯出檢核腳本       | DONE        | R1     | T-200b                     | `tools/blender/kit_utils.py`, `docs/BLENDER_PIPELINE.md`                                                                                                                                                                                                                                                                                                                                                                                       | Ching-Hsun/Claude / 2026-12-17 13:38:31+08:00 | 自動清理燈光鏡頭、套用旋轉縮放、驗證 `-Y` 朝向與原點並輸出至 `assets/models/`                                                                                           |
| T-502  | 生成分件式 Low-Poly 布娃娃角色模型 `.glb`（數量不限）          | DONE        | R1     | T-501                      | `assets/models/characters/`                                                                                                                                                                                                                                                                                                                                                                                                                    | Ching-Hsun/Claude / 2026-12-17 13:38:31+08:00 | 角色數量與種類不限，可隨時增加。單隻面數 <= 3,000 tris，且依 `BLENDER_PIPELINE.md` §2 分成六個部位（單一網格＋六根主骨頭與可選的次要骨頭，或六個分件）                                              |
| T-502a | 毛絨玩具熊角色（8 根骨頭、有手肘）                           | DONE        | R1     | T-502                      | `tools/blender/sources/teddy_bear/`, `assets/models/characters/teddy_bear.glb`, `assets/models/characters/teddy_bear_colliders.json`, `tests/teddy_ragdoll_rig.gd`, `tests/test_teddy_ragdoll.*`, `scripts/components/model_animator.gd`, `scripts/resources/model_motion.gd`, `config/motion_teddy_bear.tres`, `config/po_feel.json`, `tests/play_models.gd`, `tests/play_tuner.gd`, `tools/blender/kit_utils.py`, `docs/BLENDER_PIPELINE.md` | dada/Claude / 2026-12-20 15:25:00+08:00 | PO 授權直接在 `main` 製作。2026-12-20 改用 PO 提供的熊模型（`tripo_source.glb`），等 PO 試玩。總面數 <= 3,000 tris，依 `BLENDER_PIPELINE.md` §2 做法 C 綁定 8 根骨頭與 8 個碰撞代理                                     |
| T-502b | 毛絨玩具企鵝角色（8 根骨頭、有手肘） | DONE | R1 | T-502a | `tools/blender/sources/plush_penguin/`, `assets/models/characters/plush_penguin.glb`, `assets/models/characters/plush_penguin_colliders.json`, `config/motion_plush_penguin.tres`, `tests/test_plush_penguin_rig.*` | dada/Claude / 2026-12-19 21:30:00+08:00 | 沿用 T-502a 的 8 骨毛絨骨架與動作設定，不改共用腳本。外觀經 PO 確認，總面數 <= 2,000 tris，依 `BLENDER_PIPELINE.md` §2 做法 C 綁定 8 根骨頭與 8 個碰撞代理，通過 `ModelAnimator` 載入且無 no animation 警告 |
| T-502c | 毛絨玩具狗角色（8 根骨頭、有手肘） | DONE | R1 | T-502a | `tools/blender/sources/plush_dog/`, `assets/models/characters/plush_dog.glb`, `assets/models/characters/plush_dog_colliders.json`, `config/motion_plush_dog.tres`, `tests/test_plush_dog_rig.*`, `tests/play_models.gd` | dada/Claude / 2026-12-19 22:20:59+08:00 | 沿用 T-502a 的 8 骨毛絨骨架與動作設定，不改共用腳本。外觀經 PO 確認，總面數 <= 2,000 tris，依 `BLENDER_PIPELINE.md` §2 做法 C 綁定 8 根骨頭與 8 個碰撞代理，通過 `ModelAnimator` 載入且無 no animation 警告 |
| T-502d | 毛絨玩具牛角色（8 根骨頭、有手肘） | DONE | R1 | T-502a | `tools/blender/sources/plush_cow/`, `assets/models/characters/plush_cow.glb`, `assets/models/characters/plush_cow_colliders.json`, `config/motion_plush_cow.tres`, `tests/test_plush_cow_rig.*`, `tests/play_models.gd` | dada/Claude / 2026-12-19 23:05:54+08:00 | 沿用 T-502a 的 8 骨毛絨骨架與動作設定，不改共用腳本。外觀經 PO 確認，總面數 <= 2,000 tris，依 `BLENDER_PIPELINE.md` §2 做法 C 綁定 8 根骨頭與 8 個碰撞代理，通過 `ModelAnimator` 載入且無 no animation 警告 |
| T-502e | 毛絨玩具貓角色（13 個剛體分件） | IN_PROGRESS | R1 | T-502a, T-510 | `tools/blender/sources/plush_cat/`, `assets/models/characters/plush_cat.glb` | dada/Claude / 2026-12-20 20:40:00+08:00 | PO 2026-12-20 改照新做法。依 `docs/BLENDER_PIPELINE.md` §2 做成 13 個剛體分件，不使用蒙皮，外觀經 PO 確認，總面數 <= 2,000 tris。**進度**：模型已完成，待 PO 看外觀 |
| T-502f | 毛絨玩具浣熊角色（13 個剛體分件） | IN_PROGRESS | R1 | T-502a, T-510 | `tools/blender/sources/plush_raccoon/`, `assets/models/characters/plush_raccoon.glb` | dada/Claude / 2026-12-20 20:40:00+08:00 | PO 2026-12-20 改照新做法。依 `docs/BLENDER_PIPELINE.md` §2 做成 13 個剛體分件，不使用蒙皮，外觀經 PO 確認，總面數 <= 2,000 tris。**進度**：模型已完成，待 PO 看外觀 |
| T-510 | 主動 ragdoll 原型 `spaz_body`（單一角色、灰盒分件）＋效能原型 | DONE | R3 | T-502 | `project.godot`, `config/perf_budget.tres`, `config/spaz_body.tres`, `scripts/resources/spaz_body_config.gd`, `scripts/characters/`, `assets/materials/spaz_parts.gdshader`, `scenes/characters/spaz_body.tscn`, `tests/test_spaz_body.*`, `tests/perf_spaz_body.*` | dada/Claude / 2026-12-20 19:24:00+08:00 | 依 `docs/DESIGN_ACTIVE.md` §1.6 建立全部剛體與關節，能站穩並保持姿勢。8 隻互毆加連續爆炸時，M1 物理每步平均 <= 1.5 ms 且平均幀 <= 4.5 ms。未達標即停止並回報 PO，不得放寬門檻 |
| T-511 | 移動與跳躍（滾球馬達、平衡） | DONE | R3 | T-510 | `scripts/characters/`, `scripts/components/movement_comp.gd`, `config/spaz_body.tres`, `config/feel_config.tres`, `scenes/characters/`, `tests/test_m1_movement_latency.*`, `tests/test_spaz_move.*`, `scripts/resources/feel_config.gd`, `tests/parity/parity_audit.gd` | dada/Claude / 2026-12-20 19:24:00+08:00 | 走路、跑步、煞車、轉向與跳高和原版相差在 `docs/parity/PLAN.md` 容差內，`po_feel.json` 的跑速優先，輸入到動作 <= 1 frame |
| T-512 | 拳擊與受擊衝量 | DONE | R3 | T-511 | `scripts/components/punch_comp.gd`, `scripts/components/health_comp.gd`, `scripts/characters/`, `tests/test_m1_punch.*`, `tests/test_stun_flurry.*`, `config/feel_config.tres` | dada/Claude / 2026-12-20 19:38:35+08:00 | 手臂由物理揮出。同一拳對同一角色只算一次傷害，衝量施加在命中的部位，助跑拳明顯重於站定拳 |
| T-513 | 抓取、搬運、投擲 | DONE | R3 | T-512 | `scripts/components/carry_comp.gd`, `scripts/characters/`, `tests/test_m1_carry.*`, `tests/test_held_escape.*` | dada/Claude / 2026-12-20 19:43:11+08:00 | 以彈簧關節抓起炸彈與角色，投擲距離符合原版容差，持有者受傷或目標銷毀時釋放 |
| T-514 | 倒地、暈眩、恢復（關掉或恢復肌肉馬達） | DONE | R3 | T-513 | `scripts/components/ragdoll_comp.gd`, `scripts/components/health_comp.gd`, `scripts/components/status_comp.gd`, `scripts/characters/`, `tests/test_m1_health_ragdoll.*`, `tests/test_m2_status.*` | dada/Claude / 2026-12-20 19:47:16+08:00 | 倒地時平衡歸零、身體癱軟，計時結束自行站起。冰凍、死亡與倒地中再受擊都無 `NaN`，重複 20 次零孤兒節點 |
| T-515 | 炸彈、黏彈、地雷、爆炸衝量分配 | DONE | R3 | T-514 | `scripts/weapons/`, `scripts/characters/`, `tests/test_m2_bombs.*`, `tests/test_m2_combos.*`, `tests/stress_runner.gd`, ``config/weapon_resource.tres``, ` `config/weapons/``, ` `config/powerups/curse_blast.tres``, ` `scripts/resources/weapon_resource.gd``, ` `scripts/components/carry_comp.gd``, ` `tests/test_m2_*`` | dada/Claude / 2026-12-20 19:59:29+08:00 | 爆炸對每個部位施力但每隻只扣一次血，黏彈黏在命中部位並跟著移動，通過 `docs/REVIEW_POLICY.md` §2 三項極端壓測 |
| T-516 | AI 與各遊戲模式的適配 | DONE | R3 | T-515 | `scripts/ai/`, `scripts/modes/`, `scripts/arenas/`, `scripts/items/`, `scripts/systems/match_director.gd`, `scripts/systems/team_manager.gd`, `tests/test_m4_coop.*`, `tests/test_m4_deathmatch.*`, `tests/test_m4_director.*`, `tests/test_m4_flags.*`, `tests/test_m4_gate.*`, `tests/test_m4_koth_meteor.*`, `tests/test_m4_playlist.*`, `tests/m4_sandbox.*` | dada/Claude / 2026-12-20 20:03:00+08:00 | 全部 bot 與模式改用新角色，舊測試改測同一件玩家可見的結果，不放寬斷言 |
| T-517 | 鏡頭、特效、出生與重生適配 | DONE | R2 | T-516 | `scripts/systems/`, `tests/test_m6_*`, `tests/test_m1_graybox_loop.*` | - | 鏡頭追軀幹不抖動，特效與音效位置正確，重生後全身部位歸位且速度為 0 |
| T-518 | 全部角色模型重切為分件（熊、企鵝、柴犬、毛絨熊、毛絨企鵝、毛絨狗、毛絨牛，並收齊貓與浣熊） | TODO | R1 | T-510, T-502e, T-502f | `assets/models/characters/`, `tools/blender/ragdoll_parts.*`, `tools/blender/kit_utils.py`, `tools/blender/sources/skinned/`, `scripts/characters/`, `tests/view_characters.*`, `tests/test_teddy_ragdoll.*`, `tests/teddy_ragdoll_rig.gd`, `docs/BLENDER_PIPELINE.md` | - | 9 個角色都符合 `docs/BLENDER_PIPELINE.md` §2 的 13 個分件、無蒙皮、<= 3,000 tris，彎曲時不露縫，`kit_utils.py check` 全過。**進度**：7 個舊角色與貓、浣熊都已切好並檢核，等 `T-502e`、`T-502f` 的外觀經 PO 確認後即可標 `DONE` |
| T-519 | 原版對照與全測試回歸，移除程序動作 | TODO | R3 | T-517, T-518 | `tools/parity/`, `tests/`, `scripts/components/model_animator.gd`, `scripts/resources/model_motion.gd`, `config/` | - | 依 `docs/parity/PLAN.md` 重跑受影響項目，FAIL 修正或寫入 `waived`。移除 `model_animator.gd`、`model_motion.gd` 與 `config/motion_*.tres`（`po_feel.json` 內兩項毛絨熊動作值須先取得 PO 處置）。全測試單項逾時 120 秒。**進度**：原版對照 0 FAIL，回歸已跑。舊動作程式、`config/motion_*.tres` 與兩筆毛絨熊舊值已經 PO 同意移除。PO 指示先試玩，剩 `baseline.json`（`T-504` 的鎖）過時的 waived 理由與最後一次全測試 |
| T-503  | 生成全 5 種炸彈、道具箱與模式道具（旗幟/球/冰球）`.glb`            | IN_PROGRESS | R1     | T-501                      | `assets/models/weapons/`, `assets/models/items/`                                                                                                                                                                                                                                                                                                                                                                                               | Ching-Hsun/Claude / 2026-12-17 14:05:00+08:00 | 具高辨識度剪影與玩具塑膠／金屬材質，直徑比例符合 `ARCHITECTURE_CORE.md`                                                                                              |
| T-504  | 生成 6 張經典競技場風格化環境建築與裝飾 `.glb`                 | IN_PROGRESS | R1     | T-304, T-305, T-306, T-501 | `assets/models/arenas/`, `tools/blender/arena_build.py`, `tools/blender/README.md`, `tests/view_arenas.*`, `tests/play_models.gd`, `scenes/arenas/`, `tests/test_m3_*.gd`, `tests/test_m4_ball_sports.gd`, `tests/parity/baseline.json`                                                                                                                                                                                                                                                                                                                                                                                                                        | dada/Claude / 2026-12-20 00:31:16+08:00 | 單張場地面數 <= 15,000 tris 以確保 iPhone XR/XS 平均 50fps 預算，靜態碰撞命名規範正確                                                                                |
| T-505  | 建立雙色角色自訂 Shader 與可熱抽換 `ThemeConfig` 系統       | TODO        | R2     | T-502                      | `assets/materials/`, `scripts/systems/theme_manager.gd`, `scripts/resources/theme_config.gd`, `config/theme_config.tres`, `config/themes/`                                                                                                                                                                                                                                                                                                     | -                                             | 支援即時更改角色主色/副色與 Rim Light，切換兩套測試主題零報錯                                                                                                         |
| T-506  | 全面替換灰盒模型為 `.glb` 資產並校準 Jolt 碰撞體              | TODO        | R3     | T-398, T-503, T-504, T-505, T-510, T-511, T-512, T-513, T-514, T-515, T-516, T-517, T-518, T-519 | `scenes/characters/`, `scenes/weapons/`, `scenes/arenas/`, `scenes/items/powerup_box.tscn`, `scripts/components/ragdoll_comp.gd`                                                                                                                                                                                                                                                                                                               | -                                             | 全場景完成視覺升級，確認所有 `CollisionShape3D` 維持 `(1,1,1)` 等比無偏移。旗幟與球若已由 `T-403`／`T-405` 建立則一併替換（先擴張範圍），否則由該兩項任務直接套用 `T-503` 的模型                         |
| T-598  | **M5 原版對照與調整**：模型比例與換模後手感                    | TODO        | R2     | T-506                      | `tools/parity/`, `tests/parity/`, `assets/models/`, `scenes/characters/`, `scenes/weapons/`, `scenes/arenas/`                                                                                                                                                                                                                                                                                                                                  | -                                             | 依 `docs/parity/PLAN.md` §9 比較角色、炸彈、道具與場地的大小比例。重跑當時已有的全部動作項目，換模型前後相差 <= 2%。FAIL 修正或依 `docs/parity/PLAN.md` §4 記入 `waived`，新手感參數加進調整室，不等 PO 確認 |
| T-599  | **M5 里程碑深度審查**：3D 資產與 iPhone XR/XS 面數預算體檢及封存 | TODO        | M-GATE | T-598                      | `tests/test_m5_gate.*`, `docs/archive/gaps_M5.md`                                                                                                                                                                                                                                                                                                                                                                                              | -                                             | 通過 `perf_audit.gd`（Draw Calls 與三角面數達標）、主題抽換解耦與 `spec_lint.py`，封存 M5 `DONE`                                                                   |

---

## M6 分析與原子任務：視聽打擊感、鏡頭語言與史詩慢動作
- 已於 2026-12-17 通過 `T-699`，7 筆任務全數封存至 `docs/archive/gaps_M6.md`。

---

## M7 分析與原子任務：完整 UI/UX、本地多人手把與存檔系統
- **拆解分析**：輸入（`T-701`）、存檔與配色（`T-702`）、局內 HUD（`T-704`）互不依賴。`T-702` 需要雙色 Shader（`T-505`），`T-704` 需要計分介面與旗幟（`T-401`、`T-403`），`T-703` 需要完整模式清單（`T-407`）。最後由 `T-705` 整合暫停、設定與結算頒獎台。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-701 | 實作低延遲多裝置輸入管理器（鍵盤 + 多手把熱插拔 + 觸控搖桿介面） | TODO | R3 | T-207 | `scripts/autoload/input_hub.gd`, `project.godot` | - | 支援鍵盤分區、多手把動態加入與行動端虛擬搖桿訊號統一分發，通過 `input_latency_audit.gd` |
| T-702 | 實作玩家設定檔、角色配色編輯器與 `user://` 本機存檔 | TODO | R2 | T-505 | `scripts/autoload/save_manager.gd`, `scenes/ui/profile_editor.tscn`, `project.godot` | - | 可新增多組玩家 Profile、選角改色並持久化儲存，損毀存檔檔自動回退預設值 |
| T-703 | 實作主選單、模式/清單選擇器、合作關卡與地圖預覽 UI | TODO | R1 | T-407, T-701, T-702 | `scenes/ui/main_menu.tscn`, `scenes/ui/mode_select.tscn`, `project.godot` | - | 全鍵盤／手把與觸控／滑鼠皆可流暢操作，清楚選擇合作、團隊、混戰與 Epic Mode 開關 |
| T-704 | 實作局內空間 HUD（頭頂名牌、護盾、詛咒倒數、旗幟指示與記分板） | TODO | R2 | T-401, T-403 | `scenes/ui/hud_in_game.tscn`, `scripts/ui/diegetic_tag.gd` | - | 3D 轉 2D 投影於鏡頭後方不反轉閃爍，所有模式皆有清晰倒數與分數顯示 |
| T-705 | 實作暫停選單、系統設定面板與 3D 結算頒獎台（MVP 展示） | TODO | R2 | T-605, T-703, T-704 | `scenes/ui/pause_settings.tscn`, `scenes/ui/podium_results.tscn` | - | 支援影音音量/畫質/改鍵即時生效；局末切換頒獎台展示前三名角色與趣味獎項 |
| T-798 | **M7 原版對照與調整**：操作方式、HUD 與選單流程 | TODO | R2 | T-298, T-705 | `tools/parity/`, `tests/parity/`, `project.godot`, `scripts/autoload/input_hub.gd`, `scenes/ui/`, `scripts/ui/`, `scenes/main_graybox.tscn` | - | 依 `docs/parity/PLAN.md` §11 比較鍵盤與手把的操作規則、血條與倒數顯示、開始一局所需的按鍵次數，並重跑舊項目。FAIL 修正或依 `docs/parity/PLAN.md` §4 記入 `waived`，新手感參數加進調整室，不等 PO 確認 |
| T-799 | **M7 里程碑深度審查**：全流程操作、延遲與熱插拔壓測及封存 | TODO | M-GATE | T-798 | `tests/test_m7_gate.*`, `docs/archive/gaps_M7.md` | - | 全流程零死路、通過 `input_latency_audit.gd` 與 `spec_lint.py`，封存 M7 `DONE` |

---

## M8 分析與原子任務：BombSquad 擬真度對標與發佈級總審查（倒數第二階段）
- **拆解分析**：M2–M7 全部通過 `M-GATE` 後才進入本階段。對標總驗收（`T-801`）、耐久壓測套件（`T-803`）與匯出設定（`T-804`）可並行。`T-802` 的 iPhone 真機驗收需要先能匯出，排在 `T-801` 與 `T-804` 之後。最後由 `T-899` 以最佳化後的版本重跑全部檢查。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-801 | **M8 原版對照與調整**：全功能對標總驗收與手感／AI 平衡調校 | TODO | R2 | T-299, T-399, T-499, T-599, T-699, T-799 | `tools/parity/`, `tests/parity/`, `config/`, `docs/DESIGN_ACTIVE.md` | - | 依 `docs/parity/PLAN.md` 的 M8 小節重跑 M1–M7 全部對照項目，並逐條核對 `DESIGN_ACTIVE.md` 檢核表。逐項重試所有 `waived` 能否修好，保留 `config/po_feel.json` 的值，不等 PO 確認 |
| T-802 | **iPhone XR/XS（A12）平均 50fps 與低操控延遲深度最佳化** | TODO | R3 | T-801, T-804 | `project.godot`, `config/perf_budget.tres`, `scripts/systems/vfx_pool.gd` | - | 8 玩家同屏密集爆炸下通過 `perf_audit.gd`（iPhone XR/XS 平均 50fps 預算）與 `input_latency_audit.gd`（<= 16.67ms），並在 iPhone XR 或 XS 真機完成平均 50fps 效能驗收及留存量測結果 |
| T-803 | 建立全模式 10 局連續自動化耐久壓測套件（Soak Test） | TODO | R3 | T-299, T-399, T-499, T-599, T-699, T-799 | `tests/soak_test_all_modes.gd` | - | 自動連跑 10 局涵蓋全部模式與地圖，驗證零閃退、零 `NaN`、峰值記憶體 <= 350MB 與零孤兒節點 |
| T-804 | 設定匯出預設（macOS arm64 / iOS 行動端相容驗證）與獨立冒煙測試 | TODO | R2 | T-299, T-399, T-499, T-599, T-699, T-799 | `export_presets.cfg` | - | 成功打包並驗證脫離編輯器獨立執行開局、輸入延遲與音效載入皆正常 |
| T-899 | **M8 里程碑總審查**：V1.0 BombSquad 對標驗收、打 Tag 與全量封存 | TODO | M-GATE | T-802, T-803 | 全專案 + `docs/archive/` | - | 效能最佳化後重跑原版對照無退步，通過所有 `R3`、效能/延遲/衝突審查與長跑測試，封存 M8 `DONE`，建立 Git Tag `v1.0-bombsquad-parity` 交接 PO |

---

## M9 分析與原子任務：PO 專屬原創擴充與風格演化區（最終階段）
- **拆解分析**：所有任務預設為 `BLOCKED`（等待 PO 指令）。PO 下達原創玩法或美術大改版需求後，由第一位 Agent 認領 `T-901` 封存舊規格、更新 `DESIGN_ACTIVE.md` 並將具體原創功能拆解為細部子任務（`T-902a`、`T-902b`…），再由多 Agent 並發實作。

| ID | 任務名稱 | 狀態 | 審查 | Depends On | Lock Scope | 認領者 / 時間 | 驗收條件（DoD） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| T-901 | 【PO 指令入口】封存舊規格、更新原創設計藍圖並細拆原子子任務 | BLOCKED | R1 | T-899 | `docs/DESIGN_ACTIVE.md`, `gaps.md`, `docs/archive/deprecated_specs/` | 等待 PO 指令 | 將 PO 新指令寫入設計規格、歸檔過時項目並解鎖對應實作任務 |
| T-902 | 【原創玩法插槽】新增 PO 指定之原創技能、新武器或新道具 | BLOCKED | R3 | T-901 | `scripts/components/`, `scripts/weapons/`, `config/` | 等待 PO 指令 | 透過既有 Resource 與元件插槽實作，不破壞 V1.0 核心且通過 `R3` 壓測與效能／延遲審查 |
| T-903 | 【原創美術插槽】切換 PO 指定之全新美術畫風與 Blender 資產包 | BLOCKED | R2 | T-901 | `assets/models/`, `assets/materials/`, `config/themes/` | 等待 PO 指令 | 透過 `ThemeConfig` 與 Blender 管線完成風格演化，保持 iPhone XR/XS 平均 50fps 幀率預算 |
| T-904 | 【原創模式插槽】新增 PO 指定之原創遊戲模式與特殊關卡機關 | BLOCKED | R3 | T-901 | `scripts/modes/`, `scenes/arenas/` | 等待 PO 指令 | 透過 `GameModeRule` 接入主選單與結算系統，通過極端壓測與孤兒節點檢查 |
| T-998 | **M9 原版對照回歸**：確認原創內容未意外改變既有手感 | BLOCKED | R2 | T-902, T-903, T-904 | `tools/parity/`, `tests/parity/`, `config/` | 等待 PO 指令 | 依 `docs/parity/PLAN.md` §11，未刻意改動的項目仍符合原版或 PO 指定值，刻意改動的項目寫入 `waived` 並記錄原因 |
| T-999 | **M9 原創版本深度審查**：原創版本全系統回歸壓測與封存 | BLOCKED | M-GATE | T-998 | 全專案 + `docs/archive/` | 等待 PO 指令 | 確認原創功能與既有底座完美相容、通過效能/延遲/衝突審查並打上 PO 原創版本 Tag |
