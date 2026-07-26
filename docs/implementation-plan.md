# PaperBook 実装計画

## 文書情報

- 状態: 実装中
- 対象: 最初の実装マイルストーン
- 要求の正本: [`spec.md`](spec.md)
- 設計の正本: [`architecture.md`](architecture.md)

## ゲートの扱い

`spec.md` の要求ゲートと `architecture.md` の設計ゲートは未通過のままである。
2026-07-27 の実装開始指示は、最初のマイルストーンへ着手する明示的承認として扱う。
この承認は、未決の製品仕様、品質基準、または製品完成条件の確定を意味しない。

本マイルストーンの完了は、対応要求の基盤を実装したことだけを示す。製品要求への適合は、
未決事項の確定と実資料を含む検証が完了するまで主張しない。

## 現在の実装

- `Package.swift` は Swift tools version 6.2 の library package を定義している。
- `PaperBook` target に実装はなく、テストは assertion のない placeholder 一件だけである。
- executable、domain model、永続化、成果物保存、UI は未実装である。
- baseline の `swift build` と `swift test` は成功している。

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
   - WAL、`synchronous=FULL`、foreign keys、5 秒 busy timeout を設定する。
   - 起動時に `quick_check` と `foreign_key_check` の結果を検査する。
4. Artifact store
   - encoded image bytes を `Staging` へ非上書きで書き、SHA-256、byte 数、
     `FileHandle.synchronize()` を検証する。
   - 同一 volume の `Artifacts/Originals` へ非上書き rename した後、Page と Artifact を
     一つの DB transaction で確定する。
   - DB 確定後だけ完了結果を返す。
   - 起動時に有効な staging または final file と pending row を照合し、確定を再開する。
   - 不一致または欠落を成功扱いせず、pending row と既存 file を暗黙に削除しない。
5. SwiftUI executable
   - Application Support の既定 root で library を bootstrap する。
   - mock data を使わず、実 DB の session、page、artifact、pending commit 件数と
     recovery 結果を表示する。

### このマイルストーンで確定しないこと

次は製品上の非対象ではなく、後続マイルストーンまたは要求ゲートの未決事項である。

- カメラ権限、preview、自動撮影、ページ交換判定
- document detection、隠れた角の補完、画像補正
- OCR、Markdown 変換と低品質表現
- `PipelineRun`、`Job`、`JobAttempt`、artifact selection と reprocess
- 削除、retention、backup、export、複数ページの結合
- 資料種別、対象言語、品質閾値、性能目標
- full recovery scan、障害注入の全地点、実カメラによる異常終了検証

### 完了条件

- `.xcodeproj` と `.xcworkspace` を作成せず、SwiftPM だけで executable を build できる。
- domain target が GRDB、SwiftUI、AVFoundation、Vision、Core Image を import しない。
- fresh database と再 open の両方で migration と integrity check が成功する。
- 元写真 bytes、SHA-256、byte 数、相対 path、Page、capture sequence が一致する。
- final file の存在前、および DB transaction 完了前に Page と Artifact を完成扱いしない。
- 同じ session の capture sequence と同じ final path を上書きできない。
- valid な pending commit を再 open 後に復旧できる。
- 不正な pending file を完成扱いせず、既存 file と pending row を保持する。
- versioned metadata を決定的な JSON として encode/decode できる。
- repository 標準の format、lint、test、build が成功する。

### 検証方法

- Swift Testing による domain contract の round-trip test
- 一時 directory 上の実 SQLite file と artifact directory を使う integration test
- migration の再実行、database の再 open、PRAGMA 実値の確認
- 正常保存、重複 sequence、pending staging 復旧、hash 不一致の障害 test
- `swift build`、`swift test`、`prek run --all-files`
- repository に Markdown 設定がないため `nlx rumdl check --fix` を使用
- `git diff --check` と `.xcodeproj` / `.xcworkspace` 不在確認

## 後続候補

次は `PipelineRun`、`Job`、`JobAttempt` の migration と、active attempt を照合する
claim/CAS を実装する。その後に、元写真から最初の document detection job を enqueue
する縦断経路へ進む。
