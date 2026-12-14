# ROADMAP.md — 專案戰略路線圖（BombSquad 完整復刻 → PO 原創演化）

> **文件定位**：定義由 M0 至 M9 的完整戰略里程碑、硬體與延遲品質紅線、可玩交付物與擴充插槽。所有原子工單、依賴關係與檔案互斥鎖詳見 `gaps.md`。
> **演化原則**：M0–M8 以「接近 BombSquad 完整體驗並通過 iPhone 7 60fps 與低延遲硬指標」為基準目標，同時在底層保留擴充插槽；M9 保留給 PO 隨時下達原創需求或改版方向。標記 `[Mutable]` 之區塊可由 PO 隨時推翻，舊規格移入 `docs/archive/deprecated_specs/`。

---

## 一、全域硬性品質基準（Quality & Hardware Baseline）

所有 M1–M9 功能開發與 `M-GATE` 審查必須同時滿足以下三項自動化工具指標：

1. **規範零衝突紅線（`tools/spec_lint.py`）**：
   - 任何規範文件異動後必須執行靜態檢查器，確保跨檔案路徑、任務依賴圖（DAG）、檔案互斥鎖與碰撞層定義零衝突。
2. **最低硬體效能基準：iPhone 7（2016，Apple A10 Fusion / 2GB RAM）穩定 60fps（`tests/perf_audit.gd`）**：
   - **目標幀時間**：真機目標 $\le 16.67\text{ ms}$（60fps）；在 M1 Apple Silicon 開發機上執行壓測時，必須保留約 3.5 倍算力餘裕，單幀總耗時須控制在 **$\le 4.5\text{ ms}$**（物理步進 $\le 1.5\text{ ms}$、算繪 $\le 2.5\text{ ms}$）。
   - **A10 GPU 與記憶體硬上限**：同屏 Draw Calls $\le 120$、同屏可見三角面數 $\le 45,000\text{ tris}$、活躍 Jolt 剛體 $\le 80$、活躍粒子數 $\le 400$、遊戲峰值記憶體占用 $\le 350\text{ MB}$（避免觸發 iOS 2GB 裝置 Jetsam 閃退）。
3. **操控延遲表現基準（`tests/input_latency_audit.gd`）**：
   - **輸入到邏輯響應延遲（Input-to-Action）**：按下按鍵／手把至角色移動、出拳或投擲狀態觸發，必須在 **$\le 1\text{ frame}$（$16.67\text{ ms}$）** 內完成（60Hz 物理步進下零跨幀積壓）。
   - **端到端畫面呈現延遲（Input-to-Frame）**：自輸入事件注入至 `RenderingServer` 完成該幀繪製提交，在滿載混戰下須維持 **$\le 2\text{ frames}$（$33.33\text{ ms}$）**，且 60Hz 高頻連點測試零漏鍵（Dropped Input = 0）。

---

## 二、預留核心擴充插槽（M0–M8 必須持續維護，專供 M9 自由疊加）

- **`WeaponResource`**：炸彈與武器資料驅動插槽（支援自由新增雷射、黑洞、近戰武器等）。
- **`PowerupResource` & `StatusEffect`**：增益／減益狀態插槽（支援自訂 Buff、詞綴、技能冷卻）。
- **`AbilitySlotComponent`**：角色獨立技能元件插槽（支援未來疊加衝刺、二段跳、格擋、大招）。
- **`GameModeRule`**：玩法規則與勝利條件插槽（支援未來新增大逃殺縮圈、Roguelike 強化）。
- **`ThemeConfig`**：視覺主題與打光材質插槽（支援一鍵切換賽博龐克、奇幻、水墨等美術風格）。

---

## 三、里程碑規劃總覽（M0 – M9）

### M0：三大自動化審查工具、BombSquad 情報蒐集與地基骨架（Audit Tools, Research & Core Infrastructure）
- **階段目標**：
  1. **最優先建置三大自動化審查工具**：規範衝突自動檢查器（`tools/spec_lint.py`）、iPhone 7（A10 / 2GB RAM）60fps 效能審查工具（`tests/perf_audit.gd`）與操控延遲表現審查工具（`tests/input_latency_audit.gd`）。
  2. **全面蒐集 BombSquad 設計藍圖**：盤點操作手感、隱藏物理公式、全炸彈／道具箱、AI 兵種、經典地圖、所有玩法模式、UI/UX 流程與視聽回饋，寫入 `docs/DESIGN_ACTIVE.md`。
  3. **建立 Godot 4.8 可擴充地基**：鎖定 Mobile 渲染器與 Jolt 物理、碰撞層 1–8、`EventBus`、全套資料驅動 `Resource` 基底與 Headless 極端壓測框架。
- **階段門檻**：通過 `T-099`（`M-GATE`），確認三大審查工具可獨立執行且回傳正確報告、設計藍圖無缺漏。

### M1：核心物理、主動布娃娃與灰盒戰鬥閉環（Core Physics & Graybox Combat）
- **階段目標**：完成 BombSquad 最核心的物理操作與戰鬥爽感——四鍵操作（跳躍、出拳、撿起/投擲、掏炸彈）、奔跑慣性、速度加成重拳與甩彈公式、雙軌制「生命值 + 暈眩值」、Active Ragdoll 倒地與彈性起身、基礎炸彈距離衰減爆炸與場外淘汰重生。
- **階段門檻**：通過 `T-199`（`M-GATE`），包含零距離重疊引爆、百彈齊發極端壓測，以及操控延遲 $\le 1\text{ frame}$ 基準驗證。

