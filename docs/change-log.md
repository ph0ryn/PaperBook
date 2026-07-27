# PaperBook 変更記録

## 文書情報

- 状態: 運用中
- 対象: 要求、設計、実装、検証へ影響する変更
- 要求の正本: [`spec.md`](spec.md)
- 設計の正本: [`architecture.md`](architecture.md)
- 実装計画: [`implementation-plan.md`](implementation-plan.md)

## 記録方針

この文書は、変更内容、理由、影響範囲、関連 artifact、残課題を追跡する
change-control artifact である。実装の進行を要求承認や要求適合の証拠として扱わない。
検証の実行条件、期待値、結果、残課題は別の validation artifact に記録する。

## 2026-07-27 — CHG-001 Milestone 1 の実装開始

### 変更概要

- 要求ゲートと設計ゲートが未通過であることを維持したまま、明示的な実装開始承認に
  基づいて Milestone 1 へ着手した。
- SwiftPM の target を domain、persistence、SwiftUI executable に分離し、
  GRDB 7.11.1 を exact pin した。
- library bootstrap、元写真の二段階確定、起動時 reconciliation、実 DB の状態を表示する
  最小の縦断経路を追加した。
- `implementation-plan.md` を実装開始時 baseline と現在の到達点が区別できる内容へ
  更新した。
- 実装結果を commit `6c51dff` として確定し、実行条件、結果、未検証範囲を
  [`validation.md`](validation.md) に記録した。

### 理由

後続の camera、processor、job 実装に先立ち、元写真を不変成果物として保存し、
異常終了後に追跡可能な状態を復元する基盤を、独立して検証可能な単位で構築するため。

### 対応要求

- FR-005、NFR-001、AC-003、AC-011: 元写真の非上書き保存と durable commit の基盤
- FR-009、NFR-001、AC-007: capture sequence の一意性と永続化の基盤
- FR-010、NFR-002、AC-012: artifact metadata、hash、世代追跡へ向けた基盤
- FR-011、NFR-006、AC-010: migration、integrity check、起動時 recovery の基盤
- NFR-003: processor から独立した元写真保存経路

この対応は基盤実装の traceability を示すものであり、各要求または受け入れ条件への
製品適合を示さない。

### 設計と実装の差分

- v1 の `PendingFileCommit` schema は元写真一件の確定に限定し、
  `producerJobID` は `nil` に限定している。
- architecture が定義する汎用 commit group、複数必須出力、`PipelineRun`、`Job`、
  `JobAttempt`、producer relation は実装していない。
- 通常実行中の書込み失敗が残した不完全 staging file は `Recovery` へ隔離して
  reservation を解放する。異常終了後の起動時に検出した不一致 file は暗黙に処分せず、
  pending row とともに保持する。該当 capture sequence は保留し、UI は
  recovery-required として区別する。
- 起動時には管理対象の `Artifacts` と `Staging` を照合し、DB 未参照 file を削除せず
  `Recovery` へ隔離する。`Recovery` の retention と想定外の nested directory は
  本マイルストーンでは扱わない。
- recovery UI は状態と診断 detail の提示に限定し、推奨復旧操作と app 内からの復旧実行は
  実装していない。
- encoded image bytes の形式妥当性は検査していない。Milestone 1 の test は永続化
  protocol を対象とし、実 JPEG または HEIC の受け入れを対象としない。

### 後続変更

- Milestone 2 の前に、汎用 commit group と job provenance を扱う schema migration を
  追加する。
- CameraService 導入時に、encoded bytes と file type の形式妥当性を確認する入力境界を
  実装する。
- recovery issue ごとの推奨操作と app 内からの再照合を設計し、別 task として実装する。

### 検証状態

Milestone 1 の repository 標準 format、lint、test、debug / release build は成功した。
実行条件、18 test の対象、coverage、warning、未確認範囲は
[`validation.md`](validation.md) を正本とする。この成功は要求ゲート通過を意味しない。

### ゲートと製品仕様への影響

- `spec.md` の要求ゲートは未通過のままである。
- `architecture.md` の設計ゲートは未通過のままである。
- 対象資料、対象言語、Markdown 規則、品質閾値、保存・削除、export の未決事項を
  確定していない。
- 製品上の非対象を追加していない。

## 2026-07-27 — CHG-002 Built-in camera preview の先行実装

### 変更概要

- 明示的な UI 改善指示に基づき、job schema より先に built-in camera live preview を
  Milestone 2 として実装する順序へ変更した。
