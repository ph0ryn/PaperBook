# PaperBook Milestone 3 検証記録

## 文書情報

- 実施日: 2026-07-27
- 対象: Milestone 3 — 一ページの自動認識と自動撮影
- 基礎 commit: `f9375c6`
- 実装 commits: `fc5491a`、`0880067`、`3586c69`、`9b2c95d`
- 検証追加 commit: `936b25e`
- branch: `feat/camera-preview`
- 状態: 自動検証成功、実資料による実機自動撮影は未検証
- 要求の正本: [`spec.md`](spec.md)
- 設計の正本: [`architecture.md`](architecture.md)
- 実装計画: [`implementation-plan.md`](implementation-plan.md)

本記録の成功は、実 Vision、camera photo contract、GRDB、filesystem を接続した
一ページ限定経路が自動 test で成立することを示す。要求ゲート、設計ゲート、
AC-002 全体、または自動撮影の製品品質基準を通過したことは示さない。

## 検証対象

- 実 `DetectDocumentSegmentationRequest` を使用する preview frame 解析
- versioned な provisional processing profile と品質・安定性判定
- latest-frame-only の video analysis transport
- 一つの bounded flow で一回だけ発行する photo command
- `CameraCapturedPhoto` と JPEG / HEIC 形式検証の camera 境界
- 実 `OriginalArtifactStore`、GRDB、filesystem を通る元写真の durable commit
- commit 成功後だけ `waitingForChange` へ進む state machine
- `ApplicationCore`、camera、Vision、persistence、SwiftUI 状態表示の統合

## 実装履歴

| Commit | 内容 |
| --- | --- |
| `fc5491a` | 実 Vision による document analysis と domain state machine を追加 |
| `0880067` | video frame と photo output の境界、encoded image validation を追加 |
| `3586c69` | application、元写真保存、UI を一ページ flow として接続 |
| `936b25e` | 元写真保存失敗時の実 persistence integration test を追加 |
| `9b2c95d` | provisional profile を v2 / `minimumSharpness = 0.3` へ調整 |

## 実行環境

| 項目 | 実値 |
| --- | --- |
| Swift / SwiftPM | 6.2 |
| Xcode | 26.0.1 |
| host | macOS 26.5、build `25F71`、arm64 |
| camera device | `MacBook Airのカメラ` |
| active camera format | 1920 x 1080、15–30 fps |
| Vision request | `DetectDocumentSegmentationRequest` revision 1 |
| analysis transport | 長辺最大 640 px |
| branch | `feat/camera-preview` |

## 検証時の provisional profile

| Field | 実値 |
| --- | --- |
| `schemaVersion` | `1` |
| `profileID` | `paperbook.live-capture.provisional.v2` |
| `analysisIntervalMilliseconds` | `150` |
| `minimumDocumentAreaRatio` | `0.2` |
| `minimumSharpness` | `0.3` |
| `minimumMeanLuminance` | `0.2` |
| `maximumMeanLuminance` | `0.85` |
| `maximumClippedHighlightRatio` | `0.1` |
| `maximumCrushedShadowRatio` | `0.15` |
| `maximumCornerMotion` | `0.015` |
| `maximumAreaChangeRatio` | `0.03` |
| `minimumIntersectionOverUnion` | `0.95` |
| `minimumConsecutiveQualifyingSamples` | `3` |
| `minimumStableDurationMilliseconds` | `750` |

これらは今回の技術検証で使用した実装値であり、AC-002 の合格基準、製品既定値、
対象資料群に対する品質保証として固定しない。

当初の provisional v1 は `minimumSharpness = 0.5` だったが、clear stable synthetic
document の実測値 `0.376218` を拒否した。v2 ではこの技術 fixture を受理できる
`0.3` に変更した。一方、Gaussian blur を適用した fixture は資料候補なしまたは
`insufficientSharpness` となり、capture-ready にならないことを確認した。この調整は
限定された synthetic fixture に基づく provisional calibration であり、実資料に対する
製品 threshold の決定ではない。

## 実行結果

| 検証 | 期待値 | 結果 |
| --- | --- | --- |
| `swift test --enable-code-coverage` | 全 test が成功する | 成功、64 tests / 12 suites |
| `swift build` | debug executable を生成できる | 成功 |
| `swift build -c release` | release executable を生成できる | 成功 |

## 自動 test の証拠

### 実 Vision と解析 transport

- ImageIO で生成した資料状の synthetic image に実
  `DetectDocumentSegmentationRequest` revision 1 を実行し、有限かつ画像範囲内の
  正規化四隅を得た。
- 一様な image は資料候補なしとして扱い、capture-ready にしなかった。
- provisional v2 は clear stable synthetic document を ready とし、Gaussian blur を
  適用した fixture を capture-ready にしなかった。
- video frame は解析前に長辺最大 640 px へ縮小し、未処理の最新 frame を一件だけ
  transport する境界を検証した。

### State machine

- 連続合格 sample 数と安定継続時間の両方へ到達するまで capture command を発行せず、
  両方へ到達した時点で一回だけ発行した。
- 品質不足、安定 reset、stale analysis、重複 callback、photo failure、
  store failure、`waitingForChange` 後の frame を個別に検証した。
- 一件の capture command 後は後続 frame から追加 command を発行せず、元写真 commit
  成功後だけ `waitingForChange` へ遷移した。

### Camera photo 境界

- photo request と callback を一件ずつ対応させ、完了済みまたは未知 request の callback
  を application state へ重複転送しないことを検証した。
- ImageIO で実際に生成した JPEG と HEIC を受理し、宣言形式との不一致、壊れた bytes、
  空 bytes を拒否した。
