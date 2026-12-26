# 把對戰伺服器放上 Google Cloud（T-722、T-724）

伺服器是一台 Compute Engine 虛擬機，跑沒有畫面的 Godot，用 UDP 43310 收玩家連線。
每個房間是自己的一個程式，用後面的連接埠（從 43311 開始），一個房間出問題不會影響別的房間。
不用 Cloud Run：它只收 HTTP 類的連線，收不了這個遊戲用的 UDP。

## 目前能玩什麼
2～8 人（可加電腦）、紅藍兩隊、全部模式與全部地圖，也有道具箱。沒有史詩慢動作。
一台伺服器可以同時主持很多房間，數量依機器自動決定，滿了會請玩家稍後再開。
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
| 抓回比賽的量測資料並印出報表 | `tools/deploy/gcp.sh metrics` |
| 測完關機 | `tools/deploy/gcp.sh stop` |
| 再開機（位址會變） | `tools/deploy/gcp.sh start` |
| 全部刪除（自己買的虛擬機會保留，只刪防火牆規則） | `tools/deploy/gcp.sh delete` |

只讓特定人連線：`ALLOW=你的IP/32,朋友的IP/32 tools/deploy/gcp.sh up`。每次 `up` 都要帶上，沒帶就會恢復成所有人可連。

## 量測資料（T-741）
伺服器會把每場比賽的延遲、丟包、斷線、慢動作與戰績寫在 `/var/lib/bombgame/metrics`，欄位見 `docs/net_metrics/`。不會自動刪除（PO 2026-12-26）。磁碟剩不到 1 GB 就不再記錄。不記名字、IP 或房間代碼。

每場比賽另有一個錄影檔 `tape_*.bgt`（T-743）：每個按鍵封包、每份狀態、所有事件、線路與每一步的耗時。8 人一局實測約每分鐘 0.8 MB。磁碟剩不到 3 GB 就停止錄影，`server_round` 的 `taped` 會是 0。抓回後用 `tools/net_tape.sh export <資料夾>` 轉成 CSV，用 `tools/net_tape.sh again <錄影>` 在現在的版本重跑。格式見 `docs/net_metrics/README.md`。

玩家端的資料（每幀長度、角色位置、按鍵回應、急跳、裝置規格）只有在玩家同意後才會送出。第一次進線上房間會問一次，之後可在設定的「分享匿名遊玩數據」更改，預設關閉。公開發行前要有隱私說明。

抓回來的檔案在 `build/metrics/<機器名稱>/`，每張表另存成 `csv/` 裡的 CSV。要分組看：`tools/net_report.py build/metrics/bombgame --by device_class`（也可用 `region`、`people`、`map_id`、`mode_id`、`build_id`、`variant`）。

比較兩種做法時，部署前加上 `VARIANT=名稱`，資料會標上這個名稱。

## 放到阿里雲（T-742）
1. 在阿里雲控制台準備一台 x86_64、Ubuntu 或 Debian、有公網 IP 的 ECS 或輕量應用伺服器，至少 2 核心 4 GB。
2. 安全組（輕量伺服器叫防火牆）放行 UDP 43310 到 43374，來源 0.0.0.0/0。
3. 安裝阿里雲 Workbench CLI，自己在終端機執行 `workbench config` 填入 RAM 使用者的 AccessKey。不要用主帳號的 AccessKey，也不要貼到對話或檔案裡。
4. `ID=i-xxxx REGION=地域 tools/deploy/aliyun.sh up`，之後用 `check`、`load`、`logs`、`metrics`。

用 SSH 密碼登入的機器不需要第 3 步。先自己開一條共用連線（4 小時後自動關閉），再把 `ID=i-xxxx` 換成 `SSH=root@位址`：
`ssh -fNM -S ~/.ssh/bombgame-aliyun -o ControlPersist=4h root@位址`

腳本不會購買、關閉或刪除機器，也不會改安全組。

## 選機房
延遲主要看玩家離機房多遠。每位玩家先關掉 VPN，再各自量一次（Mac）：
```bash
tools/deploy/regions.sh
```
選對所有人都不太慢的一個，把該行的 `ZONE=…` 放在每個 `gcp.sh` 指令前面，例如 `ZONE=asia-northeast1-b tools/deploy/gcp.sh up`。預設是台灣 `asia-east1-b`。

## 房間數量
伺服器啟動時自己決定：每個核心 2 個房間、每個房間留 150 MB 記憶體，最多 64 個。想要更多房間就用更大的機型：

| 機型 | 自動開的房間數 |
| :--- | :--- |
| `e2-standard-2`（預設） | 4 |
| `e2-standard-4` | 8 |
| `e2-standard-8` | 16 |
| `e2-standard-16` | 32 |

```bash
MACHINE=e2-standard-8 tools/deploy/gcp.sh up
```
機型只在第一次建立時有效，要換機型先 `delete`。機型越大費用越高。
`e2-micro`、`e2-small` 這類共用核心的機型長時間跑不滿，自動算出的數量會太多，請用 `ROOMS=1` 指定。

部署後實測這台機器撐不撐得住（數字是要同時開的房間數，別在有人玩的時候跑）：
```bash
tools/deploy/gcp.sh load 4
```
全部「正常」才代表夠快，也可以用 `ROOMS=數字` 自己指定上限（每次 `up` 都要帶上）。
在 M1 上，12 個 4 人房間同時比賽都是全速，每個約用一個核心的 20%、100 MB。雲端每核心 2 個房間是估計值，還沒實測。
有房間慢到不足九成速度時，伺服器會暫時不開新房間，已經在玩的不受影響。

## 看懂紀錄
每行開頭的 `[代碼]` 是房間。比賽中每個房間每 30 秒寫一行。「運算正常：每秒 120 步」代表機型夠快。
出現「主機太慢」時，所有人會看到慢動作，先刪除再換機型：`tools/deploy/gcp.sh delete`，然後 `MACHINE=n2d-standard-2 tools/deploy/gcp.sh up`。

## 費用
虛擬機**開著就計費**，沒人玩也一樣，測完請 `stop`。關機後只剩 10 GB 硬碟的費用。價格以 [Google 的試算工具](https://cloud.google.com/products/calculator) 為準（機型 `e2-standard-2`、地區 `asia-east1`）。

## 連不上時
- 「連不到伺服器」：確認位址沒變、虛擬機開著，以及公司或學校網路有沒有擋 UDP。
- 「遊戲版本不同」或畫面錯亂：兩邊不同版，重新 `up` 並請朋友更新。
- 「伺服器的 N 個房間都有人了」：等其中一個房間的人都離開，或換更大的機型。
- 「伺服器現在很忙」：有房間已經變慢，換更大的機型。
- 「比賽進行中」：等那個房間這一輪結束再加入。
