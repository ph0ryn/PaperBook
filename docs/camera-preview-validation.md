# PaperBook Milestone 2 検証記録

## 文書情報

- 実施日: 2026-07-27
- 対象: Milestone 2 — Built-in camera live preview
- 実装 commit: `f9375c6`
- 統合状態の検証対象 commit: `3586c69`
- 現在の自動検証対象 commit: `9b2c95d`
- branch: `feat/camera-preview`
- 状態: 自動検証・実機検証成功（Milestone 2 範囲）
- 要求の正本: [`spec.md`](spec.md)
- 設計の正本: [`architecture.md`](architecture.md)
- 実装計画: [`implementation-plan.md`](implementation-plan.md)

本記録の成功は、Milestone 2 の built-in camera preview と lifecycle が現在の
技術契約どおり動くことを示す。要求ゲート、設計ゲート、permission UX、最終画面設計、
または AC-001 全体を通過したことは示さない。

## 検証対象

- 内蔵 camera の選択と `AVCaptureSession` による live preview
- library reconciliation 成功後だけ camera を開始する application 境界
- starting、running、paused、stopped などの transient camera state
- pause、resume、stop、restart の camera resource lifecycle
- 実映像と camera / live-capture 状態を表示する SwiftUI executable
- camera 導入後の統合状態における SwiftPM test と debug / release build

## 実装履歴

| Commit | 内容 |
| --- | --- |
| `f9375c6` | built-in camera preview と preview lifecycle を追加 |
| `3586c69` | camera preview を一ページ自動撮影の application flow へ統合 |
| `9b2c95d` | 現在の一ページ flow で使用する provisional profile を調整 |

実機確認は後者の統合状態で行った。したがって、Milestone 2 単体だけでなく、
後続 flow を接続した現在の executable でも preview lifecycle が維持されることを
確認している。

## 実行環境

| 項目 | 実値 |
| --- | --- |
| Swift / SwiftPM | 6.2 |
| Xcode | 26.0.1 |
| host | macOS 26.5、build `25F71`、arm64 |
| camera device | `MacBook Airのカメラ` |
| active camera format | 1920 x 1080、15–30 fps |
| branch | `feat/camera-preview` |
| manual test library | `CFFIXED_USER_HOME` で隔離した fresh library |

実機確認では既存利用者データと分離するため、`CFFIXED_USER_HOME` を一時的な home
として指定した。既定の
`~/Library/Application Support/PaperBook` にある database は、現在の実装より新しい
schema として安全側に拒否され、変更されなかった。

## 自動検証結果

| 検証 | 期待値 | 結果 |
| --- | --- | --- |
| `swift test --enable-code-coverage` | camera を含む全 test が成功する | 成功、64 tests / 12 suites |
| `swift build` | debug executable を生成できる | 成功 |
| `swift build -c release` | release executable を生成できる | 成功 |

64 test には、authorization decision、camera lifecycle、frame delivery interval、
photo request tracking、camera state contract、application と persistence の統合検証を
含む。実 camera device や permission prompt 自体は自動 test では代替していない。

## 実機確認結果

| 操作・観測 | 期待値 | 結果 |
| --- | --- | --- |
| fresh library で app を起動 | 内蔵 camera の実映像が表示される | 成功 |
| running 中の状態表示 | camera と解析状態を虚偽なく表示する | `Camera live` と `Looking for a document` を確認 |
| pause / resume | 映像と session lifecycle が停止・再開する | 成功 |
| stop / restart | camera resource を停止し、再度開始できる | 成功 |
| 最初の live frame 後に SQLite を read-only で確認 | 一ページ flow の session だけがあり、撮影成果物はない | session 1、page 0、artifact 0、pending 0 |
| restart 後に SQLite を read-only で確認 | 不要な session を増やさない | session 1 のまま |
| 資料がない camera view を継続 | 自動撮影を誤発火しない | page、artifact、pending は作成されなかった |

この実機環境では camera に印刷資料を置いていない。最後の結果は「資料なし」の経路で
誤撮影しなかったことだけを示し、資料検出や自動撮影の実機成立性は示さない。

## 要求 traceability の判定

| 対象 | 今回確認した範囲 | 判定 |
| --- | --- | --- |
| FR-001 | 内蔵 camera の選択、live preview、pause / resume / stop / restart | preview 基盤を実機検証 |
| FR-002 | camera running と資料探索中の状態を UI に表示 | preview 状態の基盤を実機検証 |
| FR-011、NFR-001 | library ready 後だけ camera を開始し、既存の新しい schema を変更しない | 起動境界を実機検証 |
| AC-001 | 内蔵 camera の映像と開始状態を確認できる | preview 部分を検証 |

AC-001 が含む最終 session UX、permission の全分岐、自動撮影 readiness は今回の
検証対象外であり、受け入れ条件全体への適合判定ではない。

## 未検証範囲と残課題

- fresh permission prompt、denied、restricted の各状態は実機で再実行していない。
- camera interruption、runtime error、device disconnect は実機で発生させていない。
- preview aspect、crop、mirroring、window layout の製品 UX は確定していない。
- permission prompt の最終タイミングと文言は確定していない。
- 印刷資料の移動、安定、実静止画撮影、保存画像の可読性、同一資料の無再撮影は
  [`automatic-capture-validation.md`](automatic-capture-validation.md) の未実施
  manual gate である。

## 結論

Milestone 2 は、SwiftPM executable で内蔵 camera の実映像を表示し、library ready
境界と pause / resume / stop / restart を含む preview lifecycle を動かす実装として
成立している。実機確認を含む今回の範囲は成功したが、要求ゲートと設計ゲートは
未通過のままである。

## Milestone 4 カメラ入力の検証対象

Milestone 2 の built-in camera 検証履歴は上記のまま保持する。後続スライスでは、
内蔵カメラと iPhone Continuity Camera だけを候補にし、一般の外付け Web カメラを
除外する device policy、明示選択、選択中 device、frame 待ち・blank・受信中の
signal 表示を検証する。実行結果は最終の実機検証後に追記する。
