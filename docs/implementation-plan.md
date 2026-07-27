# PaperBook 実装計画

## 文書情報

- 状態: Milestone 1 実装・検証済み、Milestone 2 実装・実機検証済み、
  Milestone 3 実装・自動検証済み、Milestone 4 実装・検証中
  （実資料の実機検証待ち、要求ゲート未通過）
- 対象: 段階的な実装マイルストーン
- 要求の正本: [`spec.md`](spec.md)
- 設計の正本: [`architecture.md`](architecture.md)

## ゲートの扱い

`spec.md` の要求ゲートと `architecture.md` の設計ゲートは未通過のままである。
2026-07-27 の実装開始指示は、最初のマイルストーンへ着手する明示的承認として扱う。
この承認は、未決の製品仕様、品質基準、または製品完成条件の確定を意味しない。

本マイルストーンの完了は、対応要求の基盤を実装したことだけを示す。製品要求への適合は、
未決事項の確定と実資料を含む検証が完了するまで主張しない。

## 実装開始時の baseline

次は、2026-07-27 に Milestone 1 へ着手する直前の状態である。

- `Package.swift` は Swift tools version 6.2 の library package を定義している。
- `PaperBook` target に実装はなく、テストは assertion のない placeholder 一件だけである。
- executable、domain model、永続化、成果物保存、UI は未実装である。
- baseline の `swift build` と `swift test` は成功している。

## 現在の到達点

- `Package.swift` は `PaperBook` domain、`PaperBookPersistence`、`PaperBookCamera`、
  `PaperBookVision`、`PaperBookApp` executable を分離し、GRDB 7.11.1 を
  exact pin している。
- domain には framework 非依存の ID、session、page、artifact metadata、recovery report、
  millisecond precision の canonical JSON contract がある。
- persistence には GRDB migration、database integrity check、元写真の commit journal、
  非上書き file publish、起動時 reconciliation がある。
- 元写真の正常な二段階確定に加え、staging または final file からの再開、確定済み
  artifact の存在、byte 数、SHA-256 の起動時検証、DB 未参照 file の隔離を実装している。
- SwiftUI executable は実 DB の件数と recovery report を表示し、通常の ready 状態と
  recovery-required 状態を区別する。
- 内蔵 camera の live preview、library ready 後の開始、pause / resume / stop / restart
  を実装し、MacBook Air の内蔵 camera で Milestone 2 の実機経路を確認している。
- 実 `DetectDocumentSegmentationRequest` revision 1、長辺最大 640 px の
  latest-frame-only analysis、versioned provisional profile
  `paperbook.live-capture.provisional.v2`、決定的な `LiveCaptureStateMachine` を
  実装している。
- `AVCapturePhotoOutput` と encoded JPEG / HEIC validation の境界を実装し、
  `ApplicationCore` から一回の capture command、`CameraCapturedPhoto`、
  `OriginalArtifactStore` の durable commit、`waitingForChange` までを接続している。
- 全 64 tests / 12 suites、debug build、release build が成功している。実行済み検証の
  条件、結果、残課題は Milestone 1 の [`validation.md`](validation.md)、Milestone 2 の
  [`camera-preview-validation.md`](camera-preview-validation.md)、Milestone 3 の
  [`automatic-capture-validation.md`](automatic-capture-validation.md) に記録する。
- Milestone 3 の印刷資料を用いた移動・安定・実静止画撮影・可読性・同一資料の
  無再撮影は未検証であり、製品 threshold と AC-002 への適合は主張しない。

## Milestone 1: Library bootstrap と元写真の durable commit

### 目的

SwiftPM だけでネイティブ macOS アプリを起動し、注入可能な library root に対して
GRDB migration、整合性確認、元写真の二段階確定、再起動時の pending commit 復旧を
実行できる最小の縦断経路を作る。

### 要求との対応

| 実装対象 | 対応要求・受け入れ条件 |
| --- | --- |
| 元写真の非上書き保存と DB 確定 | FR-005、NFR-001、AC-003、AC-011 |
| capture sequence の一意性と永続化 | FR-009、NFR-001、AC-007 |
| artifact metadata と hash | FR-010、NFR-002、AC-012 |
| migration、integrity check、pending commit 復旧 | FR-011、NFR-006、AC-010 |
| processor と独立した元写真保存 | NFR-003 |

### 実装範囲

1. `Package.swift`
   - macOS 26 を最低対象にする。
   - `PaperBook` domain、`PaperBookPersistence`、`PaperBookApp` executable を分離する。
   - GRDB 7.11.1 を exact pin し、`Package.resolved` を保存する。