- camera preview lifecycle と将来の撮影状態機械を分離し、permission 待ち、起動中、
  running、paused、stopped、interrupted、利用不能を transient state として提示する。
- library reconciliation 成功後は preview-only CameraService を開始できるが、
  scheduler と撮影状態が揃うまで capture、解析、保存を有効化しない設計へ更新した。
- SwiftPM だけで camera usage metadata を executable へ埋め込む方針を追加した。

### 理由

現在の UI は library の内部状態だけを表示し、利用者が camera 映像や camera の実状態を
確認できない。FR-001 と FR-002 の最小 preview 基盤を先に接続し、アプリの主目的を
画面上で検証可能にするため。

### 影響範囲

- `Package.swift` と executable metadata
- transient domain camera state
- AVFoundation CameraService と専用 serial execution context
- AppKit preview layer bridge、SwiftUI layout、camera controls
- camera state test と実機 validation

### 設計上の限定

- library が recovery-required の場合は camera permission を要求せず、preview を開始しない。
- preview は起動しても、静止画撮影、解析、Page 作成、Artifact commit は実行しない。
- library ready 後の自動 preview start と初期 layout は今回の指示に応じる provisional
  behavior であり、最終の取込 session UX として確定しない。
- 外部 camera、format、frame rate、mirroring、最終 aspect は確定しない。
- FR-001、FR-002、AC-001 全体への製品適合は主張しない。

### 関連 artifact

- 要求: [`spec.md`](spec.md) FR-001、FR-002、FR-011
- 設計: [`architecture.md`](architecture.md) Presentation、CameraService、
  Preview-only lifecycle、起動時復旧
- task: [`implementation-plan.md`](implementation-plan.md) Milestone 2
- validation: `camera-preview-validation.md` に実装後の証拠を記録する。

### ゲートへの影響

- `spec.md` の要求ゲートは未通過のままである。
- `architecture.md` の設計ゲートは未通過のままである。
- 未決の資料認識、品質、撮影、permission UX を確定していない。

## 2026-07-27 — CHG-003 一ページ自動撮影の実装承認

### 変更概要

- built-in camera live preview の次の Milestone 3 として、実 preview frame の
  Vision 解析から一回の自動静止画撮影、元写真の durable commit までを接続する
  一ページ限定 vertical slice の実装承認を記録した。
- `LiveCaptureProcessingParameters` の provisional な versioned profile を注入し、
  資料候補の品質と時系列安定性を検査する設計を追加した。
- `AVCapturePhotoOutput` への自動要求を一回に限定し、元写真 commit 後は
  `waitingForChange` を終端として自動 rearm しない設計を追加した。
- `implementation-plan.md` に scope、non-scope、完了条件、automated test と実機確認の
  pass criteria を追加した。

### 理由

Milestone 2 は利用者が内蔵 camera の実映像と lifecycle を確認できるが、資料認識、
静止画撮影、Page、Artifact の確定へは接続していない。未決のページ交換や製品品質基準を
先に確定せず、既存の `OriginalArtifactStore` までを小さく検証可能な実経路として
接続するため。

### 現在状態からの設計差分

- preview-only CameraService に `AVCaptureVideoDataOutput` と
  `AVCapturePhotoOutput` を追加し、latest-frame-only の concrete analyzer へ接続する。
- concrete analyzer は実 `DetectDocumentSegmentationRequest` と画像品質指標を使用し、
  framework 非依存の transient analysis value だけを `ApplicationCore` へ返す。
- `LiveCaptureStateMachine` は analysis sample、安定状態、一件の
  in-flight capture、photo result、元写真 commit result を直列化する。
- `LiveCaptureProcessingParameters` は `schemaVersion`、`profileID`、解析間隔、
  資料占有率、鮮鋭度、最低・最高輝度、白飛び率、黒つぶれ率、四隅移動量、面積変化率、
  IoU、連続合格 sample 数、安定継続時間の field を持つ。`provisional()` の結果を
  composition root から注入する。
- 新しい active `CaptureSession` の `captureSequence = 0` を撮影要求時に予約し、
  photo bytes 受領後は既存の v1 `PendingFileCommit` と `OriginalArtifactStore` で
  一意性と durable commit を確定する。
- library reconciliation と `OriginalArtifactStore` の準備完了を一ページ撮影の
  enable 条件とする。Milestone 3 は post-capture job を生成しないため、
  `PipelineScheduler` の実装と開始を一ページ撮影の前提にしない。
- final file、Page、Artifact の DB commit が完了した後だけ `waitingForChange` と
  撮影完了を公開する。

### 影響範囲

