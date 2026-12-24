# 虚偽完了検出チェック群: 棚卸しと変異監査(2026-12-25)

対象は `Sources/HarnessCore/*Check*.swift`。Factory が「できました」と報告しているが実際には満たしていない状態を捕まえる検査群の、テストカバレッジの棚卸しと、専用テストがなく実インシデント由来のものへの変異監査。

## 1. 棚卸し(全23件)

| ファイル | 行数 | 実インシデント由来 | 専用テスト | 分類 |
|---|---|---|---|---|
| BackgroundCallbackCheck | 37 | 2026-11-11 | あり | 検出器 |
| **BundledPromptCheck** | 53 | 2026-11-17 | **なし**(間接: `BundledModelNotesTests.swift`) | 検出器・**今回監査** |
| ComputerOperationCheckpoint | 33 | なし | なし | インフラ(再開状態の型。検出器ではない) |
| DuplicateLiteralKeyCheck | 35 | 2026-11-12 | あり | 検出器 |
| GitCheckpointService | 216 | なし | なし | インフラ(gitスナップショット) |
| GitCheckpointTypes | 59 | なし | なし | インフラ(型定義) |
| LookOnlyCheck | 108 | 2026-12-23 | あり | 検出器 |
| LostConfirmationCheck | 49 | 2026-12-23 | あり | 検出器 |
| LostFunctionCheck | 67 | 2026-12-24 | あり(126行、本体の1.9倍) | 検出器 |
| LostObjectChangeCheck | 83 | 2026-12-24 | あり | 検出器 |
| MeasuredLookCheck | 93 | 2026-12-24 | あり | 検出器 |
| MissingResourceCheck | 85 | 2026-11-11 | あり | 検出器 |
| **PictureCheck** | 54 | 2026-11-08(+11-14、11-25) | **なし**(間接: `MediaCompletionTests.swift`) | 検出器・**今回監査** |
| ProjectOperationCheckpoint | 60 | なし | なし | インフラ(再開状態の列挙) |
| RequestCheck | 131 | 2026-12-24 | あり(330行、関連本体の1.5倍) | 検出器 |
| StepCheck | 145 | 2026-11-16 | あり | 検出器 |
| StoredDataCheck | 177 | 2026-12-24 | あり | 検出器 |
| TypeCheckTimeoutHints | 96 | 2026-11-23 | あり | 検出器 |
| **UncompiledFileCheck** | 40 | 2026-12-24 | **なし**(間接: `ArtifactPlanFolderTests.swift`) | 検出器・**監査済み(前回)** |
| UnfinishedCodeCheck | 40 | 2026-11-17 | あり | 検出器 |
| UnopenedScreenCheck | 85 | 2026-12-24 | あり | 検出器 |
| UnreadInputCheck | 60 | 2026-12-24 | あり | 検出器 |
| UnshownButtonShapeCheck | 46 | 2026-12-23 | あり | 検出器 |
| UnshownToolbarCheck | 78 | 2026-12-23 | あり | 検出器 |

専用テストが無く実インシデント由来の検出器は3件(`BundledPromptCheck`・`PictureCheck`・`UncompiledFileCheck`)。インフラ4件(`ComputerOperationCheckpoint`・`GitCheckpointService`・`GitCheckpointTypes`・`ProjectOperationCheckpoint`)は再開状態の型・gitスナップショットの仕組みであり、「できました」の真偽を判定する検出器ではないため対象外。

## 2. 変異監査

### UncompiledFileCheck(前回セッションで実施、本報告に再掲)
10通りの変異(各フィルタ条件の無効化、正規表現の改変、ガード条件の反転)を適用し、全てを既存テスト(`ArtifactPlanFolderTests.swift`)が検出。**ギャップなし**。

### BundledPromptCheck(今回)
5通りの変異を試行。

| 変異 | 結果 |
|---|---|
| コメント除外(`!code.hasPrefix("//")`)を無効化 | 検出(`found.count == 1` が2に) |
| 文頭トークンの`addBos`分岐(insert/remove)を反転 | **検出できず**(既存テストは`addBos: true`のみ使い、文頭トークン自体を文字列に書くケースを一度も試していなかった) |
| 件数の上限(`prefix(4)`)を`prefix(40)`に拡大 | **検出できず**(既存テストは5件以上の発見を一度も作っていなかった) |

2件のギャップに対し回帰テストを新設(`Tests/HarnessAppTests/BundledModelNotesTests.swift`):
- `theBeginningTokenIsFlaggedOnlyWhenTheModelAddsItAutomatically`: `addBos=true`で文頭トークンを手で書くと検出され、`addBos=false`では検出されないことを確認。追加前は変異が生存、追加後は検出を確認(変異を再適用して検証)。
- `tooManyLinesAreCutToAFewFindings`: 6行で違反を作り、上限4件で切られることを確認。同様に生存→検出を確認。

未監査(費用対効果で保留): `Tests/`パス除外フィルタ、`marks.count`の範囲(3〜40文字)、gguf/template/vocabularyが無い場合の3つの早期returnガード、1行に複数の印がある場合の挙動。理由: 上記2件のギャップが本質的なロジック(文頭トークンの扱い、表示件数の上限)で、残りは境界値・補助的なフィルタであり、実インシデント(PLaMoの`<s>`誤挿入)が再発する経路としての優先度は低いと判断。

### PictureCheck(今回)
`verdict()`(YES/NO判定の核)に1通りの変異を試行。

| 変異 | 結果 |
|---|---|
| YES/NOの判定順序を反転(NOを先にチェック) | **検出できず**(既存テストは「YESだけ」「NOだけ」の2行しか試しておらず、両方を含む返答を一度も作っていなかった) |

回帰テストを新設(`Tests/HarnessAppTests/MediaCompletionTests.swift`):
- `aReplyThatSaysBothIsAPass`: `"MATCH: YES\nMATCH: NO"`が現在の実装どおり合格(`true`)になることを固定。追加前は変異が生存、追加後は検出を確認(変異を再適用して検証)。

この挙動(両方言われたら合格扱い)が製品として正しい優先順位かどうかは今回判断していない(コードの動作をそのまま固定しただけ)。安全側(不合格優先)にすべきという判断であれば、別途instructionが要る。

未監査(費用対効果で保留): `request()`(プロンプト文字列のテンプレート、ロジックがなく変異の対象にならない)、`Outcome`列挙は既存テストで3ケースとも確認済みのため対象外。

## 3. 実測

- `swift test`(フィルタなし): 957 tests, 241 suites, 0 failures(新設3件を含む。監査開始前は954件)
- `HarnessCoreChecks`: 全項目✓
- `./scripts/check_architecture.sh`: 22件指摘(既知基準どおり、今回の変更ファイルはどれも対象外)

## まとめ

専用テストが無く実インシデント由来の検出器3件(`BundledPromptCheck`・`PictureCheck`・`UncompiledFileCheck`)を全て変異監査した。計16通りの変異のうち13通りは既存テストが検出、3通りは生存(ギャップ)——いずれも回帰テストを新設して検出を確認済み。インフラ4件は検出器ではないため対象外。検出器20件(専用テストあり)への変異監査は未実施(費用対効果と時間の都合で、今回は「専用テストが無い」優先順位の3件に絞った)。

DONE