2. Domain
   - GRDB や画像 framework に依存しない ID、状態、artifact metadata を定義する。
   - 永続 JSON contract に `schemaVersion` を持たせる。
3. Persistence
   - 一つの GRDB `DatabasePool` を所有する repository を実装する。
   - `Session`、`Page`、`Artifact`、`PendingFileCommit` の初期 migration を作る。
   - v1 schema の `PendingFileCommit` は元写真一件の確定だけを扱い、
     `producerJobID` は `nil` に限定する。この schema は architecture が定義する汎用の
     commit group、複数必須出力、job provenance の最終形ではない。
   - job および派生成果物へ着手する前に、汎用 commit group、
     `PipelineRun`、`Job`、`JobAttempt`、producer relation を扱う migration を追加する。
   - WAL、`synchronous=FULL`、foreign keys、5 秒 busy timeout を設定する。
   - 起動時に `quick_check` と `foreign_key_check` の結果を検査する。
4. Artifact store
   - encoded image bytes を `Staging` へ非上書きで書き、SHA-256、byte 数、
     `FileHandle.synchronize()` を検証する。
   - 同一 volume の `Artifacts/Originals` へ `RENAME_EXCL` 付きで非上書き rename
     した後、Page と Artifact を一つの DB transaction で確定する。
   - DB 確定後だけ完了結果を返す。
   - 起動時に有効な staging または final file と pending row を照合し、確定を再開する。
   - 不一致または欠落を成功扱いせず、pending row と既存 file を暗黙に削除しない。
   - 通常実行中の書込み失敗で final file がなく、staging file もない場合は pending
     reservation を取り消す。同じ実行が作成した partial または hash 不一致の staging
     file は `Recovery` へ隔離して reservation を取り消し、capture sequence を再利用
     可能にする。
   - 異常終了後の起動時照合で partial または hash 不一致の staging file を検出した場合は、
     原因と再取得可能性を断定せず file と pending row を保持して recovery-required とし、
     同じ capture sequence を保留する。
   - DB 確定済み artifact の存在、byte 数、SHA-256 を起動時に検証し、不一致を
     `needsReview` として報告する。
   - `Artifacts` の管理対象 directory または `Staging` にある DB 未参照 file を
     自動削除せず `Recovery` へ隔離し、起動結果として表示する。
   - encoded image bytes と宣言された file type の形式一致は Milestone 1 では検査しない。
     CameraService 導入時の入力境界で形式妥当性を確認する。現在の byte fixture test は
     永続化 protocol の検証であり、JPEG または HEIC の受け入れ検証ではない。
5. SwiftUI executable
   - Application Support の既定 root で library を bootstrap する。
   - mock data を使わず、実 DB の session、page、artifact、pending commit 件数と
     recovery 結果を表示し、問題があれば ready 状態と区別する。
   - recovery UI は状態と診断 detail を提示する基盤に限定する。推奨復旧操作、
     app 内からの再照合、および FR-011 の操作受け入れは未実装である。

### このマイルストーンで確定しないこと

次は製品上の非対象ではなく、後続マイルストーンまたは要求ゲートの未決事項である。

- カメラ権限、preview、自動撮影、ページ交換判定
- document detection、隠れた角の補完、画像補正
- OCR、Markdown 変換と低品質表現
- `PipelineRun`、`Job`、`JobAttempt`、artifact selection と reprocess
- 削除、retention、backup、export、複数ページの結合
- 資料種別、対象言語、品質閾値、性能目標
- `Recovery` 内の retention、想定外の nested directory、障害注入の全地点、
  実 process kill、実カメラによる異常終了検証
- recovery issue ごとの推奨操作と app 内からの復旧実行
- encoded image の JPEG または HEIC としての形式妥当性検証

### 完了条件

- `.xcodeproj` と `.xcworkspace` を作成せず、SwiftPM だけで executable を build できる。
- domain target が GRDB、SwiftUI、AVFoundation、Vision、Core Image を import しない。
- fresh database と再 open の両方で migration と integrity check が成功する。
- 元写真 bytes、SHA-256、byte 数、相対 path、Page、capture sequence が一致する。
- final file の存在前、および DB transaction 完了前に Page と Artifact を完成扱いしない。
- 同じ session の capture sequence と同じ final path を上書きできない。
- valid な pending commit を再 open 後に復旧できる。
- 不正な pending file を完成扱いせず、既存 file と pending row を保持する。
- DB 未参照の管理対象 file を削除せず `Recovery` へ隔離できる。
- versioned metadata を決定的な JSON として encode/decode でき、未知 version を拒否する。
- repository 標準の format、lint、test、build が成功する。