- transient domain capture state、analysis result、`LiveCaptureProcessingParameters`
- CameraService の video output、photo output、encoded image validation
- Vision と画像品質評価を所有する LiveCaptureAnalyzer
- ApplicationCore の一ページ state coordination と stale result rejection
- active CaptureSession の作成、`OriginalArtifactStore` への接続
- SwiftUI の認識、調整、安定化、撮影要求、保存、保存完了、失敗表示
- analyzer、state machine、camera boundary、persistence integration の test

### 設計上の限定

- `waitingForChange` からの page-change rearm、同一ページ比較、連続撮影は実装しない。
- threshold profile は実装と技術検証用の provisional value であり、製品 acceptance や
  AC-002 の合格基準として固定しない。
- full-resolution document detection、segmentation mask、boundary completion、
  `PipelineRun`、`Job`、`JobAttempt`、scheduler、post-capture job enqueue は実装しない。
- `captureRequested` または `savingOriginal` 中の pause、stop、interruption の
  最終 semantics を確定しない。
- manual shutter、自動失敗後の retry UX、意図的な同一ページ再撮影を確定しない。
- 部分遮蔽、隠れた角、複数ページ、backpressure の製品適合を主張しない。

### 検証基準

- 実 Vision fixture で資料候補を検出し、資料なしの fixture を capture-ready にしない。
- 注入 profile と clock を使用し、連続合格 sample 数または安定継続時間の一方だけでは
  photo request が 0 件、両方の境界到達時と到達後の合計が 1 件である。
- threshold を外れる frame で安定判定を reset し、移動中 sequence を撮影しない。
- stale analysis、重複 callback、`waitingForChange` 後の frame が二回目の撮影または
  永続データ変更を発生させない。
- JPEG または HEIC として妥当な bytes だけを保存境界へ渡す。
- 実 SQLite と filesystem の integration test で Page、Artifact、
  `captureSequence = 0`、UTType、SHA-256、byte 数、final file を照合する。
- photo または store failure を撮影完了として通知せず、追加自動撮影を抑止する。
- 実機では資料の移動中に撮影せず、configured stability condition 後に一回だけ撮影し、
  同じ資料を保持しても再撮影しない。
- validation artifact に hardware、OS build、camera format、Vision revision、
  profile ID、schema version、全 threshold、実行 command、期待値、結果、残課題を記録する。

### 関連 artifact

- 要求: [`spec.md`](spec.md) FR-002、FR-003、FR-004、FR-005、FR-009、
  NFR-001、NFR-003、AC-002、AC-003、AC-011
- 設計: [`architecture.md`](architecture.md) CameraService、LiveCaptureAnalyzer、
  一ページ限定の自動認識と自動撮影、撮影状態機械、成果物の原子的確定
- task: [`implementation-plan.md`](implementation-plan.md) Milestone 3
- validation: milestone 固有の validation artifact に実装後の証拠を記録する。

### ゲートと製品仕様への影響

- `spec.md` は変更せず、要求ゲートは未通過のままである。
- `architecture.md` の設計ゲートは未通過のままである。
- 今回の明示的承認は Milestone 3 の実装開始に限定する。
- 対象資料、製品 threshold、ページ交換、連続撮影、full-resolution 処理、
  pause / stop semantics の未決事項を確定していない。
- 製品上の非対象を追加していない。

## 2026-07-27 — CHG-004 Milestone 2 / 3 の実装・検証結果

### 変更概要

- branch `feat/camera-preview` で built-in camera preview を commit `f9375c6`、
  実 Vision analysis を `fc5491a`、video / photo 境界を `0880067`、
  durable な一ページ application flow を `3586c69` として実装した。
- 実 persistence の保存失敗経路を `936b25e` で検証し、provisional sharpness profile を
  `9b2c95d` で調整した。
- Milestone 2 は内蔵 camera の実映像と pause / resume / stop / restart を実機確認した。
- Milestone 3 は実 Vision から一回の capture command、`CameraCapturedPhoto`、
  `OriginalArtifactStore`、GRDB、filesystem、`waitingForChange` までを自動 test で
  検証した。
- 実装上の型名に合わせ、現行文書の状態機械を `LiveCaptureStateMachine`、
  event を `LiveCaptureEvent`、command を `LiveCaptureCommand` として記録した。
  `LiveCaptureAnalysisResult.adjusting` は独立した adjustment 型ではなく、
  `Set<LiveCaptureAdjustmentReason>` を持つ。この修正は技術方針の変更ではない。

### 検証結果

