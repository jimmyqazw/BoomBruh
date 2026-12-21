# 封存場地：明亮的縫紉盒風格

PO 2026-12-21 要求場地不要太可愛明亮，六張改成陰暗的舊工坊風格，並指示把原本的明亮版保存一份。內容取自改版前最後一次提交（`6c24d9c`）。本資料夾在 `.gdignore` 範圍內，Godot 不會匯入，也不會打包進遊戲。

- `models/`：足球場、冰球場、橋、擂台、圓盤、城堡的低、中、高三級模型，連同貼圖與匯入設定。
- `arena_build_bright.py`：產生這些模型的腳本。要執行時先搬到 `tools/blender/`，它需要旁邊的 `kit_utils.py`。
- `view_arenas_bright.txt`：當時的標題、背景色、霧與燈光。
- `overview.jpg`：六張場地的近景總覽（低畫質）。

要恢復時，把 `models/` 的檔案搬回 `assets/models/arenas/`，並把 `view_arenas_bright.txt` 的兩段貼回 `tests/view_arenas.gd`。兩個版本的形狀與碰撞相同，不必改場景。