### 検証方法

- Swift Testing による domain contract の round-trip test
- 一時 directory 上の実 SQLite file と artifact directory を使う integration test
- migration の再実行、database の再 open、PRAGMA 実値の確認
- 正常保存、重複 sequence、pending staging 復旧、部分書込み失敗、hash 不一致、
  DB 未参照 file、未知 schema version の障害 test
- `swift build`、`swift test`、`prek run --all-files`
- repository に Markdown 設定がないため `nlx rumdl check --fix` を使用
- `git diff --check` と `.xcodeproj` / `.xcworkspace` 不在確認

## Milestone 2: Built-in camera live preview

### 承認と位置づけ

2026-07-27 の「UI にインカメを表示し、カメラが起動中か分かるようにする」という
明示的指示を、本マイルストーンの実装承認として扱う。これは permission prompt の
最終 UX、画面 layout、自動撮影条件、または要求ゲートの承認を意味しない。

元写真専用 schema から job schema へ進む前に、利用者が現在の camera 映像と
実 lifecycle を確認できる preview 基盤を先行させる。順序変更の理由と設計への影響は
[`change-log.md`](change-log.md) に記録する。

### 目的

library bootstrap と起動時 reconciliation が正常に完了した場合だけ MacBook の
内蔵 camera を起動し、実映像を UI の主領域へ表示する。同時に permission 待ち、
起動中、running、paused、stopped、interrupted、利用不能を区別して提示し、
映像がない状態を正常な live preview と表示しない。

### 要求との対応

| 実装対象 | 対応要求・受け入れ条件 |
| --- | --- |
| 内蔵 camera の選択と live preview | FR-001、FR-002、AC-001 |
| permission と利用不能状態の提示 | FR-001 |
| preview lifecycle の pause / resume / stop | FR-001 |
| library recovery 後だけ camera を開始 | FR-011、NFR-001 |

今回確認するのは FR-001 と FR-002 の preview 基盤である。取込 session、自動撮影、
資料認識、撮影可能・調整必要・保存中の状態は未実装であり、AC-001 全体への適合は
主張しない。

### 実装範囲

1. Domain
   - AVFoundation 型を含まない transient な camera preview state と stable reason を
     定義する。
2. Camera service
   - `AVCaptureSession` と内蔵 wide-angle camera input を専用 serial queue で所有する。
   - `.builtInWideAngleCamera` を明示し、Continuity Camera を選択しない。
   - authorization status を確認し、未決の場合だけ camera access を要求する。
   - blocking な `startRunning()` と `stopRunning()` を main thread で実行しない。
   - session start / stop / interruption / runtime error を UI state へ伝える。
3. Presentation
   - `AVCaptureVideoPreviewLayer` を持つ AppKit view を `NSViewRepresentable` で接続する。
   - camera 映像を主領域、library 件数と recovery detail を補助領域に表示する。
   - library ready 後に preview start を要求する。これは今回の明示的指示に対する
     provisional behavior であり、取込 session UX 確定時に再検討する。
   - pause、resume、stop、retry を現在 state に応じて提供する。
   - recovery-required または library open failure では permission を要求せず、
     camera を開始しない。
4. SwiftPM metadata
   - camera 使用理由を含む Info.plist を executable の Mach-O へ埋め込む。
   - `.xcodeproj`、`.xcworkspace`、別 build system は導入しない。

### このマイルストーンで確定しないこと

- camera permission prompt を表示する最終タイミングと最終文言
- preview の最終 aspect、crop、mirroring、window layout
- camera format、解像度、frame rate
- 外部 camera 対応の製品方針
- `AVCaptureVideoDataOutput`、`AVCapturePhotoOutput`、静止画撮影
- document detection、認識 overlay、品質判定、自動撮影、手動撮影
- import session の永続状態と pause / resume / end
- interruption と再接続の最終製品挙動

### 完了条件

- library ready 後だけ内蔵 camera が起動し、実機 preview を表示できる。
- UI が permission 待ち、起動中、running、paused、stopped、interrupted、
  denied / restricted / device unavailable / configuration failure を区別する。
