# SAOFD Optimizer (CPU / GPU / Network)

**SWORD ART ONLINE Fractured Daydream（Steam / Windows 版）** 向けの、**Easy Anti-Cheat（EAC）に干渉しない範囲**で CPU ボトルネック・GPU 負荷・通信ジッター／送信遅延を最適化する設定＆自動スクリプト集です。

* **実行ファイル（`.exe`）・`.pak`・`.ucas`・`.dll` は一切改変しません。**
* Unreal Engine 5.1 の公式 INI 設定と、Windows 標準の電源・スケジューラ・ネットワーク設定のみを使用します。
* **すべての変更は自動バックアップされ、ワンクリックで導入前の状態へ完全復元できます。**
* 環境固有のパスや NIC 名をハードコードしていないため、Intel / AMD・Realtek / Intel NIC・任意の Steam ライブラリ先で動作します。

---

## 目次

* [対象環境・前提](#対象環境前提)
* [ファイル構成](#ファイル構成)
* [クイックスタート（導入手順）](#クイックスタート導入手順)
* [元に戻す方法（アンインストール）](#元に戻す方法アンインストール)
* [手動設定（重要）](#手動設定重要)
* [最適化内容の詳細](#最適化内容の詳細)
* [検証で判明した注意点・不採用設定](#検証で判明した注意点不採用設定)
* [トラブルシューティング](#トラブルシューティング)
* [免責事項](#免責事項)

---

## 対象環境・前提

| 項目 | 対応 |
|---|---|
| ゲーム | SWORD ART ONLINE Fractured Daydream（Steam / Windows / UE 5.1 / D3D11） |
| OS | Windows 10 / Windows 11（64bit） |
| CPU / GPU | Intel / AMD CPU、NVIDIA / AMD / Intel GPU（全環境対応） |
| ネットワーク | 有線 LAN（Realtek / Intel / Killer 等を自動検出。Wi-Fi 環境では NIC 設定のみ自動スキップ） |

> **注意**：導入前に **SAOFD を一度起動して終了** しておいてください（設定フォルダ `%LOCALAPPDATA%\SAOFD\Saved\Config\Windows\` を生成するため）。また、スクリプト実行時は **SAOFD を完全に終了** してください。

---

## ファイル構成

```text
saofd-optimizer/
├── 1_Install_INI_CPU.bat          # [Step 1] INI導入：CPU負荷軽減版（画質維持寄り）
├── 1_Install_INI_Full.bat         # [Step 1] INI導入：CPU＋GPU最軽量版（最大FPS）
├── 1_Uninstall_INI.bat            # [復元] INIを初回バックアップから完全復元
├── 2_Apply_OS_Network_Opt.bat     # [Step 2] OS・電源・MMCSS・IFEO・NIC・QoS・Defender最適化（要管理者）
├── 2_Restore_OS_Network_Opt.bat   # [復元] OS・NIC設定を導入前の実機状態へ完全復元（要管理者）
├── 3_VBS_HVCI_OFF_MaxFPS.bat      # [Step 3 任意] VBS＋メモリ整合性(HVCI)をOFF（CPU性能優先）
├── 3_VBS_HVCI_ON_Vanguard.bat     # [Step 3 任意] VBS＋メモリ整合性(HVCI)をON（Riot Vanguard等を使う時）
├── scripts/                       # 実処理の PowerShell スクリプト群
└── snippets/
    ├── cpu/                       # CPU負荷軽減＋受信スレッド/帯域最適化スニペット
    ├── full/                      # CPU＋GPU最軽量＋受信スレッド/帯域最適化スニペット
    └── net_30hz/                  # 任意：クライアント送信レート30Hz化スニペット
```

---

## クイックスタート（導入手順）

ZIP をダウンロードして任意のフォルダに展開してください（※`backup/` フォルダを同じ場所に作るため、復元するまでフォルダを削除・移動しないでください）。

### Step 1：ゲーム INI 最適化（どちらか 1 つを実行）

| バッチファイル | 向いている環境 | 特徴 |
|---|---|---|
| **`1_Install_INI_CPU.bat`** | 建物や20人マルチで CPU が律速し、GPU には余裕がある環境 | 画質への影響を最小限にし、CPU ドローコール・影収集・Niagara・GC・受信処理に絞って軽量化 |
| **`1_Install_INI_Full.bat`** | GPU にも余裕がない／とにかく FPS を最大化したい環境 | CPU 最適化に加え、ポストエフェクト・フォグ・影・マテリアル品質を最低化（**敵の攻撃予兆・衝撃波は見える状態を維持**） |

* 実行中に `Include 30Hz send-rate tuning [Y,N]?` と聞かれます。
  * **`N`（標準・最も安全）**：受信スレッド分離＋帯域制限解除のみ適用（送信頻度はデフォルトの 15 Hz のまま）。
  * **`Y`（低遅延寄り）**：サーバー Tick（30 Hz）に合わせてクライアント送信上限と移動送信頻度を 30 Hz 化（通常の 2 倍の送信頻度になります。詳細は下記参照）。
* 既存の `CachedClientID` や `Paths` など PC 固有の設定は保持したまま、必要な行だけを安全にマージします。

### Step 2：Windows OS・CPU・有線 NIC 最適化（推奨）

* **`2_Apply_OS_Network_Opt.bat`** をダブルクリック（UAC で「はい」を選択）。
* 変更前に **お使いの PC の元の電源プラン・レジストリ・NIC 設定を `backup/os_state.json` へ自動記録** します。
* 完了後、**PC を 1 回再起動** すると MMCSS 設定が完全に反映されます。

### Step 3（任意）：VBS / メモリ整合性（HVCI）の切替

Windows 11 では標準でコア分離（HVCI / VBS）が有効になっており、D3D11＋EAC のゲームでは **CPU 負荷・1% Low FPS に数〜十数% のペナルティ** が発生します。

* CPU 性能をさらに引き上げたい場合：**`3_VBS_HVCI_OFF_MaxFPS.bat`** を実行して再起動。
* **VALORANT / League of Legends（Riot Vanguard）や FACEIT** など HVCI 必須のゲームを遊ぶ時だけ：**`3_VBS_HVCI_ON_Vanguard.bat`** を実行して再起動。

> **セキュリティ上の注意**：HVCI / VBS をオフにすると Windows のカーネル保護機能が 1 段階下がります。リスクを理解したうえで任意にご利用ください。なお、WSL2 やエミュレータに影響する `hypervisorlaunchtype` は変更しません。

---

## 元に戻す方法（アンインストール）

1. **INI を戻す**：SAOFD を終了して **`1_Uninstall_INI.bat`** を実行（初回導入時に保存した `backup/ini_original/` へ完全復元されます）。
2. **OS・NIC 設定を戻す**：**`2_Restore_OS_Network_Opt.bat`** を実行し、PC を再起動（`backup/os_state.json` に保存された導入前の値へ完全復元されます）。
3. **VBS / HVCI を戻す**：**`3_VBS_HVCI_ON_Vanguard.bat`** を実行して再起動。

---

## 手動設定（重要）

スクリプトだけでは変えられない、効果の大きい 4 項目です。

### 1. Steam 起動オプション
Steam ライブラリ → SAOFD 右クリック → プロパティ → 一般 → 起動オプションに以下を設定：

```text
-high -nothreadtimeout
```

*(※`-usehyperthreading` や `-noverifygc` は UE 5.1 Shipping ビルドでは効果がありません。また **`-norhithread` は D3D11 で Render Thread 負荷を増やすため入れないでください**)*

### 2. GPU ドライバ設定（特に NVIDIA + D3D11 で効果大）
**NVIDIA コントロールパネル → 3D 設定の管理 → プログラム設定 → `SAOFD.exe`**：

| 設定項目 | 推奨値 | 理由 |
|---|---|---|
| **スレッドした最適化** | **オン** | **最重要**。D3D11 のドライバ描画コマンド変換をマルチスレッド化し CPU ボトルネックを緩和 |
| **電源管理モード** | **パフォーマンス最大化を優先** | 低解像度・低 GPU 負荷時にクロックが落ちてフレーム時間が乱れるのを防止 |
| **低遅延モード** | **オン** | CPU 律速時に `ウルトラ` にすると FPS が低下しやすいため `オン` 推奨 |
| **シェーダー キャッシュ サイズ** | **無制限**（または 10GB） | シェーダー再コンパイルによる CPU カクつきを防止（グローバル設定） |
| **テクスチャ フィルタリング - クオリティ** | **ハイ パフォーマンス** | GPU 帯域・負荷の削減 |

### 3. ゲーム内グラフィック設定の注意点
* 影・SSAO・SSR・モーションブラー・被写界深度・アンチエイリアス・草の密度などはゲーム側が高優先度（`SetByConsole`）で上書きするため、**ゲーム内メニューから最低に設定**してください。
* **テクスチャ品質だけ注意**：`最低 (0)` にすると `r.Streaming.PoolSize` が **500 MB** まで絞られます。VRAM が **8 GB 以上**ある環境ではプール不足で CPU 側のテクスチャ入替負荷（ストリーミング・スラッシング）が増える場合があるため、**`低〜中 (1〜2)` と比較**することをおすすめします。
* **フレームレート上限**：ゲーム仕様上、FPS が変動するとマウス視点感度が変わります。感度を安定させたい場合は RTSS やドライバ側で安定した FPS に固定してください。

### 4. NIC ドライバ更新（特に Realtek 標準ドライバのままの場合）
Windows 標準の古い Realtek ドライバ（例：2020 年版 `10.39.*`）のままになっている PC が多く見られます。マザーボード公式サイト・Realtek 公式・Microsoft Update カタログから最新の Windows 11 ドライバ（NetAdapterCx `1168.*` / `1125.*` または NDIS `10.7x.*`）へ更新し、更新後に **`2_Apply_OS_Network_Opt.bat`** を再実行すると効果的です。

---

## 最適化内容の詳細

### INI（CPU・GPU・通信）

| カテゴリ | 主な設定 | 効果 |
|---|---|---|
| **CPU 描画・カリング** | `r.MinScreenRadiusForDepthPrepass=0.08`、`r.MinScreenRadiusForCSMDepth=0.15`、`r.Shadow.RadiusThreshold=0.15`、`r.Shadow.PerObject=0`、`r.Shadow.Preshadows=0`、`r.ViewDistanceScale=0.01`、`r.DetailMode=0`、`r.CustomDepth=0` | `MaxDrawDistance` 未設定の遠景・小物や 20 人マルチのオブジェクト影・プレシャドウによる CPU ドローコールを削減 |
| **CPU 並列・物理・FX** | `r.MeshDrawCommands.DynamicInstancing=1`、`r.ParallelInitViews=1`、`r.ParallelGatherShadowPrimitives=1`、`p.ClothPhysics=0`、`r.EmitterSpawnRateScale=0.25`、`fx.Niagara.ForceAutoPooling=1`、`fx.AllowAsyncTick=1` | 骨・当たり判定に影響させずクロス計算と Niagara 生成/Tick 負荷を分散・削減 |
| **GC・ストリーミング** | `gc.TimeBetweenPurgingPendingKillObjects=300`、`gc.IncrementalBeginDestroyEnabled=1`、`gc.MultithreadedDestructionEnabled=1`、`s.AsyncLoadingTimeLimit=2.0`、`r.Streaming.FramesForFullUpdate=60` | 戦闘中の GC 停止スパイクとレベルストリーミングによるフレーム引っ掛かりを軽減（※RAM 32GB 以上なら `300` → `600` にしても可） |
| **通信（標準適用）** | `net.IpNetDriverUseReceiveThread=1`、`MaxClientRate=100000`、`MaxInternetClientRate=100000`、`ConfiguredInternetSpeed=100000`、`SocketReceiveBufferSize=131072` | UDP 受信を専用スレッドへ分離して Game Thread 負荷と受信ジッターを削減。20 人レイド時のクライアント側帯域制限によるパケット詰まりを防止 |
| **通信（任意 30Hz）** | `MaxNetTickRate=120`、`ClientNetSendMoveDeltaTime=0.0333`（`Game.ini`） | 既定の 15 Hz（66.7ms）送信ゲートを解除し、サーバー Tick（30 Hz）に 1:1 同期 |
| **GPU（Full版のみ）** | `r.SceneColorFormat=0`、`r.MaterialQualityLevel=0`、`r.VolumetricFog=0`、`r.BloomQuality=0`、`r.ParticleLightQuality=0`、`r.CapsuleShadows=0`、`r.Fog=0` ほか | GPU パスおよびパーティクルライト等の描画負荷を徹底削減 |

### OS・ネットワーク（`2_Apply_OS_Network_Opt.bat`）

1. **電源プラン**：高パフォーマンスへ切替（Modern Standby 端末では現行プランの AC ブースト設定を最適化）
2. **MMCSS**：`NetworkThrottlingIndex=0xffffffff`（音声再生中のパケット間引き解除）、`SystemResponsiveness=10`、`Tasks\Games` を `High` 優先度化
3. **IFEO CPU 優先度**：`SAOFD.exe\PerfOptions\CpuPriorityClass=3`（EAC 起動後の変更ブロックを回避する Windows 正規機能で高優先度起動）
4. **有線 NIC**：アクティブな物理有線アダプタを自動検出し、省電力系（EEE / Green Ethernet / GigaLite）・割り込みモデレーション・フロー制御・LSO・RSC を無効化、IPv4/TCP/UDP チェックサムオフロードを有効化（CPU 負荷軽減）、送受信バッファを適正化
5. **QoS**：`SAOFD.exe` の UDP 通信に **DSCP 46 (EF)** を付与
6. **Defender 除外**：Steam ライブラリから SAOFD インストール先を自動検出し、`%LOCALAPPDATA%\SAOFD` と併せてリアルタイムスキャン対象から除外

---

## 検証で判明した注意点・不採用設定

| 項目 | 理由・検証結果 |
|---|---|
| **`-dx12` 強制起動** | SAOFD は `D3D11TargetedShaderFormats=PCD3D_SM5` のみでクックされているため、`Engine.ini` で `D3D12TargetedShaderFormats=PCD3D_SM5` を与えて `D3D12Core.dll` を読み込ませても、初回描画の PSO 生成で `PipelineStateCache.cpp:238 (Shader compilation failures are Fatal.)` となり起動不可。EAC 保護下での DX12 化・DXVK 導入は不可 |
| **`sg.*Quality=0`（`GameUserSettings.ini`）** | 既定の `3` から `0` に下げると、建物の多い場面でかえって FPS が低下するため変更しない |
| **`r.OneFrameThreadLag=0` / `r.FinishCurrentFrame=1`** | 入力遅延は減るが CPU 律速環境では FPS が低下するため不採用 |
| **`r.HZBOcclusion=1` / `r.EarlyZPass=0` / `r.DBuffer=0`** | D3D11 環境では入れないほうが FPS が高い |
| **`Slate.EnableGlobalInvalidation=1`** | ミニマップの更新が遅延するため不採用 |
| **`r.SkeletalMeshLODBias` / `a.URO.*` / `p.AnimDynamics=0`** | 戦闘中の FPS 改善効果が乏しく、攻撃判定ソケットに影響するリスクがあるため不採用 |
| **物理 Ping（RTT）の限界** | INI・OS・NIC 設定で改善できるのはローカル処理遅延・送信ゲート遅延・ジッターまで。物理的な Ping 値そのものは回線（IPoE / IPv6）・ルーターのバッファブロート対策（SQM）・サーバーまでの経路（ゲーミング VPN 等）に依存します |
| **30 Hz 送信レート設定について** | 既定（15 Hz）の 2 倍の送信頻度になります。サーバー Tick（30 Hz）に一致させた控えめな値（従来の 120 Hz/8 倍設定より安全）ですが、通信挙動の変更に不安がある場合は導入プロンプトで `N` を選んでください |

---

## トラブルシューティング

* **起動しない／戦闘中にクラッシュする**：
  `%LOCALAPPDATA%\SAOFD\Saved\Config\Windows\Engine.ini` から以下の順に 1 行ずつ削除して切り分けてください：
  1. `fx.AllowAsyncTick=1`
  2. `net.IpNetDriverUseReceiveThread=1`
  3. `r.SceneColorFormat=0`（Full 版の場合）
* **敵のハイライトが見えにくい**：`r.CustomDepth=0` を削除してください。
* **エフェクトが薄すぎる**：`r.EmitterSpawnRateScale=0.25` を `0.5` または `1` に変更してください（`0.03` 以下にするとボスの衝撃波が見えなくなります）。
* **完全に元に戻したい**：`1_Uninstall_INI.bat` と `2_Restore_OS_Network_Opt.bat` を実行してください。

---

## 免責事項

本リポジトリのスクリプトおよび設定ファイルは自己責任でご利用ください。ゲームのアップデート等により設定の効き方や挙動が変わる場合があります。本ツールの利用によって生じたいかなる不具合・損害についても作者は責任を負いません。
