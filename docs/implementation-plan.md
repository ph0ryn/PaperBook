# PaperBook 実装計画

## 文書情報

- 状態: Milestone 1 実装・検証済み、Milestone 2 実装中（要求ゲート未通過）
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

- `Package.swift` は `PaperBook` domain、`PaperBookPersistence`、`PaperBookApp`
  executable を分離し、GRDB 7.11.1 を exact pin している。
- domain には framework 非依存の ID、session、page、artifact metadata、recovery report、
  millisecond precision の canonical JSON contract がある。
- persistence には GRDB migration、database integrity check、元写真の commit journal、
  非上書き file publish、起動時 reconciliation がある。
- 元写真の正常な二段階確定に加え、staging または final file からの再開、確定済み
  artifact の存在、byte 数、SHA-256 の起動時検証、DB 未参照 file の隔離を実装している。
- SwiftUI executable は実 DB の件数と recovery report を表示し、通常の ready 状態と
  recovery-required 状態を区別する。
- domain contract と一時 library を使用する integration test を追加している。
  実行済み検証の条件、結果、残課題は
  [`validation.md`](validation.md) に記録する。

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

## 後続候補

次は元写真専用の v1 schema から、汎用 commit group、`PipelineRun`、`Job`、
`JobAttempt`、producer relation を扱う schema への migration を追加し、active attempt を
照合する claim/CAS を実装する。その後に、元写真から最初の document detection job を
enqueue する縦断経路へ進む。