- denied または利用不能時に live と表示せず、復旧に必要な情報を表示する。
- pause / resume / stop / retry が session の実状態と一致する。
- domain target が AVFoundation、AppKit、SwiftUI を import しない。
- camera 使用理由と安定した executable identity が build artifact に含まれる。
- automated test、実機 camera 確認、format、lint、test、debug / release build が成功する。

### 検証方法

- authorization decision と transient state の unit test
- `AVCaptureSession` notification から state への mapping test
- Mach-O embedded Info.plist と `NSCameraUsageDescription` の確認
- 実機で permission、starting、running preview、pause、resume、stop を確認
- Continuity Camera ではなく built-in wide-angle camera が選択されたことを確認
- `swift build`、`swift build -c release`、`swift test`、`prek run --all-files`
- `nlx rumdl check --fix` と project file / dependency / domain import scan

## Milestone 3: 一ページの自動認識と自動撮影

### 承認と位置づけ

2026-07-27 に、Milestone 2 の built-in camera live preview を基礎として、
一ページだけの自動認識、静止画撮影、元写真確定へ進む明示的な実装承認を得た。
この承認は、自動撮影の製品品質閾値、連続撮影、ページ交換判定、最終の取込 session UX、
または要求ゲートの承認を意味しない。

Milestone 2 は session と camera input による preview-only lifecycle であり、
video output、photo output、Vision 解析、撮影状態、元写真 commit への接続を持たない。
本マイルストーンはその差分を、実 Vision と実 `OriginalArtifactStore` を使用する
一ページ限定の縦断経路として実装する。

### 目的

library reconciliation が正常に完了し、内蔵 camera preview が running の場合だけ、
最新 frame を実 Vision で解析する。注入された provisional な versioned threshold set を
満たす資料候補が安定した場合に、一回だけ `AVCapturePhotoOutput` へ自動撮影を要求する。
符号化済み元写真を既存の二段階確定で durable commit し、DB commit 後にだけ
`waitingForChange` を表示する。

### 要求との対応

| 実装対象 | 対応要求・受け入れ条件 |
| --- | --- |
| 実 preview frame に対する資料候補と品質の評価 | FR-002、FR-003、FR-004、AC-002 |
| 一時検出を除外する時系列安定性と一回だけの自動撮影 | FR-004、AC-002 |
| 元写真の非再 encode と durable commit | FR-005、NFR-001、AC-003、AC-011 |
| capture sequence と一ページ内の重複抑止 | FR-004、FR-009、NFR-001 |
| 保存失敗時の停止と未完了表示 | FR-005、NFR-003、AC-011 |

この対応は一ページの実装 traceability を示す。対象資料群による製品品質、
部分遮蔽への適合、複数ページの連続取り込み、または各要求と受け入れ条件全体への
製品適合は示さない。

### 前提と依存関係

- Milestone 2 の preview lifecycle、内蔵 camera 選択、permission、実機 preview の
  automated test と manual validation が完了していること。
- 起動時の migration、integrity check、file reconciliation が成功し、
  `OriginalArtifactStore` が利用可能であること。
- 本マイルストーン用に active な `CaptureSession` を一件作成し、一ページだけの
  `captureSequence` として `0` を撮影要求時に予約すること。この値は複数ページの
  sequence allocator や最終の session lifecycle を確定しない。
- full-resolution processor と永続 job は本マイルストーンの前提にしない。
  元写真確定後の job enqueue は行わない。

### 実装範囲

1. Domain と application state
   - AVFoundation、Vision、GRDB の型を含まない `NormalizedPoint`、
     `NormalizedQuadrilateral`、`LiveCaptureMetrics`、`LiveCaptureObservation`、
     `LiveCaptureAdjustmentReason`、`LiveCaptureAnalysisResult`、
     `LiveCaptureAnalysisSample` を定義する。`LiveCaptureAnalysisResult.adjusting` は
     `Set<LiveCaptureAdjustmentReason>` を持つ。
   - `LiveCaptureWorkflowState`、`LiveCaptureEvent`、`LiveCaptureCommand`、
     `LiveCaptureStateMachine` が安定状態、
     一件の in-flight capture、元写真 commit 結果を決定的に直列化する。
   - 遅れて到着した解析または photo callback は、現在の workflow state が受理できる
     event である場合だけ採用する。
2. Preview analysis
   - `AVCaptureVideoDataOutput` は late frame を破棄し、未処理 frame を一件より
     多く保持しない。
   - 実 `DetectDocumentSegmentationRequest` から資料候補と正規化四隅を取得する。
   - 鮮鋭度、輝度、白飛び、黒つぶれ、領域占有率、連続 frame 間の四隅移動量、
     面積変化、IoU を評価する。
   - framework 固有型は CameraService と concrete analyzer の内部に閉じ、
     domain へは値型の解析結果だけを返す。
