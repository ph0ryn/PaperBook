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
