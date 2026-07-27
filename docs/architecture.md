# PaperBook 技術アーキテクチャ

## 文書情報

- 状態: 草案（技術選定済み・実資料検証前）
- 言語: 日本語
- 対象: PaperBook の技術アーキテクチャ
- 要求の正本: [`spec.md`](spec.md)
- 対象環境: MacBook Air M4、macOS 26、Apple Silicon

## 位置づけ

この文書は、PaperBook の製品要求を満たすための技術選定、コンポーネント境界、
データ構造、処理経路、永続化、障害復旧、および検証方針を定義する。
製品要求そのものは `spec.md` を正本とし、この文書から変更しない。

`spec.md` の要求ゲートは未通過である。そのため、本書は確定済みの技術方針と、
現在の前提に基づく設計を記録するアーキテクチャ草案であり、製品要求の未決事項を
確定したものとして扱わない。未決事項によって処理方針が変わる箇所には、変更可能な
境界を設ける。

## アーキテクチャ上の前提

- 利用者は本人のみとし、現在の MacBook Air M4 で使用する。
- 対応環境は macOS 26 以降の Apple Silicon Mac とする。
- 撮影入力は MacBook の内蔵カメラと iPhone の Continuity Camera に限定する。
  一般の外付け Web カメラは対象外とする。
- 初期の品質評価対象は、日本語および英語の横書き印刷物とする。
- 初期処理は完全にローカルで実行し、同じ保存済み入力から追跡可能な結果を生成する。
- 曲面補正、縦書き、手書き、数式は初期品質ゲートに含めない。ただし、後から処理器を
  差し替えられる境界は維持する。
- 一つのアプリケーションプロセス内で動作するモジュラーモノリスとする。
- 一般配布、クラウド同期、複数利用者、macOS 26 未満への互換性は扱わない。

## アーキテクチャドライバー

| 要求上の関心 | 関連要求 | 設計判断 |
| --- | --- | --- |
| 内蔵カメラによる連続撮影 | FR-001、FR-002、FR-004、FR-009 | AVFoundation のプレビュー解析と静止画撮影を分離する |
| 隠れた角を含む資料領域推定 | FR-003、FR-006、NFR-005 | Vision の mask と四隅を起点に、四辺を自動外挿する |
| 元写真の不変性と確実な保存 | FR-005、NFR-001、AC-003 | 不変ファイル、commit journal、SQLite transaction を組み合わせる |
| OCR と構造の追跡 | FR-007、FR-008、NFR-002 | Vision 結果をアプリ所有の versioned JSON へ正規化する |
| 非同期処理と障害分離 | FR-009、FR-011、NFR-003、NFR-004 | 永続ジョブキューと有界ワーカーを撮影経路から分離する |
| 工程単位の再処理 | FR-010、NFR-002 | 不変成果物の DAG、run、job、attempt、採用世代を保存する |
| 異常終了からの復旧 | FR-011、NFR-001、NFR-006 | 起動時にファイル、DB、実行中 attempt を照合する |

## 技術選定

### 採用技術

| 領域 | 採用技術 | 判断理由 |
| --- | --- | --- |
| 言語 | Swift 6.2 | Apple framework を直接利用でき、strict concurrency で所有権を明確にできる |
| UI | SwiftUI | macOS 26 専用 UI を最小の境界で構築できる |
| カメラプレビュー | AppKit、`AVCaptureVideoPreviewLayer` | カメラの低遅延プレビューを追加コピーなしで表示できる |
| 撮影 | AVFoundation | 内蔵カメラ、preview frame、静止画、権限を一つの経路で扱える |
| 文書検出 | Apple Vision | 文書の四隅と segmentation mask をオンデバイスで取得できる |
| 輪郭補完 | Vision、純 Swift、Accelerate | mask の輪郭から四辺を決定的に推定できる |
| 画像補正 | Core Image | `CIPerspectiveCorrection` と GPU-backed `CIContext` を利用できる |
| OCR | Apple Vision | macOS 26 の `RecognizeDocumentsRequest` が文書構造と日本語を扱える |
| Markdown | 純 Swift renderer | 入力 OCR と生成規則を固定し、出力を追跡できる |
| DB | SQLite、GRDB 7.11.1 | transaction、migration、WAL、明示的な状態遷移を Swift から制御できる |
| ハッシュ | CryptoKit SHA-256 | 成果物の同一性を標準 framework だけで検証できる |
| 並行処理 | Swift Concurrency | actor と task により、状態所有者と重い処理を分離できる |
| テスト | Swift Testing、XCTest、XCUITest | 純粋ロジック、framework 統合、UI を段階別に検証できる |