3. Provisional threshold set
   - threshold、解析間隔、安定継続時間を
     `LiveCaptureProcessingParameters` として注入する。
   - contract は `schemaVersion`、`profileID`、
     `analysisIntervalMilliseconds`、`minimumDocumentAreaRatio`、
     `minimumSharpness`、`minimumMeanLuminance`、`maximumMeanLuminance`、
     `maximumClippedHighlightRatio`、`maximumCrushedShadowRatio`、
     `maximumCornerMotion`、`maximumAreaChangeRatio`、
     `minimumIntersectionOverUnion`、`minimumConsecutiveQualifyingSamples`、
     `minimumStableDurationMilliseconds` を持つ。
   - composition root は `provisional()` が返す profile を明示的に注入し、analyzer と
     state machine が hidden global state から値を取得しない。
   - test と manual validation で使用した値を validation artifact に記録する。
   - 実装値を製品合格基準または既定値として扱わない。
4. Automatic capture
   - photo output readiness と元写真保存経路の利用可能性を確認し、安定条件の継続後に
     `searching`、`adjusting`、`stabilizing` から `captureRequested` へ遷移する。
   - 一つの bounded capture flow につき `AVCapturePhotoOutput` への自動要求を一回だけ
     発行し、解析 frame の継続到着による二重要求を防ぐ。
   - `fileDataRepresentation()` の JPEG または HEIC bytes と宣言 file type の形式を
     CameraService 境界で検証し、再 encode しない。
5. Original commit
   - 静止画取得後に `savingOriginal` とし、既存の `OriginalArtifactStore` へ
     `OriginalCaptureRequest` を渡す。
   - Page、Artifact、final file、SHA-256、byte 数が durable commit された後だけ
     `waitingForChange` へ遷移し、撮影完了として表示する。
   - photo 取得失敗を撮影完了にせず、元写真保存失敗は `storagePaused` として
     新しい自動撮影を許可しない。
6. Presentation
   - live preview 上または隣接領域に `searching`、`adjusting`、`stabilizing`、
     `captureRequested`、`savingOriginal`、`waitingForChange`、失敗状態を区別して
     表示する。
   - 調整が必要な場合は、解析結果の stable reason から利用者が取れる行動を提示する。
   - `waitingForChange` は本マイルストーンの終端であり、自動的に次ページへ戻さない。

### このマイルストーンで確定しないこと

- `waitingForChange` からの page-change rearm と同一ページの重複判定
- 複数ページの連続自動撮影、backpressure、一般化した capture sequence allocator
- product threshold、対象資料群、認識成功率、撮影確定時間の受け入れ値
- 元写真確定後の full-resolution document detection、segmentation mask、
  `PipelineRun`、`Job`、`JobAttempt`、scheduler、job enqueue
- `captureRequested` または `savingOriginal` 中の pause、stop、interruption の最終挙動
- 自動要求または保存に失敗した後の自動 retry 方針
- 手動シャッター、意図的な同一ページ再撮影、資料領域の確認と修正
- 部分遮蔽、隠れた角、低品質結果に対する製品上の合否

### 完了条件

- preview frame が実 `DetectDocumentSegmentationRequest` で解析され、fake detection を
  UI へ表示しない。
- analyzer は一件だけの latest-frame buffer を使用し、処理速度を超えた frame を
  蓄積しない。
- `LiveCaptureProcessingParameters` を initializer または protocol 境界から注入でき、
  test が production global constant の書換えに依存しない。
- 設定された連続合格 sample 数と安定継続時間の両方に達する前は photo request が
  0 件で、両方の境界へ達した時点で 1 件になり、その後 frame が到着しても
  1 件のままである。
- 一つでも設定閾値を外れる frame が到着すると安定判定が reset され、移動中の資料を
  撮影確定しない。
- JPEG または HEIC として妥当な encoded bytes だけを `OriginalArtifactStore` へ渡す。
- state は静止画取得後に `savingOriginal` となり、Page と Artifact の DB commit、
  final file の publish、hash と byte 数の一致後だけ `waitingForChange` となる。
- commit 成功後に同じ frame sequence を流し続けても、追加の自動 photo request、
  Page、Artifact を作らない。
