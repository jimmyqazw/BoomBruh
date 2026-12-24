# 把對戰伺服器放上 Google Cloud（T-722、T-724）

伺服器是一台 Compute Engine 虛擬機，跑沒有畫面的 Godot，用 UDP 43310 收玩家連線。
每個房間是自己的一個程式，用後面的連接埠（預設 43311～43314），一個房間出問題不會影響別的房間。
不用 Cloud Run：它只收 HTTP 類的連線，收不了這個遊戲用的 UDP。

## 目前能玩什麼
2～8 人（可加電腦）、紅藍兩隊、全部模式與全部地圖，也有道具箱。沒有史詩慢動作。
一台伺服器預設最多同時 4 個房間，滿了會請玩家稍後再開。
有人在比賽中離開，由電腦接手他的角色，其他人繼續玩；離開的人要等這一輪結束才能再加入。
連線沒有加密，也沒有帳號，只適合測試。

## 第一次部署
1. 到 <https://console.cloud.google.com> 登入、建立專案，並替專案開啟計費。記下「專案 ID」。
2. 在 Mac 安裝工具並登入（瀏覽器會跳出來）：
   ```bash
   brew install --cask gcloud-cli
   ```
   ```bash
   gcloud auth login
   ```
   ```bash
   gcloud config set project 你的專案ID
   ```
3. 在專案資料夾部署。第一次會問是否建立 SSH 金鑰，按 Enter 即可：
   ```bash
   tools/deploy/gcp.sh up
   ```
   已經在網頁上買好虛擬機的話，先查名稱與區域，再帶著它們部署（之後每個 `gcp.sh` 指令都要帶上）。
   需要 Debian 或 Ubuntu、x86_64（E2、N2、N2D 等機型）、有外部 IP：
   ```bash
   gcloud compute instances list
   ```
   ```bash
   NAME=機器名稱 ZONE=區域 tools/deploy/gcp.sh up
   ```
4. 用兩個自動玩家測試線路：
   ```bash
   tools/deploy/gcp.sh check
   ```

## 玩家加入
每台電腦都要有**同一版遊戲**。打包給 Apple 晶片 Mac 的版本：
```bash
tools/deploy/build_mac.sh
```
產生 `build/Bombgame.app` 與可以傳給朋友的 `build/Bombgame-mac.zip`。它沒有經過 Apple 公證，朋友第一次開會被擋：到「系統設定 → 隱私權與安全性」按「強制打開」。

打包給 Windows（64 位元）的版本，在 Mac 上執行即可，產生 `build/Bombgame-windows.zip`：
```bash
tools/deploy/build_windows.sh
```
朋友要先整個解壓縮，再開 `Bombgame.exe`；出現「Windows 已保護您的電腦」時按「其他資訊 → 仍要執行」。
Mac 和 Windows 可以一起連線玩。Intel Mac 沒有打包版，要用 Godot 4.8 開專案執行（第一次先用編輯器開一次，讓它匯入素材）。

1. 房主：開始遊戲 → 在「伺服器位址」填 `up` 印出的位址 → 創建房間 → 打開「線上房間」→ 創建。
2. 房主在房間按「邀請」→「複製房間代碼」，傳給朋友（內容是 `代碼@位址`）。
3. 朋友：開始遊戲 → 把內容貼到「輸入房間代碼」→ 加入房間。位址會記住，下次只要輸入代碼。
4. 至少兩位玩家上場後，房主按「開始遊戲」。

## 平常使用
| 要做的事 | 指令 |
| :--- | :--- |
| 更新成新版程式 | `tools/deploy/gcp.sh up`（進行中的比賽會中斷） |
| 看紀錄 | `tools/deploy/gcp.sh logs` |
| 測完關機 | `tools/deploy/gcp.sh stop` |
| 再開機（位址會變） | `tools/deploy/gcp.sh start` |
| 全部刪除（自己買的虛擬機會保留，只刪防火牆規則） | `tools/deploy/gcp.sh delete` |

只讓特定人連線：`ALLOW=你的IP/32,朋友的IP/32 tools/deploy/gcp.sh up`。每次 `up` 都要帶上，沒帶就會恢復成所有人可連。

## 房間數量
`ROOMS=8 MACHINE=e2-standard-4 tools/deploy/gcp.sh up`。每次 `up` 都要帶上，沒帶就會恢復成 4 個房間。
機型只在第一次建立時有效，要換機型先 `delete`。在 M1 上一個 4 人房間約用掉一個核心的 14～21%、100～160 MB 記憶體；雲端的核心比較慢，還沒量過，房間開多了要看紀錄有沒有「主機太慢」。

## 看懂紀錄
每行開頭的 `[代碼]` 是房間。比賽中每個房間每 30 秒寫一行。「運算正常：每秒 120 步」代表機型夠快。
出現「主機太慢」時，所有人會看到慢動作，先刪除再換機型：`tools/deploy/gcp.sh delete`，然後 `MACHINE=n2d-standard-2 tools/deploy/gcp.sh up`。

## 費用
虛擬機**開著就計費**，沒人玩也一樣，測完請 `stop`。關機後只剩 10 GB 硬碟的費用。價格以 [Google 的試算工具](https://cloud.google.com/products/calculator) 為準（機型 `e2-standard-2`、地區 `asia-east1`）。

## 連不上時
- 「連不到伺服器」：確認位址沒變、虛擬機開著，以及公司或學校網路有沒有擋 UDP。
- 「遊戲版本不同」或畫面錯亂：兩邊不同版，重新 `up` 並請朋友更新。
- 「伺服器的 4 個房間都有人了」：等其中一個房間的人都離開，或用 `ROOMS` 加開。
- 「比賽進行中」：等那個房間這一輪結束再加入。
