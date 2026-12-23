# CREDITS — 音效

程式合成的舊音檔已依 PO 2026-12-22 的要求全部刪除（可從 git 歷史找回），目前只有下列下載素材。

所有叫聲最後都統一音量：有聲部分的平均音量調成一樣（−19 dB），每個叫聲聽起來一樣大（PO 2026-12-23）。

## 下載素材（CC0，可商用、免署名；仍在此註明來源）

| 檔名 | 用途 | 來源 | 授權 |
| :--- | :--- | :--- | :--- |
| `voice_fall_cartoon.wav` | 在空中被扔飛、摔落時的慘叫 | [Freesound 751702](https://freesound.org/people/el_boss/sounds/751702/)，el_boss，"Cartoony Scream - Character Knocked Out (3 of 3)"（高品質試聽 MP3 轉成單聲道，只裁掉頭尾靜音，峰值 −5 dB）；另加 1.75 秒漸弱回聲尾音（多重回聲＋6 kHz 低通） | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
| `voice_hurt_grunt.wav` | 被打時的痛叫 | [Freesound 547209](https://freesound.org/people/MrFossy/sounds/547209/)，MrFossy，"Voice_AdultMale_PainGrunts_09"（同上處理） | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
| `voice_fall_victim.wav` | 被扔飛、摔落時的慘叫（隨機） | [Freesound 813310](https://freesound.org/people/qubodup/sounds/813310/)，qubodup，"Victim Screaming"（同上處理）；另加 1.75 秒漸弱回聲尾音（多重回聲＋6 kHz 低通） | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
| `voice_fall_cartoon2.wav` | 被扔飛、摔落時的慘叫（隨機） | [Freesound 416840](https://freesound.org/people/tonsil5/sounds/416840/)，tonsil5，"Cartoon Scream 1.wav"（同上處理）；另加 1.75 秒漸弱回聲尾音（多重回聲＋6 kHz 低通） | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
| `voice_hurt_yell.wav` | 被打時的痛叫（隨機） | [Freesound 823508](https://freesound.org/people/riippumattog/sounds/823508/)，riippumattog，"pain yell male"（同上處理） | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
| `voice_hurt_scream.wav` | 被打時的痛叫（隨機） | [Freesound 272023](https://freesound.org/people/aldenroth2/sounds/272023/)，aldenroth2，"Male Scream"（同上處理） | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
| `voice_hurt_groan.wav` | 被打時的痛叫（隨機） | [Freesound 416839](https://freesound.org/people/tonsil5/sounds/416839/)，tonsil5，"Grunt1 - Death Pain.wav"（同上處理） | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
| `voice_hurt_heavy.wav` | 被重擊時的叫聲（扣血達一半以上） | [Freesound 416838](https://freesound.org/people/tonsil5/sounds/416838/)，tonsil5，"Grunt2 - Death Pain.wav"（同上處理） | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
| `explosion_boom.wav` | 炸彈爆炸 | [Freesound 587183](https://freesound.org/people/derplayer/sounds/587183/)，derplayer，"explosion_03.wav"（高品質試聽 MP3 轉成單聲道；裁掉開頭空白，1.6 秒剪短成 0.75 秒並淡出，平均音量約 −15 dB，比叫聲大） | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |
| `fuse_sparkler.wav` | 炸彈引信燃燒（循環） | [Freesound 870291](https://freesound.org/people/funkysandwich/sounds/870291/)，funkysandwich，"sparkler_loop1"（高品質試聽 MP3 轉成單聲道；250 Hz 高通、壓縮動態，頭尾交叉淡化成 2.98 秒無縫循環，平均音量約 −24 dB） | [CC0 1.0](http://creativecommons.org/publicdomain/zero/1.0/) |

## 程式合成（鐵軌場地，T-527）

| 檔名 | 用途 | 來源 | 授權 |
| :--- | :--- | :--- | :--- |
| `rail_bell_1.wav` | 火車進站鈴聲 | `tools/audio/synth.py`（程式合成） | 本專案原創，無第三方授權 |
| `rail_horn_1.wav` | 火車鳴笛 | `tools/audio/synth.py`（程式合成） | 本專案原創，無第三方授權 |
| `rail_pass_1.wav` | 火車通過聲 | `tools/audio/synth.py`（程式合成） | 本專案原創，無第三方授權 |