- photo 取得失敗または保存失敗を撮影完了として表示せず、保存失敗後に追加の自動撮影を
  発行しない。
- domain target が AVFoundation、Vision、AppKit、SwiftUI、GRDB を import しない。
- repository 標準の format、lint、test、debug / release build が成功する。

### 検証方法

- injectable clock と provisional threshold set を使用する state-machine unit test
  - 候補なし、品質不足、安定開始、安定 reset、安定時間境界を検証する。
  - 連続合格 sample 数または安定継続時間の一方だけでは photo request が 0 件、
    両方の境界到達時と到達後が合計 1 件であることを検証する。
  - 順序外の sample、重複 callback、`waitingForChange` 後の frame を破棄する。
- 実 Vision と画像 fixture を使用する analyzer test
  - 資料ありの fixture から有限で画像範囲内の正規化四隅を一件取得する。
  - 資料なしの fixture を capture-ready としない。
  - 同一 frame sequence と同一 parameter set から同じ readiness 遷移を得る。
- CameraService boundary test
  - photo output delegate の成功を一回だけ application state へ渡す。
  - JPEG、HEIC の妥当な fixture を受理し、空 bytes、宣言形式と一致しない bytes、
    現在の workflow state が受理しない遅延 callback を拒否する。
- 一時 directory の実 SQLite と artifact directory を使用する integration test
  - 実 Vision fixture、撮影 boundary、実 `OriginalArtifactStore` を接続する。
  - commit 後の Page、Artifact、capture sequence `0`、UTType、SHA-256、byte 数、
    final file を照合する。
  - store failure 時に Page と Artifact を完成扱いせず、追加撮影を抑止する。
- MacBook 内蔵 camera を使用する manual validation
  - 資料を動かしている間は撮影せず、停止して configured stability condition を
    満たすと一回だけ自動撮影する。
  - UI の状態遷移、保存済み元写真の可読性、同じ資料を保持した場合の無再撮影を確認する。
  - hardware、OS build、camera format、`profileID`、`schemaVersion`、全 threshold、
    実行結果を milestone 固有の validation artifact に記録する。
- `swift build`、`swift build -c release`、`swift test`、`prek run --all-files`
- `nlx rumdl check --fix`、`git diff --check`、project file / dependency / domain import scan

この検証の成功は、実装した一ページ経路の成立性を示す。AC-002、AC-004、AC-007、
AC-008 または品質目標への製品適合は、要求ゲートで対象資料群と合格基準を確定し、
独立した実資料 validation を完了するまで主張しない。

## Milestone 4: Throughput-first 連続画像取り込み

### 承認と目的

500 ページの資料を先に画像化できる状態を優先する明示指示に基づき、OCR と Markdown を
今回の実装スライスでは後回しにする。最終製品要求からは削除しない。

### 実装範囲

- 内蔵カメラと iPhone Continuity Camera の選択、選択中 device と映像 signal の表示
- 元写真確定後の 1000 ms 待機と、中央領域の継続変化による次ページ rearm
- 直前ページだけを対象とする連続重複防止（`A, A, B` は二ページ、`A, B, A` は三ページ）
- 複数ページの単調な `captureSequence`
- 元写真を上書きしない full-resolution 透視補正と、補正 JPEG の別 artifact への
  durable commit
- 撮影、保存、補正、待機、ページ交換待ち、補正失敗を区別する UI feedback
- sharpness metric と contract は互換性のため保持するが、`Improve focus` を
  自動撮影の blocking gate に使用しない

### 完了条件と検証

- 同じページを保持しても連続保存せず、別ページへ進んだ後の同じ内容は保存できる。
- 撮影成功後 999 ms までは次ページを評価せず、1000 ms で評価を再開する。
- 元写真と補正画像が独立した成果物として確定し、補正失敗時も元写真を保持する。
- 対応 camera の選択 policy、page-change、delay、補正 processor、派生成果物の
  commit / recovery を自動 test で検証する。
- repository 標準の format、lint、test、debug / release build を実行し、結果を
  validation artifact へ追記する。

実資料 500 ページの endurance、後工程と撮影の並行化、backpressure、隠れ角補完、
補正画像の最終形式、OCR、Markdown、製品品質閾値はこのマイルストーンで確定しない。

## 後続候補

Milestone 4 の実機連続取り込みを先に検証し、その後に後工程の非同期 job 化、
backpressure、隠れ角補完、OCR、Markdown、再処理へ進む。順序以外の未決製品仕様は
要求ゲートで確定する。