主要 API の根拠は、Apple の
[`AVCapturePhotoOutput`](https://developer.apple.com/documentation/avfoundation/avcapturephotooutput)、
[`DetectDocumentSegmentationRequest`](https://developer.apple.com/documentation/vision/detectdocumentsegmentationrequest)、
[`DetectContoursRequest`](https://developer.apple.com/documentation/vision/detectcontoursrequest)、
[`RecognizeDocumentsRequest`](https://developer.apple.com/documentation/vision/recognizedocumentsrequest)、
[`CIPerspectiveCorrection`](https://developer.apple.com/documentation/coreimage/ciperspectivecorrection)
を参照する。

GRDB は
[`7.11.1`](https://github.com/groue/GRDB.swift/tree/v7.11.1)
を Swift Package Manager で導入し、`Package.resolved` で解決結果を固定する。

### 初期採用しない技術

| 候補 | 初期採用しない理由 | 導入を再検討する条件 |
| --- | --- | --- |
| Rust | Apple framework との FFI と二つの非同期実行系が増える | Swift で満たせない安全性または性能上の根拠が得られた場合 |
| Tauri | WebView、IPC、ネイティブカメラ bridge が追加される | macOS 以外への展開が要求として確定した場合 |
| Python | runtime、sidecar、モデル配布、IPC が必要になる | 必須の OCR または学習済みモデルが Python にしか存在しない場合 |
| OpenCV | 必要なのは限定的な輪郭処理であり、Objective-C++ bridge と配布負担が大きい | 純 Swift の隠れ角補完が実資料ゲートを通過しない場合 |
| SwiftData | 永続ジョブの claim、CAS、障害注入、SQL 制約を明示しにくい | 状態機械が不要な単純 UI データだけを別途保存する場合 |
| Core Data | object graph 管理が中心で、成果物 DAG と永続ジョブには抽象度が合わない | OS 間同期など Core Data 固有機能が要求された場合 |
| LLM、VLM | 出力の非決定性、幻覚、モデル差分が正本の生成経路に入る | 補助結果を別世代として扱う要求が確定した場合 |
| クラウド API | ローカル処理だけで初期目的を満たし、通信失敗と費用が追加される | ローカル処理では達成できない品質目標が確定した場合 |
| XPC | sandbox、IPC、署名、ファイル受け渡しが複雑になる | processor の crash、hang、メモリ未回収が実測された場合 |

## システム構成

```mermaid
flowchart LR
  User["利用者"]

  subgraph App["PaperBook（単一プロセス）"]
    UI["Presentation<br/>SwiftUI + AppKit Preview"]
    Core["ApplicationCore<br/>actor"]
    Camera["CameraService<br/>AVFoundation"]
    Live["LiveCaptureAnalyzer<br/>Vision + Accelerate"]
    Scheduler["PipelineScheduler<br/>actor"]
    Processors["Stage Processors"]
    Store["ArtifactStore<br/>actor"]
    Repository["Repository<br/>GRDB"]
  end

  CameraDevice["MacBook 内蔵カメラ<br/>iPhone Continuity Camera"]
  Files["Application Support<br/>Immutable Artifacts"]
  SQLite["Library.sqlite"]

  User --> UI
  UI --> Core
  Core --> Camera
  CameraDevice --> Camera
  Camera --> UI
  Camera --> Live
  Live --> Core
  Core --> Store
  Core --> Scheduler
  Scheduler --> Processors
  Processors --> Store
  Store --> Files
  Core --> Repository
  Scheduler --> Repository
  Store --> Repository
  Repository --> SQLite
  Repository --> UI
```

### コンポーネント責務

#### Presentation

- SwiftUI でセッション、撮影状態、ページ一覧、工程状態、成果物を表示する。
- `AVCaptureVideoPreviewLayer` を保持する AppKit view だけを
  `NSViewRepresentable` で SwiftUI に接続する。
- 永続状態は GRDB の observation から読み取り、DB commit 前の処理を完了として
  表示しない。
- 手動撮影、再処理、採用成果物の切替、手動四隅補正を application command として
  `ApplicationCore` へ渡す。

#### ApplicationCore

- セッション状態、撮影許可、撮影順、全体停止条件を所有する actor とする。
- Camera、ArtifactStore、PipelineScheduler の結果を直列化し、UI へ状態を公開する。
- Vision や AVFoundation の具体型を domain model へ持ち込まない。
- DB または成果物ストアが利用不能な場合のみ、撮影と後工程を全体停止する。

#### CameraService

- `AVCaptureSession`、input、video output、photo output を一つの専用実行文脈で所有する。
- 接続中かつ停止状態でない内蔵カメラと Continuity Camera だけを列挙し、一般の
  外付け Web カメラを候補に含めない。
- iPhone が `.external` として列挙される場合も `isContinuityCamera` で判別する。
- 利用者の明示選択、利用可能な `userPreferredCamera`、内蔵カメラの順に選択し、
  stable device ID で選択を追跡する。
- `AVCaptureVideoDataOutput` から最新の preview frame を LiveCaptureAnalyzer へ渡す。
- `AVCapturePhotoOutput` から符号化済みの元写真 bytes と撮影 metadata を返す。
- preview の frame callback では保存、OCR、DB 書込みを実行しない。
- preview-only milestone では session と選択した対応 camera input だけを構成する。
  video output、photo output、解析、撮影 command は無効にする。
- 一ページ限定の自動撮影 milestone では、対応する application state と元写真の
  durable commit 経路が利用可能になった後だけ video output、photo output、解析、
  一回の撮影 command を有効化する。永続 job はこの milestone の前提にしない。

#### LiveCaptureAnalyzer

- 最新の preview frame だけを縮小して間引き解析する。
- 文書領域、四隅の時系列安定性、鮮鋭度、輝度、占有率を評価する。
- 直前ページとの変化を継続評価し、新ページへの切り替わりを判定する。
- 結果は一時状態であり、成果物として保存しない。

#### PipelineScheduler

- SQLite に保存された実行可能な job を claim する。
- 初期構成では重い後工程を同時に一件だけ実行する。
- processor の実行中に actor を占有せず、`jobId` と `attemptId` を付けて結果を
  回収する。
- 撮影保存経路とは独立して動作し、OCR 失敗などでカメラを停止しない。

#### Stage Processors

- DB、UI、セッション状態を知らない stateless な処理器とする。
- 読み取り専用の入力成果物と versioned parameter を受け取り、staging 出力、
  metadata、品質指標、成否だけを返す。
- framework 固有型は concrete processor の内部だけで使用する。

#### ArtifactStore

- staging 書込み、SHA-256、同期、非上書き publish、commit journal を一元化する。
- 元写真と派生成果物に同一の確定プロトコルを適用する。
- 成果物の完成を DB transaction より先に UI へ通知しない。

#### Repository

- 一つの GRDB `DatabasePool` を所有する。
- schema migration、transaction、状態 CAS、query、observation を提供する。
- processor に database handle を渡さない。

## 並行処理モデル

- UI model は `MainActor` 上で動作する。
- CameraService は AVFoundation object を専用の直列実行文脈で所有する。
- ApplicationCore、ArtifactStore、PipelineScheduler はそれぞれ actor とする。
- 画像解析や OCR は actor から入力値を取り出した後、actor の外で実行する。
- job 完了時は `state = running` かつ `activeAttemptId` が一致する場合だけ結果を
  commit する。遅延した古い attempt の結果は破棄する。
- preview 解析は backpressure を蓄積せず、処理中に到着した古い frame を捨てる。
- 待機 job は SQLite にだけ保持し、ページ数に比例して画像をメモリに保持しない。
- 後工程の最大同時実行数は初期値を一件とする。撮影と元写真保存はこの制限の外で
  優先して実行する。

## 撮影

### Preview-only lifecycle

元写真の durable commit 基盤と camera 映像を先に接続し、資料認識や撮影状態を
仮実装しないため、preview-only lifecycle を製品の撮影状態機械と分離する。

```mermaid
stateDiagram-v2
  [*] --> stopped
  stopped --> waitingForPermission: preview start
  stopped --> starting: authorized start
  waitingForPermission --> starting: access granted
  waitingForPermission --> unavailable: denied or restricted
  starting --> running: session started
  starting --> unavailable: device or configuration failure
  running --> paused: pause
  paused --> starting: resume
  running --> interrupted: system interruption
  interrupted --> starting: retry or interruption ended
  running --> stopped: stop
  paused --> stopped: stop
  unavailable --> waitingForPermission: retry
  unavailable --> starting: authorized retry
```

- `waitingForPermission`、`starting`、`running`、`paused`、`stopped`、
  `interrupted`、`unavailable` を transient domain state として UI へ公開する。
- `unavailable` は permission denied、permission restricted、supported device missing、
  configuration failure、runtime error を stable reason で区別する。
- 映像 signal は inactive、frame 待ち、blank frame、受信中を区別し、session が
  running であることだけを live 映像の証拠として表示しない。
- `running` は `AVCaptureSession` の running 状態を確認した後だけ公開する。
- library reconciliation が未完了または recovery-required の場合は start を許可しない。
- preview-only milestone の pause / resume / stop は camera resource の lifecycle であり、
  FR-001 が要求する永続的な取込 session 状態の実装ではない。
- permission prompt の自動表示、preview aspect、mirroring、最終 layout は製品仕様として
  固定せず、今回の実装値を change-control 対象として記録する。
- camera 使用理由は SwiftPM linker 設定で executable の `__TEXT,__info_plist` へ埋め込み、
  SwiftPM 以外の project 定義を追加しない。
- Continuity Camera を明示的な撮影入力として扱うため、
  `NSCameraUseContinuityCameraDeviceType` も同じ embedded Info.plist へ含める。
- preview milestone の local executable は App Sandbox と Hardened Runtime を
  有効化しない。将来いずれかを有効化する場合は、distribution packaging と signing の
  設計で `com.apple.security.device.camera` entitlement を明示的に付与する。

### 一ページ限定の自動認識と自動撮影

#### 位置づけ

Milestone 3 は、preview-only lifecycle から製品の撮影状態機械へ進む最初の
bounded vertical slice である。実 camera frame、実 Vision、実 `AVCapturePhotoOutput`、
実 `OriginalArtifactStore` を接続するが、一つの active `CaptureSession` につき
一ページだけを扱う。

この milestone では、preview 解析で資料候補を得ることを「自動認識」と呼ぶ。
preview の候補は撮影判断に使用する transient state であり、永続する
`DocumentDetection` 成果物ではない。元写真確定後の full-resolution detection と
永続 job pipeline は有効化しない。

#### 起動条件

- library migration、integrity check、file reconciliation が成功し、
  `OriginalArtifactStore` が利用可能であること。
- 選択した対応 camera の preview state が `running` であること。
- 一ページ限定 flow 用の active `CaptureSession` が一件存在すること。
- `LiveCaptureStateMachine` が最新の analysis sample、一件の capture request、
  photo result、元写真 commit result を直列化できること。

この milestone では新しく作成した session の `captureSequence = 0` を
`captureRequested` への遷移時に application state で予約する。既存の v1
`PendingFileCommit` が、photo bytes 受領後に同じ session と sequence の一意性を
永続的に検査する。複数ページで欠番を扱う一般化した allocator は別設計とする。

#### Transient contract

CameraService と concrete analyzer の間では AVFoundation、Core Video、Vision の型を
使用できるが、application と domain state へは持ち込まない。domain contract は
`NormalizedPoint`、`NormalizedQuadrilateral`、`LiveCaptureMetrics`、
`LiveCaptureObservation`、`LiveCaptureAdjustmentReason`、
`LiveCaptureAnalysisResult`、`LiveCaptureAnalysisSample` で構成する。
`LiveCaptureAnalysisResult.adjusting` は `Set<LiveCaptureAdjustmentReason>` を持つ。

concrete analyzer は Vision の候補を正規化座標と `LiveCaptureMetrics` へ変換し、
候補なし、調整が必要、条件を満たす候補を `LiveCaptureAnalysisResult` で区別する。
`LiveCaptureAnalysisSample` は解析結果と観測時点を workflow へ渡す。
`LiveCaptureWorkflowState`、`LiveCaptureEvent`、
`LiveCaptureCommand`、`LiveCaptureStateMachine` は、frame の到着、
安定判定、photo request、photo result、元写真 commit result を決定的に直列化する。
現在 state が受理しない遅延 event または重複 callback は破棄する。

photo result は撮影日時、JPEG または HEIC の file type、
`fileDataRepresentation()` の bytes、framework 型を除いた撮影 metadata を持つ。
CameraService は一件の active request と callback を対応付け、完了済み request の
重複 callback を application state へ渡さない。

#### Provisional threshold

preview の threshold、解析間隔、安定継続時間は milestone 固有の
`LiveCaptureProcessingParameters` として constructor または protocol 境界から注入する。
この domain contract は次を持つ。

- `schemaVersion`
- `profileID`
- `analysisIntervalMilliseconds`
- `minimumDocumentAreaRatio`
- `minimumSharpness`
- `minimumMeanLuminance`
- `maximumMeanLuminance`
- `maximumClippedHighlightRatio`
- `maximumCrushedShadowRatio`
- `maximumCornerMotion`
- `maximumAreaChangeRatio`
- `minimumIntersectionOverUnion`
- `minimumConsecutiveQualifyingSamples`
- `minimumStableDurationMilliseconds`

composition root は `LiveCaptureProcessingParameters.provisional()` が返す profile を
明示的に注入する。concrete analyzer と workflow state machine は hidden global state から
threshold を取得しない。

具体的な数値は architecture や要求へ固定せず、test と実機 validation で使用した
`schemaVersion`、`profileID`、全 field 値を validation artifact に記録する。
canonical hash を実装する場合は併記できるが、domain contract の必須 field にはしない。
この parameter set は技術検証用の
provisional value であり、AC-002 または製品品質への合格値ではない。

#### 一ページの処理経路

1. `AVCaptureVideoDataOutput` は late frame を破棄し、未処理の最新 frame を一件だけ
   concrete analyzer へ渡す。
2. analyzer は縮小画像へ実 `DetectDocumentSegmentationRequest` を実行し、資料候補と
   品質指標を `LiveCaptureAnalysisResult` として返す。
3. `LiveCaptureStateMachine` は現在 state が受理できる sample だけを採用し、
   `searching`、`adjusting`、`stabilizing` を遷移させる。
4. すべての注入 threshold と photo output readiness を満たす状態が、設定された
   連続合格 sample 数と安定継続時間の両方に達したら、`captureSequence = 0` を予約し、
   `captureRequested` へ遷移する。
5. 同じ bounded flow では `AVCapturePhotoOutput` へ一回だけ撮影を要求する。
   後続 frame または重複 callback は追加要求を発生させない。
6. CameraService は encoded bytes と宣言 file type が JPEG または HEIC として
   一致することを検査する。bytes は再 encode しない。
7. 有効な photo result を受領したら `savingOriginal` へ遷移し、
   `OriginalArtifactStore.commitOriginal` を呼び出す。
8. final file、Page、Artifact の durable commit が完了した後だけ
   `waitingForChange` へ遷移し、撮影完了を UI へ通知する。
9. `waitingForChange` は milestone の終端とし、frame が継続しても自動撮影を
   rearm しない。

photo 取得失敗は Page または Artifact を作らず、同じ flow で追加の自動要求を
発行しない。元写真保存失敗は `storagePaused` とし、撮影完了を通知せず、
新しい自動撮影を許可しない。retry と recovery の最終操作は別設計とする。

#### Milestone の非対象

- `waitingForChange` からの page-change rearm と同一ページの比較
- 複数ページの連続撮影と一般化した capture sequence allocator
- product threshold、対象資料群、認識率、撮影確定時間の acceptance
- full-resolution document detection、segmentation mask、boundary completion
- `PipelineRun`、`Job`、`JobAttempt`、scheduler と post-capture job enqueue
- `captureRequested` または `savingOriginal` 中の pause、stop、interruption の
  最終 semantics
- 手動撮影、意図的な同一ページ再撮影、自動失敗後の retry UX

### Throughput-first 連続取り込みスライス

500 ページ規模の資料を先に画像化できる状態を優先し、Milestone 3 の後続として次を
一つの縦断経路に接続する。この実装順序は、OCR と Markdown を最終要求から削除せず、
今回のスライスでは後回しにする変更である。

- 元写真の durable commit 成功後、ページ番号と保存状態を UI へ表示する。
- 静止画取得成功から 1000 ms は次ページ判定を開始しない。待機後も時間だけでは
  rearm せず、正規化した中央領域の輝度差分と知覚ハッシュの継続変化を要求する。
- 重複防止は直前に確定したページとの連続比較とする。`A, A, B` は `A, B` の二ページ、
  `A, B, A` は三ページとして保存できる。
- 新ページを確定するたびに単調増加する `captureSequence` を割り当てる。
- 元写真を変更せず、full-resolution 入力の EXIF orientation を正規化して
  `CIPerspectiveCorrection` を適用し、補正画像を別の durable artifact として保存する。
- 現在の補正スライスは JPEG を provisional な派生成果物として保存する。最終設計の
  lossless PNG、隠れ角補完、向き判定、品質基準を確定したものではない。
- 補正失敗時も確定済み元写真を保持し、失敗状態を UI へ表示する。
- UI は選択中のカメラ、接続・映像 signal、撮影、保存、補正、1000 ms 待機、
  ページ交換待ちを区別する。

現在のスライスは補正処理中に次ページ判定を待機する。FR-009 と AC-007 が要求する
後工程と撮影の独立実行、backpressure、500 ページの実資料 endurance は未検証であり、
このスライスの成立だけで適合を主張しない。

### カメラ入力

対応入力は内蔵カメラと Continuity Camera である。UI は利用可能な対応入力を明示し、
選択中の device を表示する。切替中は解析を停止し、新しい device の frame だけを
受理する。一般の外付け Web カメラは列挙対象にしない。

現在の MacBook Air M4 で AVFoundation が公開する内蔵カメラ形式は、最大で
`1760x1328`、`1328x1760`、`1552x1552`、または `1920x1080` である。
最大画素数は約 2.35 MP であり、小さい文字、暗所、透視補正後の実効解像度が
主要な成立リスクになる。

このカメラは、AVFoundation 上で autofocus、continuous autofocus、auto exposure、
continuous auto exposure、auto white balance、continuous auto white balance の
制御モードを公開していない。そのため、自動撮影はカメラの調整中 flag ではなく、
取得画像そのものの品質から判定する。

### preview 解析

1. `AVCaptureVideoDataOutput` は最新 frame を受け取り、古い frame を蓄積しない。
2. frame を解析用解像度へ縮小する。
3. `DetectDocumentSegmentationRequest` で資料候補と四隅を取得する。
4. Accelerate で Laplacian 分散、輝度 histogram、白飛び、黒つぶれを計算する。
5. 連続 frame 間の四隅移動量、面積変化、IoU を計算する。
6. 文書領域、安定性、輝度、領域占有率、photo output readiness がすべて基準を
   満たした状態が継続した場合に自動撮影する。

鮮鋭度 metric と versioned contract は観測・互換性のため保持するが、現在の
throughput-first スライスでは `Improve focus` を blocking gate に使用しない。
鮮鋭度の製品品質基準は要求ゲートで未決のままとする。

閾値、解析間隔、継続時間は `LiveCaptureProcessingParameters` として version 管理し、
実資料 fixture から決定する。architecture 内へ未検証の数値を固定しない。

### ページ交換と重複防止

撮影完了後は時間だけの cooldown を使用しない。

1. preview の資料領域を低解像度の正規化画像へ補正する。
2. 直前に確定したページへ homographic registration を行う。
3. 外周の指やクリップの変化に影響されにくい中央領域を比較する。
4. 正規化輝度差分と知覚ハッシュの Hamming distance を計算する。
5. 内容変化が継続し、その後に新しい候補が安定した場合だけ次ページとして許可する。

同じページの揺れ、一時的な遮蔽、指の出入りは、新ページとして扱わない。
知覚的に似たページの誤判定を避けるため、Vision feature print は補助指標に限定し、
主判定にはしない。

手動シャッターは安定性と重複防止を明示的に上書きし、同じ資料の意図的な再撮影を
可能にする。ただし、元写真の確定プロトコルと保存容量確認は上書きしない。

### 撮影状態機械

```mermaid
stateDiagram-v2
  [*] --> stopped
  stopped --> starting: セッション開始
  starting --> searching: カメラ利用可能
  starting --> cameraUnavailable: 権限またはデバイス失敗

  searching --> adjusting: 資料候補を検出
  adjusting --> searching: 資料候補を喪失
  adjusting --> stabilizing: 品質基準を満たす
  stabilizing --> adjusting: 不安定化
  stabilizing --> captureRequested: 安定状態が継続
  searching --> captureRequested: 手動撮影
  adjusting --> captureRequested: 手動撮影

  captureRequested --> savingOriginal: 静止画取得
  captureRequested --> adjusting: 撮影失敗
  savingOriginal --> waitingForChange: durable commit 完了
  savingOriginal --> storagePaused: 保存失敗

  waitingForChange --> stabilizing: 内容変化後に再安定
  waitingForChange --> captureRequested: 意図的な手動再撮影

  searching --> paused: 一時停止
  adjusting --> paused: 一時停止
  stabilizing --> paused: 一時停止
  waitingForChange --> paused: 一時停止
  paused --> searching: 再開

  storagePaused --> searching: 保存先復旧
  cameraUnavailable --> starting: 再試行
  searching --> stopped: セッション終了
  paused --> stopped: セッション終了
```

この図は複数ページを含む最終状態機械を示す。Milestone 3 は
`searching` から `waitingForChange` までの一回の成功経路だけを有効にし、
`waitingForChange` から `stabilizing` へ rearm しない。photo 取得失敗後の
`adjusting` も追加の自動要求を許可しない。`captureRequested` または
`savingOriginal` 中の pause、stop、interruption は最終 semantics が未決であるため、
本 milestone の製品挙動として確定しない。

撮影状態は一時状態であり、撮影確定済みページの正本にはしない。
`captureSequence` は撮影要求時点で予約し、元写真確定時に Page へ保存する。
保存に失敗した予約番号は欠番を許容し、成功済みページの相対順を変更しない。

## 資料領域の認識と画像補正

### 工程分離

preview に使用した資料領域は撮影判断の参考に限定し、派生成果物の正本にはしない。
元写真の確定後、全解像度画像に対して資料領域認識を再実行する。

資料領域の処理を次の独立工程に分ける。

1. document detection
2. boundary completion
3. orientation selection
4. perspective correction

これにより、Vision の検出結果、隠れ角補完、手動修正、画像補正を個別に再処理できる。

### document detection

`DetectDocumentSegmentationRequest` から次を取得する。

- Vision が返した四隅
- bounding region
- global segmentation mask
- Vision confidence
- request revision

結果は `DocumentDetection` JSON と grayscale PNG mask に保存する。
Vision confidence は記録するが、自動採用の単独条件にはしない。

### 隠れた角の自動補完

Vision が返す四隅は、隠れた輪郭に沿って内側へ縮む場合がある。したがって、mask と
観測可能な直線部分から、資料全体の四辺を次の手順で推定する。

1. segmentation mask を `DetectContoursRequest` へ入力し、正規化輪郭点を得る。
2. Vision の四辺を初期方向として、輪郭点を上下左右の辺候補へ分類する。
3. corner 周辺と辺方向に一致しない点を外れ値候補とする。
4. 元写真の gradient 強度と mask confidence を点の重みとして使用する。
5. 入力成果物 hash から導出した seed を使う決定的 RANSAC で各辺の支持点を選ぶ。
6. 支持点を weighted total least squares で再 fitting する。
7. 隣接する四本の直線の交点から補完済み四隅を求める。
8. 候補を幾何品質指標で評価する。

OpenCV はこの工程へ導入しない。必要な処理は輪郭取得、直線 fitting、交点計算に
限定され、Vision、純 Swift、Accelerate で実装可能だからである。

### 幾何品質

`DocumentGeometry` は、補完済み四隅とともに少なくとも次の品質指標を保持する。

- 各辺の支持点数と支持長
- 各辺の residual
- 観測辺に対する外挿率
- Vision 四隅からの移動量
- mask の包含率
- mask 外領域の追加率
- 四角形の凸性
- 四隅が画像範囲内にあるか
- 面積と縦横比の妥当性
- 時系列の preview 候補との整合性

一つでも必須条件を満たさない場合、補完済み geometry は成果物として保持するが、
状態を `needsReview` とし、自動採用と下流工程を停止する。

手動補正では、利用者が四隅を編集した結果を新しい `DocumentGeometry` として保存する。
Vision の元結果や以前の自動補完結果を上書きしない。手動 geometry は
`processorId = manual-boundary-editor` を持ち、使用した元写真と直前 geometry を
入力として追跡する。

### 向きと透視補正

- 元写真の EXIF orientation を最初に正規化する。
- 補完済み四隅へ `CIPerspectiveCorrection` を適用する。
- 横書き資料の向きは、縮小画像を `0`、`90`、`180`、`270` 度で
  `RecognizeTextRequest` に入力し、行数、文字数、行 confidence の合成 score で選ぶ。
- 向きが確定できない場合は `needsReview` とする。
- 選択角度、四隅、Core Image filter、色空間、encoder 設定を処理条件へ保存する。
- 一つの GPU-backed `CIContext` を再利用する。
- 補正済み画像は 8-bit sRGB の lossless PNG として保存する。

平面資料の透視補正は homography で扱えるが、湾曲した本や見開きの曲面補正は
同じ工程では扱わない。将来の `ImageCorrector` 実装として mesh dewarp を追加する。

## OCR と Markdown

### OCR

macOS 26 の `RecognizeDocumentsRequest.revision1` を明示して使用する。

- `recognitionLanguages` は日本語、英語の順に固定する。
- 既知の対象言語を使用するため、自動言語判定は初期設定で無効にする。
- language correction を有効にする。
- 候補数は三件を保存できる設定とする。
- title、paragraph、list、table、line、bounding region を取得する。

Vision の `DocumentObservation` は engine 固有の表現であり、そのままアプリの
永続形式にしない。`OCRProvider` がアプリ所有の `OCRDocument` schema へ正規化する。

日本語などでは単語単位の観測を前提にせず、少なくとも行と領域の単位で次を保持する。

- stable node ID
- node kind
- transcript
- text candidate と confidence
- normalized polygon
- pixel coordinate
- parent node ID
- child node ID
- reading order
- source corrected image ID

Vision の出力は request revision を固定しても OS build や実行環境によって変化し得る。
bit-identical な再生成を保証する代わりに、入力 hash、request revision、設定、
OS build、app build、生成済み OCR JSON を不変世代として保持する。

### Markdown

`MarkdownRenderer` は `OCRDocument` だけを入力とし、次を決定的に変換する。

- title
- paragraph
- unordered list
- ordered list
- table
- 構造化されなかった残りの行

Markdown 本体へ追跡用の非表示 metadata を埋め込まない。別の
`MarkdownSourceMap` JSON に、Markdown の UTF-8 byte range と入力 OCR node ID の
対応を保存する。

Markdown の構造化範囲、図、数式、脚注、判読不能箇所、低 confidence 箇所の具体的な
表現規則は、`spec.md` の未決事項である。renderer は `rendererVersion` を持ち、
規則確定後に旧出力を残したまま再生成できるようにする。

## 成果物

### 成果物 DAG

```text
original
  └─ document detection + segmentation mask
       └─ completed geometry
            └─ corrected image
                 └─ normalized OCR JSON
                      ├─ Markdown
                      └─ Markdown source map
```

一つの成果物が複数入力を使用できるよう、親子関係は単一の `parentId` ではなく
`ArtifactInput` で表す。

### 形式

| 種類 | 形式 | 方針 |
| --- | --- | --- |
| 元写真 | AVFoundation が返した HEIC または JPEG | `fileDataRepresentation()` の bytes を再 encode しない |
| document detection | canonical JSON | Vision 四隅、request 情報、品質情報を保存する |
| segmentation mask | grayscale PNG | boundary completion を再実行できるよう保存する |
| document geometry | canonical JSON | 元四隅、補完四隅、品質指標、向きを保存する |
| 補正済み画像 | 8-bit sRGB PNG | OCR 入力と外部利用の lossless 成果物とする |
| OCR | canonical JSON | app-owned versioned schema とする |
| Markdown | UTF-8、LF | renderer の決定的出力とする |
| Markdown source map | canonical JSON | Markdown byte range と OCR node を対応付ける |

canonical JSON は UTF-8、sorted keys、有限数値、明示した schema version を使用する。
浮動小数点値は encoder と精度規則を固定する。

### ディレクトリ

```text
Application Support/PaperBook/
├── Library.sqlite
├── Artifacts/
│   ├── Originals/
│   ├── Detection/
│   ├── Masks/
│   ├── Geometry/
│   ├── Corrected/
│   ├── OCR/
│   └── Markdown/
├── Staging/
└── Recovery/
```

- 成果物ファイル名は artifact UUID と拡張子から構成する。
- 成果物を内容 hash の共通 blob として deduplicate しない。
- 各 artifact row に SHA-256、byte 数、UTType、相対 path を保存する。
- 公開済み成果物を同じ path へ上書きしない。
- DB で参照されないファイルは自動削除せず、起動時に `Recovery` へ隔離する。
- 利用者による削除単位が仕様で確定するまで、暗黙の retention cleanup を導入しない。

## 永続モデル

| モデル | 役割 | 主な不変条件 |
| --- | --- | --- |
| `Session` | 一連の取り込み | 開始、一時停止、終了を区別する |
| `Page` | 一回の撮影確定 | Session 内の `captureSequence` は一意で変更しない |
| `Artifact` | 不変成果物 | UUID、kind、hash、path、producer を持つ |
| `ArtifactInput` | 成果物 DAG の辺 | output、input、role の組み合わせを一意にする |
| `ArtifactSelection` | 現在採用中の成果物 | Page と kind ごとに高々一つを指す |
| `PipelineRun` | 初期処理または明示的再処理 | 使用条件と起点成果物を固定する |
| `Job` | 一工程の論理実行 | retry しても同じ論理 job を使用する |
| `JobAttempt` | Job の一回の試行 | 開始、終了、成否、error を履歴として残す |
| `PendingFileCommit` | DB と filesystem の commit journal | commit group、staging、final、hash、operation を照合できる |

### 採用世代

- 初回 pipeline の正常な成果物は自動採用する。
- `needsReview` の成果物は自動採用しない。
- 明示的な再処理結果は旧成果物を置き換えず、利用者が採用するまで候補として保持する。
- 上流成果物の採用を変更した場合、その成果物を祖先に持たない下流の採用結果を
  `stale` として表示する。
- `stale` は削除を意味しない。新しい上流成果物から下流工程を再処理できる。

### retry と reprocess

- retry は、同じ入力、同じ処理条件、同じ `Job` に対する新しい `JobAttempt` とする。
- retry 成功時に論理成果物を重複させないよう、
  `(producerJobId, outputRole)` を一意にする。
- reprocess は、新しい入力選択または新しい処理条件を持つ `PipelineRun` とする。
- reprocess は新しい `Job` と新しい artifact generation を生成する。
- 古い attempt から遅れて届いた結果は、active attempt の CAS に失敗させて採用しない。

## ジョブ状態

```mermaid
stateDiagram-v2
  [*] --> queued
  queued --> running: claim
  running --> completed: artifact commit
  running --> needsReview: 低品質結果を保持
  running --> failed: 処理失敗
  running --> queued: 起動復旧
  failed --> queued: retry
  needsReview --> [*]
  completed --> [*]
```

- `queued` は実行可能な待機状態である。
- `running` は active attempt が一つだけ存在する。
- `completed` は必要な成果物と metadata の durable commit が完了している。
- `needsReview` は低品質成果物を保持するが、下流を自動実行しない。
- `failed` は error code、message、復旧操作を保持する。
- 起動復旧では、前回の active attempt を `interrupted` として閉じ、入力が健全な
  `Job` だけを `queued` へ戻す。
- `needsReview` はその `Job` の終端状態である。条件変更や手動四隅補正は、
  元の結果を残して新しい `PipelineRun` と `Job` を作る。既存成果物をそのまま
  採用する操作は `ArtifactSelection` だけを変更する。

一つの job の失敗は同じ pipeline の必要な下流だけを停止し、他ページの job は
継続する。DB、Application Support、元写真保存経路の障害だけを全体停止条件とする。

## SQLite

一つの GRDB `DatabasePool` をアプリケーションだけが所有する。

設定を次で固定する。

- `journal_mode=WAL`
- `synchronous=FULL`
- `foreign_keys=ON`
- `busy_timeout=5000`
- GRDB `DatabaseMigrator`
- 起動時の `quick_check`
- 起動時の `foreign_key_check`

WAL と `synchronous=FULL` の耐久性は、SQLite の
[`WAL`](https://www.sqlite.org/wal.html) と
[`synchronous`](https://www.sqlite.org/pragma.html#pragma_synchronous)
の定義に従う。

- transaction は短く保ち、Vision や file I/O を transaction 内で実行しない。
- UI read と scheduler write は `DatabasePool` で調停する。
- DB はローカル Application Support に置き、同期フォルダーやネットワーク filesystem
  へ直接置かない。
- `fullfsync=ON` は初期設定にしない。電源断直前の最終 transaction まで保証する要求が
  追加された場合に、性能を実測して再検討する。

## 成果物の原子的確定

filesystem と SQLite を一つの ACID transaction にできないため、
`PendingFileCommit` を使って復旧可能な二段階確定を行う。

### 確定手順

1. commit group ID、各 artifact UUID、final path、output role、処理条件を予約する。
   元写真の場合は `captureSequence` も予約する。
2. SQLite transaction で、同じ commit group に属する各 `PendingFileCommit` を保存する。
3. 各出力を final path と同じ volume の `Staging` へ書きながら SHA-256 を計算する。
4. 各 staging file に `FileHandle.synchronize()` を実行し、close する。
5. 各 staging file の byte 数と SHA-256 を再検証する。
6. 既存 file を置き換えず、各 UUID の final path へ atomic rename する。
7. SQLite transaction で commit group の全 `Artifact`、`ArtifactInput`、Page または
   Job の状態を確定し、同 group の `PendingFileCommit` を削除する。
8. DB commit 成功後にだけ、UI と scheduler へ完成を通知する。

document detection と segmentation mask、Markdown と source map のように一工程が
複数の必須出力を生成する場合も、一つの commit group として確定する。必要な
`outputRole` がすべて揃うまで Job を `completed` にしない。

この順序では、完成 file がない状態を DB が `completed` として参照しない。
final rename と DB commit の間で異常終了した場合は、pending row と final file を
起動時に照合して確定を再開する。

元写真も同じ手順を使い、手順 7 の commit 後にだけ「撮影完了」と通知する。
保存に失敗した場合は Page を撮影完了として扱わず、次の自動撮影を許可しない。

## 起動時復旧

```mermaid
flowchart TD
  Start["アプリケーション起動"]
  Migrate["Schema migration"]
  CheckDB["quick_check + foreign_key_check"]
  Reconcile["PendingFileCommit を照合"]
  Scan["Artifacts / Staging / Recovery を照合"]
  Verify["参照成果物の存在・byte数・hashを検証"]
  Preview["Preview-only CameraService"]
  OnePage["Milestone 3<br/>一ページ capture を有効化"]
  Interrupt["running attempt を interrupted にする"]
  Requeue["安全な job を queued に戻す"]
  Scheduler["PipelineScheduler 開始"]
  Capture["連続 capture と post-capture pipeline を有効化"]
  Recovery["復旧要求を表示"]

  Start --> Migrate
  Migrate --> CheckDB
  CheckDB --> Reconcile
  Reconcile --> Scan
  Scan --> Verify
  Verify --> Preview
  Preview --> OnePage
  Verify --> Interrupt
  Interrupt --> Requeue
  Requeue --> Scheduler
  Scheduler --> Capture

  CheckDB -->|DB 不整合| Recovery
  Reconcile -->|file 不整合| Recovery
  Verify -->|hash 不一致| Recovery
```

復旧規則を次で固定する。

- staging または final file が記録済み hash と一致する場合、commit を再開する。
- 不完全 file を完成成果物として扱わない。
- DB に存在しない元写真候補を暗黙に削除せず、`Recovery` へ隔離する。
- hash 不一致の参照成果物を `needsReview` とし、下流処理を停止する。
- 前回 `running` だった attempt は `interrupted` として閉じる。
- 入力成果物が健全な job だけを `queued` へ戻す。
- integrity と file reconciliation が成功した後、preview-only CameraService を
  利用可能にする。
- Milestone 3 では、integrity と file reconciliation の成功、および
  `OriginalArtifactStore` の準備完了後にだけ、一ページ用 preview analyzer と
  一回の camera capture command を利用可能にする。scheduler は開始しない。
- full-resolution post-capture pipeline または複数ページの capture rearm を導入する
  milestone では、scheduler の開始後に対応する command を利用可能にする。

正常終了処理は進行中 task の cancel を試みるが、正しさを正常終了へ依存させない。

## 保存容量と backpressure

- 撮影要求前に対象 volume の利用可能容量を確認する。
- 直近の最大元写真と派生成果物の実測値から、次ページを安全に確定できる容量を
  見積もる。
- 容量確認に成功しても実書込み失敗は起こり得るため、write error を別途扱う。
- 待機 job は SQLite row だけとし、入力画像をメモリへ保持しない。
- preview queue は一件より増やさない。
- 保存不能になった場合、後工程の完了を待つのではなく撮影を `storagePaused` にする。
- 保存先が復旧し、整合性確認が完了した後だけ撮影を再開する。

## 処理器インターフェース

domain 層には Vision、Core Image、AVFoundation、GRDB の型を公開しない。
以下は責務を示す概念的な Swift interface であり、具体的な file layout を規定しない。

```swift
protocol DocumentDetector: Sendable {
  func detect(
    input: ImageArtifactInput,
    parameters: ProcessingParameters
  ) async throws -> DocumentDetectionOutput
}

protocol BoundaryCompleter: Sendable {
  func complete(
    detection: DocumentDetectionInput,
    parameters: ProcessingParameters
  ) async throws -> DocumentGeometry
}

protocol ImageCorrector: Sendable {
  func correct(
    input: ImageArtifactInput,
    geometry: DocumentGeometry,
    parameters: ProcessingParameters
  ) async throws -> CorrectedImageOutput
}

protocol OCRProvider: Sendable {
  func recognize(
    input: ImageArtifactInput,
    parameters: ProcessingParameters
  ) async throws -> OCRDocument
}

protocol MarkdownRenderer: Sendable {
  func render(
    document: OCRDocument,
    parameters: ProcessingParameters
  ) throws -> MarkdownOutput
}
```

`ArtifactStore` は処理器が返した staging output を durable artifact として確定する。
`PipelineScheduler` は processor の選択、job claim、attempt、commit を調停する。
processor 自身は成果物を採用したり、job 状態を更新したりしない。

## データ契約

すべての永続 JSON contract は `schemaVersion` を持つ。
すべての processor output は `processor` と `parameters` を持つ。

### ProcessorDescriptor

- `processorId`
- `processorVersion`
- `frameworkName`
- `frameworkVersion`
- `requestRevision`
- `appBuild`
- `osBuild`
- `hardwareIdentifier`

### ProcessingParameters

- `schemaVersion`
- target processor ID と processor version
- canonical parameter JSON
- parameter hash
- language priority
- quality threshold set ID
- renderer policy version

### DocumentDetection

- `schemaVersion`
- processor descriptor
- source artifact ID と hash
- Vision quadrilateral
- Vision confidence
- segmentation mask artifact ID
- request descriptor
- normalized image orientation

### DocumentGeometry

- `schemaVersion`
- processor descriptor
- source detection artifact ID
- source mask artifact ID
- Vision quadrilateral
- completed quadrilateral
- four fitted lines
- observed support ranges
- quality metrics
- orientation
- result state

### OCRDocument

- `schemaVersion`
- processor descriptor
- source corrected image ID と hash
- root node ID
- node hierarchy
- lineおよび region provenance
- transcript candidate と confidence
- reading order
- language settings

### ArtifactMetadata

- artifact ID
- Page ID
- kind
- output role
- schema version
- producer processor descriptor
- relative path
- SHA-256
- byte length
- UTType
- creation time
- producer Job ID
- quality state

### MarkdownSourceMap

- `schemaVersion`
- processor descriptor
- source OCR artifact ID
- Markdown artifact ID
- UTF-8 byte range と OCR node ID の対応 entry
- renderer version

## error と品質の扱い

error を次の三種類に分ける。

| 種類 | 例 | 動作 |
| --- | --- | --- |
| 工程 error | OCR failure、不正な geometry | 同じ pipeline の必要な下流を止め、他ページを継続する |
| 品質不足 | 隠れ角補完不足、向き不明、低 confidence OCR | 成果物を保持して `needsReview` にする |
| 全体安全性 error | DB failure、元写真保存不能、容量不足 | 撮影と scheduler を停止し、復旧後に再開する |

error record は、安定した error code、利用者向け message、診断 detail、再試行可能性、
推奨復旧操作を持つ。framework の localized message だけを永続 error code にしない。

処理時間、job ID、artifact ID、error code は OSLog へ記録できるようにする。
画像 bytes や OCR 本文を通常 log へ出力しない。

## 要求へのトレーサビリティ

| 設計要素 | 対応要求・受け入れ条件 |
| --- | --- |
| AVFoundation と撮影状態機械 | FR-001、FR-002、FR-004、AC-001、AC-002、AC-013 |
| ページ交換の継続判定 | FR-004、FR-009、AC-007、AC-008 |
| 元写真の確定プロトコル | FR-005、NFR-001、AC-003、AC-011 |
| Vision detection と四辺外挿 | FR-003、FR-006、NFR-005、AC-004、AC-005 |
| `RecognizeDocumentsRequest` と OCR JSON | FR-007、NFR-002、AC-006、AC-012 |
| 決定的 Markdown と source map | FR-008、NFR-002、AC-006、AC-012 |
| 成果物 DAG と採用世代 | FR-010、NFR-002、AC-009、AC-012 |
| 永続 job と attempt | FR-009、FR-011、NFR-003、NFR-004、AC-007、AC-010 |
| 起動時 reconciliation | FR-011、NFR-001、NFR-006、AC-003、AC-010 |
| 不変ファイルと明示削除前提 | FR-012、FR-013、NFR-001 |

## 検証方針

実装完了と要求適合を別に扱う。実装時には別の validation artifact に実行条件、
期待値、結果、残課題を記録する。

### 一ページ自動撮影

Milestone 3 は、次をすべて満たした場合だけ実装完了とする。

- 実 `DetectDocumentSegmentationRequest` と画像 fixture により、資料ありの入力から
  画像範囲内の有限な正規化四隅を得て、資料なしの入力を capture-ready にしない。
- injectable clock と versioned provisional parameter set により、連続合格 sample 数
  または安定継続時間の一方だけでは photo request が 0 件、両方の境界到達時と
  到達後の合計が 1 件になる。
- 一つでも threshold を外れる frame によって安定状態が reset され、移動中 sequence の
  photo request が 0 件になる。
- analyzer が処理中の古い frame を蓄積せず、順序外の analysis sample、重複 photo callback、
  `waitingForChange` 後の frame が状態または永続データを変更しない。
- JPEG と HEIC の有効な fixture を受理し、空 bytes、宣言 file type と不一致の bytes、
  現在の workflow state が受理しない遅延 callback を `OriginalArtifactStore` へ渡さない。
- 一時 directory の実 SQLite と filesystem を使い、Page、Artifact、
  `captureSequence = 0`、UTType、SHA-256、byte 数、final file が
  `waitingForChange` の通知時点で一致する。
- photo または store の fault injection で Page と Artifact を完成扱いせず、
  保存失敗後の追加自動撮影を発行しない。
- MacBook の内蔵 camera で、移動中は撮影せず、configured stability condition 後に
  一回だけ撮影し、同じ資料を保持しても再撮影しない。

validation artifact には hardware、OS build、camera format、Vision revision、
`profileID`、`schemaVersion`、全 threshold、実行 command、期待値、結果、残課題を
記録する。canonical parameter hash を実装した場合は併記する。この成功は AC-002 の
製品 threshold、AC-004 の部分遮蔽、AC-007 と AC-008 の連続撮影への適合を示さない。

### 文書認識 fixture

- 日本語および英語の横書き印刷物
- 小さい文字
- title、paragraph、箇条書き、表
- 白地、色付き用紙、影、低照度
- 画角内の異なる位置と傾き

元写真、期待領域、期待 OCR、期待 Markdown を version 管理し、Vision request revision、
OS build、threshold set と結果を対応付ける。

### 隠れた角

- ホチキス
- 指
- クリップ
- 影
- 折れ
- 破れ
- 一つの角が隠れた場合
- 辺の一部が隠れた場合
- 複数箇所が隠れた場合

合成 mask では、四辺 RANSAC、外れ値除去、交点、凸性、画像範囲、外挿率を
単体試験する。実資料では、補完四隅と正解四隅の誤差、内容欠落、誤確定率を測定する。

### 連続撮影

- 同じページの揺れ
- 指の出入り
- 一時的な遮蔽
- 画角内のページめくり
- 内容が似た連続ページ
- 手動による同一ページの再撮影
- 後工程が撮影より遅い状態

録画した frame sequence を CameraService の代替入力へ流し、状態遷移、重複、欠落、
順序を再現可能に検証する。実機カメラでも同じシナリオを確認する。

### OCR と Markdown

- OCR JSON schema の encode/decode
- 日本語を行単位で追跡できること
- title、paragraph、list、table の変換
- Markdown golden file
- source map の全 range が有効で、入力 OCR node を参照すること
- renderer version 変更時に旧成果物を保持すること

### 永続化と障害注入

次の各地点で強制終了し、再起動後の状態を確認する。

1. `PendingFileCommit` 作成前後
2. staging 書込み途中
3. `FileHandle.synchronize()` 直後
4. final rename 直後
5. artifact DB transaction の commit 直前
6. artifact DB transaction の commit 直後
7. UI 通知直前

追加で次を検証する。

- disk full
- 保存先の利用不能
- hash 不一致
- 同じ job result の二重到着
- 古い attempt の遅延 result
- retry で論理 artifact が重複しないこと
- reprocess で旧 artifact を残して新世代を作ること
- 後工程が順不同に完了しても `captureSequence` が変わらないこと
- `needsReview` から下流が自動実行されないこと
- queue 増加時にメモリ使用量がページ数比例で増えないこと

## 予備検証結果

2026-07-27 に、対象の MacBook Air M4、macOS 26.5、Xcode 26.0.1、
Swift 6.2 で次を確認した。

- 内蔵カメラの最大公開形式は約 2.35 MP である。
- autofocus、auto exposure、auto white balance の制御モードは公開されていない。
- `RecognizeDocumentsRequest.revision1` は日本語と英語をサポートする。
- 合成した日本語文書から title、paragraph、list、全文を取得できた。
- 合成文書の構造化 OCR は約 0.45 秒で完了した。
- 合成台形資料の document segmentation は約 0.38 秒で完了した。
- 合成資料の角を大きく隠すと、Vision confidence は `0.99` のまま、検出四隅が
  観測可能範囲へ内側に移動した。

この結果は技術の成立性を示す予備確認であり、要求適合の証拠ではない。
特に、Vision confidence 単独では隠れ角による誤った縮小を検出できないため、
本書の四辺外挿と独立した幾何品質評価を必須とする。

## 設計ゲート

このアーキテクチャは、次を満たすまで実装開始の設計ゲートを通過しない。

- `spec.md` の要求ゲートに必要な対象資料群と品質目標が確定している。
- 実資料を使用し、内蔵カメラ解像度で必要な OCR 品質を達成可能と確認している。
- 隠れた角の自動補完方式を fixture で評価し、合格基準を定義している。
- 撮影状態、job 状態、artifact DAG、commit protocol がレビュー済みである。
- Markdown の初期変換規則と低品質表現が要求として確定している。
- 実装 task ごとの完了条件と検証方法が定義されている。

技術検証によって本書の判断を変更する場合、先にこの文書を更新し、変更理由、
影響する要求、代替案、validation artifact への影響を記録する。
