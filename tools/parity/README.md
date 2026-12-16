# 原版對照工具（`T-200`）

規則與流程見 `docs/parity/PLAN.md`。這裡只寫指令。

## 平常使用（不必開原版）

```bash
GODOT_MCP_RUNTIME=0 /Applications/Godot.app/Contents/MacOS/Godot --headless --fixed-fps 60 --path . \
  res://tests/parity/parity_audit.tscn -- --out=/tmp/parity_project.json --reps=20
python3 tools/parity/compare.py --project /tmp/parity_project.json
```

- `parity_audit` 參數：`--out=` 輸出路徑、`--reps=` 每個場景次數（預設 20）、`--only=a,b` 只跑指定場景。孤兒節點或節點數在全部場景後有增加時回傳 1。
- `compare.py` 有任何 `FAIL` 或 `NO_DATA` 時回傳 1，檔案錯誤回傳 2。`--markdown` 輸出可貼進日誌的表格，`--milestone M1` 只看該里程碑。
- 水平擊飛速度（`*_launch_h`）改以原版 20 次的實測範圍判定：專案值落在 `spread` 內（再放寬 `tolerance_abs`）即 PASS。原版這一項每次差異很大，例如炸彈 10% 為 3.1–12.2 m/s。PO 設了 `po_target` 時仍以目標值判定。
- `PO_TUNED`：PO 在調整室改過的參數會影響這一項，不算 FAIL。`WAIVED`：`baseline.json` 的 `waived` 已寫明原因。

## 重新量測原版（只在新增項目時）

1. 從 ballistica.net 下載 `BombSquad_Server_Mac_Arm64_1.8.11.tar.gz`（SHA256 `e829ce23…4d92`），解壓到專案外，例如 `~/Desktop/games/bs-server/`。
2. `brew install python@3.14`（伺服器執行檔連結此版本）。
3. 每個實例用獨立的設定資料夾，並在其中的 `config.json` 寫入不同的 `Port`：

```bash
cd ~/Desktop/games/bs-server/BombSquad_Server_Mac_Arm64_1.8.11/dist
mkdir -p /tmp/bscfg0 /tmp/bscache0 && echo '{"Port": 43300}' > /tmp/bscfg0/config.json
BS_PROBE_MANUAL=1 BS_PROBE_OUT=/tmp/bs_0.json BS_PROBE_REPS=20 BS_PROBE_SHARD=0/5 \
  ./bombsquad_headless -C /tmp/bscfg0 -a /tmp/bscache0 -m <專案>/tools/parity \
  -e "import bs_probe; bs_probe.start()"
```

- `BS_PROBE_SHARD=k/n` 只跑 `rep % n == k` 的輪次，可同時開 n 個實例。`BS_PROBE_ONLY` 只跑指定場景。
- 原版以真實時間執行，20 輪全部場景約 45 分鐘，分成 5 個實例約 10 分鐘。
4. 寫入基準（保留既有 `po_target`、`po_confirmed`、`waived`）：

```bash
python3 tools/parity/compare.py --build-baseline /tmp/bs_*.json
```

### M3 地圖與 AI（`T-398`）

- 地圖掃描 `scan_<地圖>` 必須在該地圖上執行：加上 `BS_PROBE_MAP=<shroom|bridgit|hockey|football|crag|rampage>` 與 `BS_PROBE_ONLY=scan_<同一張>`，`BS_PROBE_REPS=1`（掃描沒有隨機性）。`hockey_run` 用 `BS_PROBE_MAP=hockey`。
- AI 場景 `bots_<兵種>` 與 `bot_params` 在預設的 Football 執行，每種兵種各開一個實例最快。原版 20 場，專案用 `--reps=100`。
- 只給新項目的軌跡重建基準時，舊項目保留原本的原版數值。

### M4 模式規則（`T-498`）

- 規則值是原版源碼直接寫明的數字，不必開原版：`rules.py` 靜態讀取源碼，輸出與 bs_probe 相同格式的軌跡，只含 `mode_rules` 場景。

```bash
python3 tools/parity/rules.py --out /tmp/bs_rules.json
python3 tools/parity/compare.py --build-baseline /tmp/bs_rules.json
GODOT_MCP_RUNTIME=0 /Applications/Godot.app/Contents/MacOS/Godot --headless --fixed-fps 60 --path . \
  res://tests/parity/parity_audit.tscn -- --out=/tmp/p_rules.json --only=mode_rules
python3 tools/parity/compare.py --project /tmp/p_rules.json --milestone M4
```

- 合作波次與預設清單由原版源碼產生：`waves_config.py` 寫 `config/waves/*.json`，`playlists.py` 寫 `config/playlists/default_*.json`。改完重跑上面的對照。
- 節奏參考（B 類，只記錄不判定）：`tests/parity/m4_pacing.tscn -- --rounds=20`。

## 新增對照項目

1. 在 `bs_probe.py` 與 `parity_audit.gd` 加入同名、同時序的場景。
2. 在 `metrics.py` 的 `METRICS` 定義算法，在 `compare.py` 的 `CATALOG` 寫入計畫項次、名稱、單位、類別與容許誤差。
3. 重新量測原版並重建基準。
4. 新增手感滑桿時，在 `feel_lab.gd` 的 `PARAMS`、`feel_presets.json` 與 `compare.py` 的 `PO_AFFECTS` 各加一筆。
