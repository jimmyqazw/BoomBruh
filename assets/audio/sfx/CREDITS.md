# CREDITS — 音效

程式合成的舊音檔已依 PO 2026-12-22 的要求全部刪除（可從 git 歷史找回），目前只有下列下載素材。下載的爆炸聲與被打的叫聲依 PO 2026-12-23 的要求刪除；爆炸聲同日改用程式合成的新版。

所有叫聲最後都統一音量：有聲部分的平均音量調成一樣（−19 dB），每個叫聲聽起來一樣大（PO 2026-12-23）。

## 下載素材（CC0，可商用、免署名；仍在此註明來源）

| 檔名 | 用途 | 來源 | 授權 |
| :--- | :--- | :--- | :--- |
| `voice_fall_cartoon.wav` | 在空中被扔飛、摔落時的慘叫 | [Freesound 751702](https://freesound.org/people/el_boss/sounds/751702/)，el_boss，"Cartoony Scream - Character Knocked Out (3 of 3)"（高品質試聽 MP3 轉成單聲道，只裁掉頭尾靜音，峰值 −5 dB）；另加 1.75 秒漸弱回聲尾音（多重回聲＋6 kHz 低通） | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
| `voice_fall_victim.wav` | 被扔飛、摔落時的慘叫（隨機） | [Freesound 813310](https://freesound.org/people/qubodup/sounds/813310/)，qubodup，"Victim Screaming"（同上處理）；另加 1.75 秒漸弱回聲尾音（多重回聲＋6 kHz 低通） | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
| `voice_fall_cartoon2.wav` | 被扔飛、摔落時的慘叫（隨機） | [Freesound 416840](https://freesound.org/people/tonsil5/sounds/416840/)，tonsil5，"Cartoon Scream 1.wav"（同上處理）；另加 1.75 秒漸弱回聲尾音（多重回聲＋6 kHz 低通） | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
| `fuse_sparkler.wav` | 炸彈引信燃燒（循環） | [Freesound 870291](https://freesound.org/people/funkysandwich/sounds/870291/)，funkysandwich，"sparkler_loop1"（高品質試聽 MP3 轉成單聲道；250 Hz 高通、壓縮動態，頭尾交叉淡化成 2.98 秒無縫循環，平均音量約 −24 dB） | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |

## 程式合成（鐵軌場地，T-527）

| 檔名 | 用途 | 來源 | 授權 |
| :--- | :--- | :--- | :--- |
| `rail_bell_1.wav` | 火車進站鈴聲 | `tools/audio/synth.py`（程式合成） | 本專案原創，無第三方授權 |
| `rail_horn_1.wav` | 火車鳴笛 | `tools/audio/synth.py`（程式合成） | 本專案原創，無第三方授權 |
| `rail_pass_1.wav` | 火車通過聲 | `tools/audio/synth.py`（程式合成） | 本專案原創，無第三方授權 |

## 程式合成（爆炸聲，PO 2026-12-23；冰凍炸彈，PO 2026-12-24）

| 檔名 | 用途 | 來源 | 授權 |
| :--- | :--- | :--- | :--- |
| `explosion_1.wav` | 炸彈爆炸（隨機，主音色的變化） | `tools/audio/explosions.py`（程式合成，未使用任何錄音） | 本專案原創，無第三方授權 |
| `explosion_2.wav` | 炸彈爆炸（隨機，主音色的變化，略低） | `tools/audio/explosions.py`（程式合成，未使用任何錄音） | 本專案原創，無第三方授權 |
| `explosion_3.wav` | 炸彈爆炸（隨機，主音色的變化，略高） | `tools/audio/explosions.py`（程式合成，未使用任何錄音） | 本專案原創，無第三方授權 |
| `explosion_4.wav` | 炸彈爆炸（隨機，PO 選定的主音色） | `tools/audio/explosions.py`（程式合成，未使用任何錄音） | 本專案原創，無第三方授權 |
| `ice_explosion_1.wav` | 冰凍炸彈爆炸（隨機） | `tools/audio/ice_blasts.py`（程式合成，未使用任何錄音） | 本專案原創，無第三方授權 |
| `ice_explosion_2.wav` | 冰凍炸彈爆炸（隨機） | `tools/audio/ice_blasts.py`（程式合成，未使用任何錄音） | 本專案原創，無第三方授權 |
| `ice_explosion_3.wav` | 冰凍炸彈爆炸（隨機） | `tools/audio/ice_blasts.py`（程式合成，未使用任何錄音） | 本專案原創，無第三方授權 |

## 拳頭打擊聲（真實錄音疊合，PO 2026-12-23）

`punch_weak_1.wav`、`punch_weak_2.wav`、`punch_weak_3.wav`、`punch_normal_1.wav`、`punch_normal_2.wav`、`punch_normal_3.wav`、`punch_strong_1.wav`、`punch_strong_2.wav`、`punch_strong_3.wav`（輕拳、普通、重拳，各隨機選一）由 `tools/audio/punches.py` 產生：把下列錄音（高品質試聽 MP3）對齊打中的瞬間後疊合，再調整音量起伏和各頻段比例，貼近原版的輕、中、重拳，但依 PO 要求減少超低音、加強中頻、去掉尖銳的爆裂聲並縮短餘音。數值是量測後取整的特徵，不含原版音檔。

| 來源 | 授權 |
| :--- | :--- |
| [Freesound 118513](https://freesound.org/people/thefsoundman/sounds/118513/)，thefsoundman，"Punch_02.wav" | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
| [Freesound 244513](https://freesound.org/people/JewTwinz/sounds/244513/)，JewTwinz，"Realistic Punch" | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
| [Freesound 111739](https://freesound.org/people/thebondman/sounds/111739/)，thebondman，"indiana-jones-style-punch.wav" | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
| [Freesound 399183](https://freesound.org/people/janbezouska/sounds/399183/)，janbezouska，"Major punch" | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
| [Freesound 344669](https://freesound.org/people/daymonjlong/sounds/344669/)，daymonjlong，"Pillow Smash.mp3" | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
| [Freesound 114683](https://freesound.org/people/Qat/sounds/114683/)，Qat，"whack02.mp3" | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