### M2：全系列炸彈、道具箱與狀態效果系統（Full Bombs, Powerups & Statuses）
- **階段目標**：實作 BombSquad 全部 5 種經典炸彈（標準彈、冰凍彈、黏性彈、觸發彈、地雷）與全部經典道具箱（拳套、能量護盾、三連彈、醫療包、詛咒箱、各類炸彈補給），並完成冰凍碎裂、護盾吸收、詛咒倒數與醫療解除等連鎖互動。
- **階段門檻**：通過 `T-299`（`M-GATE`），驗證多狀態疊加與高頻連鎖引爆零崩潰、零孤兒節點。

### M3：進階 AI 兵種系統與多樣化經典競技場（AI Archetypes & Iconic Arenas）
- **階段目標**：實作具備懸崖閃避、目標評估與投擲提前量的 AI 系統，涵蓋 7 種經典敵人流派（拳擊手、標準炸彈兵、衝鋒兵、黏性彈兵、觸發彈兵、自爆兵、重裝兵）；並建立涵蓋不同物理機關的 6 張經典競技場灰盒版（標準圓盤、窄橋、滑溜冰面、足球場、多層高台、高處擂台）。
- **階段門檻**：通過 `T-399`（`M-GATE`），8 隻 AI 混戰不卡死、不異常跳崖且通過 iPhone 7 等效幀耗時預算。

### M4：完整玩法模式套件（FFA、團隊對戰與合作闖關）
- **階段目標**：基於可插拔 `GameModeRule` 實作 BombSquad 全部核心玩法：混戰／團隊死鬥、搶旗、山丘之王、佔物生存（Keep Away）、炸彈足球／冰球、流星雨（Meteor Shower），以及合作闖關模式（Onslaught 波次生存、Runaround 路徑防禦）與播放清單、獎牌星等系統。
- **階段門檻**：通過 `T-499`（`M-GATE`），全模式連續輪播切換無狀態殘留與記憶體洩漏。

### M5：Blender MCP 3D 美術資產管線與多角色系統（3D Assets, Characters & Themes）
- **階段目標**：透過 Blender MCP 程序化生成全套 BombSquad 風格圓潤低多邊形 `.glb` 資產——至少 6 款可支援布娃娃分件的角色模型（嚴格控管面數以符合 iPhone 7 預算）、5 種炸彈、道具箱、旗幟／球類與 6 張地圖場景物件；導入主色／副色雙色自訂 Shader 與可即時抽換的 `ThemeConfig`，全面替換灰盒模型。
- **階段門檻**：通過 `T-599`（`M-GATE`），確認所有 `.glb` 比例軸向正確、Draw Calls 與三角面數完全落在 iPhone 7 60fps 預算內。

### M6：視聽打擊感、動態鏡頭與史詩慢動作（Game Juice, Camera & Audio）
- **階段目標**：拉齊 BombSquad 標誌性的爽感表現——動態群組包圍盒鏡頭（平滑縮放且清晰保留懸崖邊界）、Hitstop 頓幀、距離衰減震動、史詩慢動作（Epic Mode 與終結特寫）、`Trail3D` 飛行與拳擊尾跡、物件池化膨脹卡通煙霧與碎冰粒子、音高隨機化音效庫、播報員語音提示與動態配樂。
- **階段門檻**：通過 `T-699`（`M-GATE`），視聽回饋與物理事件完全透過 `EventBus` 解耦，極端負載下不破音不掉幀。

### M7：完整 UI/UX、本地多人手把與存檔系統（Full UI Flow, Local Multiplayer & Profiles）
- **階段目標**：完成完整遊戲循環介面——主選單、模式與清單選擇器、角色外型與雙色設定檔編輯器、地圖預覽、局內空間提示 HUD（頭頂名牌、護盾、詛咒倒數、旗幟箭頭、波次進度）、暫停與設定選單（影音／按鍵重綁／觸控虛擬搖桿預留接口）、結算頒獎台（MVP 與趣味獎項）；並支援鍵盤分區與多支藍牙／USB 手把多人遊玩及本機存檔。
- **階段門檻**：通過 `T-799`（`M-GATE`），驗證多裝置熱插拔、低輸入延遲與全流程操作零死路。

### M8：BombSquad 擬真度對標、iPhone 7（60fps）效能調校與發佈級總審查（Near-BombSquad Parity & Polish）
- **階段目標（倒數第二里程碑 — 達成接近 BombSquad 完整水準）**：
  1. 逐項對照 `docs/DESIGN_ACTIVE.md` 檢核表，微調物理手感、AI 難度曲線、炸彈平衡與視聽節奏，達成近似原版的遊戲完整度。
  2. 執行 **iPhone 7（A10 / 2GB RAM）60fps 基準全場壓測**與 **操控延遲極限測試**（粒子物件池上限鎖定、Mobile 算繪合批、Jolt 求解器調校），確保在最低目標機型上仍能穩跑 60fps 且操控跟手。
  3. 執行全模式 10 局連續自動化長跑壓測與獨立匯出冒煙測試，完成所有前期任務封存。
- **階段門檻**：通過 `T-899`（`M-GATE`），產出穩定、無崩潰、接近 BombSquad 水準且達標 iPhone 7 60fps 的 V1.0 基準版本並建立 Git Tag `v1.0-bombsquad-parity`。

### M9：PO 專屬原創擴充與風格演化區（PO Custom Expansion & Evolution）[Mutable]
- **階段目標（最終里程碑 — PO 自由主導）**：在 `v1.0-bombsquad-parity` 穩固底座上，完全依照 PO 指令疊加原創技能、新武器、自訂關卡機制、線上多人或全新美術畫風改版。
- **啟動規則**：本階段所有任務預設鎖定為 `BLOCKED`（等待 PO 指令）。PO 下達新方向後，Agent 須先將舊規格備份至 `docs/archive/deprecated_specs/`，更新 `docs/DESIGN_ACTIVE.md`，再將需求細拆為原子任務解鎖開發。