# PaperBook Milestone 1 検証記録

## 文書情報

- 実施日: 2026-07-27
- 対象: Milestone 1 — Library bootstrap と元写真の durable commit
- 実装 commit: `6c51dff`
- 状態: 自動検証成功
- 要求の正本: [`spec.md`](spec.md)
- 設計の正本: [`architecture.md`](architecture.md)
- 実装計画: [`implementation-plan.md`](implementation-plan.md)

本記録の成功は、Milestone 1 の実装単位が現在の技術契約どおり動くことを示す。
要求ゲート、設計ゲート、未決の品質基準、または製品全体の受け入れを通過したことは
示さない。

## 検証対象

- SwiftPM の target と product graph
- framework 非依存の domain ID と versioned `ArtifactMetadata`
- GRDB migration、database 設定、integrity check、repository
- 元写真の staging、同期、hash 検証、非上書き publish、DB 確定
- pending commit、確定済み artifact、DB 未参照 file の起動時照合
- 実 library 状態を表示する最小 SwiftUI executable の build

## 実行環境

| 項目 | 実値 |
| --- | --- |
| Swift / SwiftPM | 6.2 |
| Xcode | 26.0.1 |
| macOS SDK | 26.0 |
| host | macOS 26.5、arm64 |
| release binary | Mach-O arm64 |
| deployment target | macOS 26.0 |

release binary の `LC_BUILD_VERSION` でも minimum macOS 26.0、SDK 26.0 を確認した。

## 実行結果

| 検証 | 期待値 | 結果 |
| --- | --- | --- |
| `swift package show-dependencies --format json` | GRDB 7.11.1 だけを解決する | 成功 |
| `swiftformat --lint --swift-version 6.2 Package.swift Sources Tests` | format 差分なし | 成功、21 files 中 0 files |
| `swiftlint lint Sources Tests Package.swift` | serious violation なし | exit 0、serious 0 |
| `prek run --all-files` | repository の全 5 hook が成功する | 成功 |
| `swift test --enable-code-coverage` | 全 test が成功する | 成功、18/18 |
| `swift build` | debug executable を生成できる | 成功 |
| `swift build -c release` | release executable を生成できる | 成功 |
| `nlx rumdl check --fix README.md docs/*.md` | Markdown violation なし | 成功 |
| `git diff --check` | whitespace error なし | 成功 |
| project file scan | `.xcodeproj`、`.xcworkspace`、`project.pbxproj` がない | 成功 |
| dependency / source scan | 禁止技術と追加 dependency がない | 成功 |
| domain import scan | Foundation 以外の framework が domain に入らない | 成功 |

`Package.swift` は GRDB を exact `7.11.1` とし、`Package.resolved`、SwiftPM の
workspace state、依存 graph は revision
`b83108d10f42680d78f23fe4d4d80fc88dab3212` で一致した。他の外部 dependency はない。

SwiftLint の warning は 18 件で、SwiftFormat と既定 `trailing_comma` rule の競合、
actor と integration test の長さに関する非 fatal warning である。repository 標準 hook は
成功しており、serious violation はない。rule 設定は本マイルストーンで変更していない。

## 自動 test の証拠

18 test で次を確認した。

- typed ID の安定した lowercase UUID encoding
- millisecond precision の deterministic canonical JSON round-trip
- 未知の `ArtifactMetadata.schemaVersion` の拒否
- fresh database migration、WAL、`synchronous=FULL`、foreign keys、writer と reader の
  5 秒 busy timeout
- database close 後の再 open と、新しい migration identifier を持つ DB の拒否
- 元写真 file、Page、Artifact、capture sequence、SHA-256、byte 数の一致
- duplicate capture sequence と既存 final path の非上書き
- 空 input、file 作成前の write failure、partial write failure
- valid staging、valid published final、mismatched final、mismatched staging の
  close → reopen 後の照合
- mismatched final と valid staging が共存する場合の隔離と確定再開
- DB 確定済み artifact の欠落検出と `needsReview`
- `Artifacts` と `Staging` にある DB 未参照 file の `Recovery` 隔離

test bundle に link される first-party domain と persistence の LLVM line coverage は
`1693/1868`、90.63% だった。coverage threshold は設定しておらず、この値を要求適合の
判定には使用しない。SwiftUI executable は test bundle に link されないため、この値に
含まれない。

## 要求 traceability の判定

| 対象 | 今回確認した範囲 | 判定 |
| --- | --- | --- |
| FR-005、NFR-001、AC-003 | 元写真を非上書きで durable commit し、DB 確定後だけ結果を返す | 基盤を検証 |
| FR-009、AC-007 | capture sequence を DB で一意にし、再 open 後も順序を保持する | 基盤を検証 |
| FR-010、NFR-002、AC-012 | version、hash、相対 path、provenance 用 ID を保持する | 元写真 metadata の基盤を検証 |
| FR-011、NFR-006、AC-010 | migration、integrity check、pending / artifact / untracked file 照合 | 起動時復旧の基盤を検証 |
| AC-011 | write failure を成功通知せず、安全側の状態を保持する | store 境界の基盤を検証 |

いずれも、実 camera、実資料、異常終了 fixture、利用者操作を含む受け入れ条件全体への
適合判定ではない。

## 未検証範囲と残課題

- `LibraryRuntime` の Application Support bootstrap、`LibraryViewModel`、SwiftUI state は
  build 済みだが、自動 test と手動 UI 検証を実施していない。
- test の encoded bytes は永続化 protocol 用であり、有効な JPEG / HEIC ではない。
  CameraService 導入時に実 image fixture と file type の入力契約を検証する。
- 実 process kill、実 disk-full、保存先切断、`quick_check` / `foreign_key_check` の
  異常系は未実施である。
- pending row に対応する staging と final が両方欠落する分岐、両方が valid な場合の
  duplicate staging 隔離分岐など、一部の error branch は未到達である。
- 起動時に不一致の pending file を見つけた場合、保全と状態表示までは行うが、
  推奨復旧操作と app 内からの retry / abandon / recheck は未実装である。
- quarantine 後の DB 確定にも失敗した場合、file は `Recovery` に残るが、その一回の
  source / recovery mapping を report へ引き継ぐ処理は未実装である。
- 想定外の nested directory と `Recovery` の retention は扱わない。
- v1 schema は元写真専用である。job と派生成果物へ進む前に、汎用 commit group、
  複数 output、producer relation の migration が必要である。

## 結論

Milestone 1 は、SwiftPM だけで build できる単一プロセスの macOS executable から、
GRDB と filesystem を使う元写真の durable commit / 起動時復旧までを結ぶ、
検証可能な最初の縦断実装として成立している。要求ゲートと設計ゲートは未通過のままである。