- Swift 6.2、Xcode 26.0.1、macOS 26.5 build `25F71`、arm64 で
  `swift test --enable-code-coverage` の 64 tests / 12 suites、debug build、
  release build が成功した。
- `CFFIXED_USER_HOME` で隔離した fresh library と
  `MacBook Airのカメラ` を使用し、1920 x 1080、15–30 fps の実映像、
  `Camera live`、`Looking for a document` を確認した。
- 最初の live frame 後の read-only SQLite 件数は session 1、page 0、artifact 0、
  pending 0 で、restart 後も session 1 のままだった。
- 印刷資料がない実機状態では自動撮影は誤発火しなかった。
- 既定の `~/Library/Application Support/PaperBook` にある、現在の実装より新しい
  schema の database は安全側に拒否され、変更されなかった。

### Provisional 実装値

- Vision は `DetectDocumentSegmentationRequest` revision 1、analysis transport は
  長辺最大 640 px を使用する。
- profile は schema version `1`、
  `paperbook.live-capture.provisional.v2` を使用する。
- 当初の v1 に含まれた `minimumSharpness = 0.5` は、clear stable synthetic document の
  実測値 `0.376218` を拒否した。v2 では `minimumSharpness = 0.3` とし、clear fixture を
  ready とする一方、Gaussian-blurred fixture を capture-ready にしないことを
  analyzer test で確認した。
- 全 threshold と実行条件は
  [`automatic-capture-validation.md`](automatic-capture-validation.md) に記録する。
  これらを製品 threshold または AC-002 の合格基準として固定しない。

### 未完了の検証

- camera に印刷資料がなかったため、資料移動中の無撮影、安定後の実
  `AVCapturePhotoOutput` 一回、保存画像の可読性、同じ資料を保持した場合の
  無再撮影は未実施である。
- Milestone 3 は実装・自動検証済みだが、この実資料 manual gate が完了するまで
  実機自動撮影を検証済みとは扱わない。

### 関連 artifact

- 要求: [`spec.md`](spec.md)
- 設計: [`architecture.md`](architecture.md)
- task: [`implementation-plan.md`](implementation-plan.md)
- Milestone 1 validation: [`validation.md`](validation.md)
- Milestone 2 validation:
  [`camera-preview-validation.md`](camera-preview-validation.md)
- Milestone 3 validation:
  [`automatic-capture-validation.md`](automatic-capture-validation.md)

### ゲートと製品仕様への影響

- `spec.md` は変更せず、要求ゲートは未通過のままである。
- `architecture.md` の設計ゲートは未通過のままである。
- 実装・検証結果の記録は、対象資料、製品 threshold、ページ交換、連続撮影、
  full-resolution 処理、pause / stop semantics を確定しない。
- 製品上の非対象を追加していない。

## 2026-07-27 — CHG-005 Throughput-first 連続取り込み

### 変更概要

- 500 ページの資料を先に画像化できる状態を優先し、連続自動撮影、元写真と補正画像の
  durable 保存、撮影後 1000 ms の待機を Milestone 4 として実装する。
- 重複防止を直前ページとの連続比較として明確化する。`A, A, B` は二ページ、
  `A, B, A` は三ページとして扱う。
- 対応入力を内蔵カメラと iPhone Continuity Camera とし、一般の外付け
  Web カメラは対象外とする。
- sharpness metric と contract は保持するが、利用者判断を妨げていた
  `Improve focus` を自動撮影の blocking gate から外す。
- OCR と Markdown は最終要求に残し、今回の実装スライスでは後回しにする。

### 設計とゲートへの影響

- ページ交換は 1000 ms 待機だけでは確定せず、正規化した中央領域の輝度差分と
  知覚ハッシュが継続して変化した場合だけ rearm する。
- 補正画像は元写真と別の provisional JPEG artifact として確定する。最終の lossless
  形式、隠れ角補完、向き判定、品質閾値を確定しない。
- 現在のスライスは補正中に次ページ判定を待機するため、FR-009 と AC-007 の
  後工程非同期化への適合は主張しない。
- 要求ゲートと設計ゲートは未通過のままである。

### 関連 artifact

- 要求: [`spec.md`](spec.md) FR-001、FR-004 から FR-009
- 設計: [`architecture.md`](architecture.md) CameraService、ページ交換と重複防止、
  Throughput-first 連続取り込みスライス
- task: [`implementation-plan.md`](implementation-plan.md) Milestone 4
- validation: [`automatic-capture-validation.md`](automatic-capture-validation.md) と
  [`camera-preview-validation.md`](camera-preview-validation.md)
