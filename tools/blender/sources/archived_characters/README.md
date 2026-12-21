# 封存角色：寫實版熊、企鵝、柴犬

PO 2026-12-21 指示封存，遊戲不再使用。本資料夾在 `.gdignore` 範圍內，Godot 不會匯入，也不會打包進遊戲。

- `parts/`：最後一版 13 分件模型，連同貼圖與匯入設定。
- `skinned/`：切分件之前的原始模型。
- `ragdoll_parts.json`：三隻的切分設定。

要恢復時，把 `parts/` 的檔案搬回 `assets/models/characters/<角色>/`、`skinned/` 的檔案搬回 `tools/blender/sources/skinned/`，設定併回 `tools/blender/ragdoll_parts.json`，再把名字加回 `tests/play_models.gd`、`tests/play_solo.gd` 與 `tests/view_characters.gd`。