- 受理した `CameraCapturedPhoto` は撮影日時、file type、元の encoded bytes、
  framework 非依存 metadata を保持する。

### 一ページの統合経路

`AutomaticCaptureIntegrationTests` の
`one ready page becomes durable before waiting for change` で、次の縦断経路を
一時 library に対して確認した。

1. synthetic document image を実 Vision analyzer へ入力する。
2. 最初の sample は履歴不足となり、その後の二 sample で ready へ進む。
3. `LiveCaptureStateMachine` が `.captureOriginal` を一回だけ返す。
4. `CameraCapturedPhoto` を実 `OriginalArtifactStore` へ渡す。
5. final file、Page、Artifact、SHA-256、byte 数を確定する。
6. state を `waitingForChange` へ進める。
7. database を close / reopen し、session 1、page 1、artifact 1、pending 0 を確認する。
8. `captureSequence = 0`、`public.jpeg`、hash、byte 数、保存 file の bytes が一致する。

この test は fake repository や保存成功だけを返す mock ではなく、実 GRDB database と
実 filesystem を使用する。ただし、`AVCapturePhotoOutput` の実機 shutter 自体は通して
いない。

同じ integration suite の storage failure test では、存在しない session に対する
実 `OriginalArtifactStore` の commit が `.sessionNotFound` を返し、state が
`storagePaused` となることを確認した。その後の frame でも rearm せず、session 0、
page 0、artifact 0、pending 0 のままである。

## 実機で確認した範囲

`CFFIXED_USER_HOME` で隔離した fresh library を使用し、内蔵 camera の実映像と
`Camera live`、`Looking for a document` を確認した。camera に印刷資料を置いていない
状態では、自動撮影は誤発火せず、read-only SQLite 確認でも session 1、page 0、
artifact 0、pending 0 だった。

この結果は実 camera の「資料なし」経路だけを検証する。資料候補の移動、安定判定、
実 `AVCapturePhotoOutput`、保存済み元写真の可読性は確認していない。

## 未実施の実機 manual gate

Milestone 3 の実資料による実機成立性を確認するには、同じ provisional profile と
隔離 library を使い、少なくとも次を実施する必要がある。

- 印刷資料を動かしている間は自動撮影しないこと。
- 資料を停止し、configured stability condition を満たすと
  `AVCapturePhotoOutput` へ一回だけ撮影要求すること。
- UI が `captureRequested`、`savingOriginal`、`waitingForChange` を実状態と一致して
  表示すること。
- 保存した元写真を開き、資料が可読であること。
- 同じ資料を保持しても page、artifact、photo request を追加しないこと。

この gate は camera に印刷資料がなかったため未実施である。したがって、Milestone 3 を
「実機自動撮影まで検証済み」または AC-002 適合とは扱わない。

## 要求 traceability の判定

| 対象 | 今回確認した範囲 | 判定 |
| --- | --- | --- |
| FR-002 | 資料探索、調整、安定化、撮影要求、保存、待機の transient state | 自動 test と資料なし実機表示で基盤を検証 |
| FR-003 | 実 Vision で一件の資料候補と正規化四隅を得る | synthetic image で基盤を検証 |
| FR-004、AC-002 | 時系列安定性と一回だけの capture command | 自動 test 成功、実資料 manual gate は未実施 |
| FR-005、NFR-001、AC-003 | 元写真を再 encode せず durable commit する | 実 database / filesystem integration で検証 |
| FR-009 | 一ページ flow の `captureSequence = 0` と重複抑止 | bounded flow の基盤を検証 |
| NFR-003、AC-011 | photo / store failure を完了扱いせず追加撮影を抑止する | state-machine 境界を自動 test で検証 |

対象資料群、部分遮蔽、隠れた角、製品品質、連続取り込みを含む要求全体への
適合判定ではない。

## 残課題

- 上記の実資料 manual gate を実施し、hardware と profile が同じ条件で結果を追記する。
- `waitingForChange` からの page-change rearm と同一ページ判定は未実装である。
- 複数ページの sequence allocator、連続撮影、backpressure は未実装である。
- full-resolution document detection と永続 job pipeline は未実装である。
- `captureRequested` または `savingOriginal` 中の pause、stop、interruption の
  最終 semantics は未決である。
- 対象資料群と product threshold は要求ゲートで確定していない。

## 結論

Milestone 3 は、実 Vision の synthetic image 解析から一回の capture command、
camera photo contract、実 `OriginalArtifactStore`、GRDB、filesystem、
`waitingForChange` までを接続する自動検証可能な一ページ経路として成立している。
実資料による物理的な移動・安定・shutter・可読性・無再撮影の manual gate は未実施であり、
要求ゲートと設計ゲートも未通過のままである。

## Milestone 4 検証対象

Milestone 3 の履歴と結果は上記のまま保持する。後続の throughput-first スライスでは、
最終検証として次を確認する。結果数と実機結果は全検証完了後に追記する。

- 撮影成功後 1000 ms の独立 delay gate と、時間だけでは rearm しない page-change 判定
- `A, A, B` を二ページ、`A, B, A` を三ページとして扱う直前ページ比較
- sharpness metric を保持しつつ `Improve focus` を capture blocking gate にしないこと
- 複数ページの `captureSequence` と、元写真の durable commit
- full-resolution 元写真からの透視補正と、補正 JPEG の独立した durable artifact
- 補正失敗時の元写真保持と、撮影・保存・補正・待機・ページ交換待ちの UI 表示

この検証は OCR、Markdown、隠れ角補完、補正画像の最終形式、後工程の非同期化、
500 ページ endurance、製品品質閾値への適合判定を含まない。
