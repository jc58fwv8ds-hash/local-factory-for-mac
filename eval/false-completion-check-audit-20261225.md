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
| MeasuredLookCheck | 93 | 2026-12-24 | あり | 検出器・**今回監査(2.1節)** |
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

**2026-12-25追記(監督判断)**: 両方言われたら合格扱いという挙動は、虚偽完了防止という検査の目的に反するとして、NO優先(不合格側)に修正した(`fc81ccd`)。`verdict()`は`MATCH:NO`を先にチェックし、回帰テストは`aReplyThatSaysBothIsNotAPass`として`false`を固定する形に更新。呼び出し元は`WorkspaceStore+MediaSteps.swift`の1箇所のみで影響範囲は狭く、全テスト・`HarnessCoreChecks`・アーキテクチャ検査とも問題なし。

未監査(費用対効果で保留): `request()`(プロンプト文字列のテンプレート、ロジックがなく変異の対象にならない)、`Outcome`列挙は既存テストで3ケースとも確認済みのため対象外。

## 2.1 専用テストがある検出器への拡張監査(2026-12-25追記、「次に危ないもの」優先)

専用テストが無い3件を監査し終えたのち、専用テストが既にある検出器のうち、実データ損失に関わる2件(いずれも2026-12-24由来)へ軽い抜き取り監査を拡張した。「専用テストあり」が完全なカバレッジを意味しないことを確認する目的。

### StoredDataCheck(専用テスト145行・11件)
`heir(of:among:)`(削除された項目の後継を型で探すロジック)に1通りの変異を試行。

| 変異 | 結果 |
|---|---|
| 型一致条件を外し、追加された項目の先頭を無条件に後継とする | **検出できず**(既存テストは「名前変更」の場面で追加項目が常に1件しかなく、型が違う複数の追加項目から選ぶ場面を一度も作っていなかった) |

回帰テスト`theHeirIsTheAddedItemOfTheSameTypeNotJustTheFirstOne`を新設(型の違う`note: String`を`hours: Int`より先に追加し、後継が型の一致する`hours`だけに正しく絞られることを確認)。生存→検出を確認。

### LostObjectChangeCheck(専用テスト60行・4件)
公開エントリポイント`diagnostics(rootURL:savedFiles:before:)`(本番コード`FileChangeAutopilot+StaticChecks.swift`から呼ばれる)自体には、**一件もテストがなかった**(既存4件は下位関数`findings`/`lenders`のみを直接呼んでいた)。「この実行が新しく作った分だけを報告する」ガードに1通りの変異を試行。

| 変異 | 結果 |
|---|---|
| 「前回より件数が増えた時だけ報告」ガードを無効化 | **検出できず**(公開エントリポイント自体が無テストのため当然生存) |

回帰テスト`diagnosticsOnlyReportsWhatThisRunAdded`を新設(保存対象外のファイルは報告しない、前から同じ個数あった場合は報告しない、この実行で新しく増えた場合は報告する、の3点を確認)。生存→検出を確認。

### UnreadInputCheck(専用テスト60行・6件、2026-12-25追記)
「`==`比較は代入ではない」の除外(`begins(#"\s*=(?!=)"#)`の`(?!=)`)に1通りの変異を試行。

| 変異 | 結果 |
|---|---|
| `(?!=)`否定先読みを外す | **検出できず**(既存テストは`note == ...`のような比較で読まれる場面を一度も作っていなかった) |

この変異は安全側(誤って「未使用」と過剰検出するだけで、虚偽完了の見逃しにはならない)だが、誤検出がFactoryに不要な「直し」をさせる形の副作用があるため、回帰テストを追加。`contentThatIsUsedIsLeftAlone`に`"if note == \"\" { return }\nsave(name, interval)"`を追加し、生存→検出を確認。

### UnopenedScreenCheck(専用テスト105行・6件、2026-12-25追記)
画面と認める条件(`isScreen`: dismiss・NavigationStack系・`.navigationTitle(`のいずれか)に1通りの変異を試行。

| 変異 | 結果 |
|---|---|
| `.navigationTitle(`の枝を外す | **検出できず**(既存テストは全てdismissかNavigationStackを持つ画面しか作っていなかった) |

回帰テスト`aScreenKnownOnlyByItsNavigationTitleIsFound`を新設(dismissもNavigationStackも持たず、`.navigationTitle(`だけで画面と認識される`DetailScreen`を作り、それが未接続として検出されることを確認)。生存→検出を確認。

### LostConfirmationCheck(専用テスト8件、2026-12-25追記、優先度リスト1件目)
削除ボタンの判定(`destructiveButtons`: `role: .destructive`または`role: ButtonRole.destructive`)に1通りの変異を試行。

| 変異 | 結果 |
|---|---|
| `(ButtonRole)?`の省略可能グループを外す | **検出できず**(既存テストは全て`.destructive`の短縮形のみで、`ButtonRole.destructive`という正式名を一度も書いていなかった) |

回帰テスト`theRoleWrittenOutInFullIsFoundTheSameWay`を新設(`role: ButtonRole.destructive`と正式名で書かれたスワイプの削除ボタンでも、確認ダイアログの消失が同じく検出されることを確認)。生存→検出を確認。このヘルパー(`SwiftOutline.destructiveButtons`)は`LostConfirmationCheck`からのみ呼ばれている(他に影響する検出器なし)。

### LookOnlyCheck(専用テスト7件、2026-12-25追記、優先度リスト1件目)
「見た目だけ」の起動条件(`isAsked`: 「見た目」「外観」「デザイン」のいずれか+「だけ」)に1通りの変異を試行。

| 変異 | 結果 |
|---|---|
| 「外観」「デザイン」の選択肢を外す | **検出できず**(既存テストは「見た目だけ」しか一度も試していなかった) |

回帰テスト`eachSynonymForTheLookTriggersTheCheck`を新設(「見た目だけ」「外観だけ」「デザインだけ」の3通りすべてで`isAsked`が真になることを確認)。生存→検出を確認。

### UnshownButtonShapeCheck(専用テスト7件、2026-12-25追記、優先度リスト1件目)
形を切る呼び出しの判定(`shape`: `RoundedRectangle`・`UnevenRoundedRectangle`・`Rectangle`・`ContainerRelativeShape`・`.rect`のいずれか)に1通りの変異を試行。

| 変異 | 結果 |
|---|---|
| `UnevenRoundedRectangle`・`ContainerRelativeShape`の選択肢を外す | **検出できず**(既存11パラメータは`Rectangle`・`.rect`・`cornerRadius`・`mask`は試していたが、この2つの図形は一度も試していなかった) |

既存の`aCutWithoutEffectIsFound`パラメータ化テストに2件追加(`UnevenRoundedRectangle(topLeadingRadius:)`・`ContainerRelativeShape()`)。生存→検出を確認。

### UnshownToolbarCheck(専用テスト10件、2026-12-25追記、優先度リスト1件目・完了)
画面として認める入れ物(`stacks`: `NavigationStack`・`NavigationView`・`NavigationSplitView`)に1通りの変異を試行。

| 変異 | 結果 |
|---|---|
| `NavigationSplitView`の選択肢を外す | **検出できず**(既存テストは`NavigationStack`・`NavigationView`のみで、`NavigationSplitView`を一度も試していなかった) |

既存の`wrappedOnEitherSideItIsShown`に`NavigationSplitView { AddPlantView() }`のケースを追加。生存→検出を確認。これで優先順位リスト1件目(2026-12-23由来の4件)を完了。

### MeasuredLookCheck(専用テスト2ファイル・93行本体、2026-12-25追記、未完分の完了)

2026-12-25の監督指示により、前回「読み込みのみで中断」した状態から再開し、変異監査を完了した。

| 変異 | 結果 |
|---|---|
| `left()`の`.prefix(8)`を`.prefix(80)`に緩める | **検出できず**(既存テストは1ファイルに8件を超える違反を作っておらず、上限の有無を一度も試していなかった) |
| `completed()`の同じ`.prefix(8)`を`.prefix(80)`に緩める | **検出できず**(同じ理由。`left()`とは別の呼び出し箇所で、計画から漏れた画面への指示文を組み立てる側) |

`MeasuredLookCheckTests.swift`に`aNinthRestIsNotNamedOnlyTheFirstEight`、`MeasuredLookPlanTests.swift`に`aLeftOutScreenNamesOnlyItsFirstEightRests`を追加。いずれも9件の重複しない`.bold()`違反を1ファイルに作り、9件目だけが文言に出ないことを確認する。生存→検出を確認済み。他の分岐(`rests()`のガード4条件、`#Preview`除去、行コメント除去、`isOnPicture`の複数行チェーン追跡、`isForOnePart`、`screens(besides:)`の`others`展開、8ファイル上限との別経路)は、`MeasuredLookCheckTests.swift`・`MeasuredLookPlanTests.swift`の既存テストで個別または組み合わせの形で既に反例が作られており、追加の変異は見送った。

## 3. 実測

- `swift test`(フィルタなし): 962 tests, 241 suites, 0 failures(新設8件+3パラメータ追加を含む。監査開始前は954件)
- `HarnessCoreChecks`: 全項目✓
- `./scripts/check_architecture.sh`: 22件指摘(既知基準どおり、今回の変更ファイルはどれも対象外)

**2026-12-25 コミット列後の最終一括確認**(`cdcc59e`時点、flag#2・#3解消コミットの後): `swift test` 962 tests/241 suites/0 failures、`HarnessCoreChecks` 全項目✓、`check_architecture.sh` 22件(内訳同一、新規指摘なし)。変異監査コミット群+Eden手順書の2件のドキュメント更新の後も、既存の既知22件から増減なしであることを確認した。

**2026-12-25 MeasuredLookCheck完了後の確認**: `swift test` 964 tests/241 suites/0 failures(本項目で新設2件を含む)、`HarnessCoreChecks` 全項目✓、`check_architecture.sh` 22件(内訳同一、新規指摘なし)。

## まとめ

専用テストが無く実インシデント由来の検出器3件(`BundledPromptCheck`・`PictureCheck`・`UncompiledFileCheck`)を全て変異監査した。加えて、専用テストあり検出器9件(`StoredDataCheck`・`LostObjectChangeCheck`・`UnreadInputCheck`・`UnopenedScreenCheck`・`LostConfirmationCheck`・`LookOnlyCheck`・`UnshownButtonShapeCheck`・`UnshownToolbarCheck`・`MeasuredLookCheck`)へ抜き取り監査を拡張し、優先度リストの1件目(2026-12-23由来4件)と、前回中断していた`MeasuredLookCheck`を完了した。計26通りの変異のうち15通りは既存テストが検出、11通りは生存(ギャップ)——いずれも回帰テストを新設して検出を確認済み(`PictureCheck`の1件は監督判断でNO優先・不合格側に確定)。インフラ4件は検出器ではないため対象外。残り11件(専用テストあり、今回未監査)への変異監査は未実施。

## 4. 残作業(未監査、優先度つき)

専用テストあり検出器9件への抜き取りで、「専用テストあり」でも実際にギャップが見つかる(`heir()`の型一致、公開エントリポイントそのものの無テスト、`==`比較の誤判定、`navigationTitle`単独での画面認識、`ButtonRole`正式名、見た目の同義語2件、`NavigationSplitView`、メッセージの8件上限2箇所)ことを確認した。以下、未監査の11件を同じ観点(データ損失・金銭/安全に近いもの優先)で並べる。着手は次工程の判断による。

1. `RequestCheck`・`LostFunctionCheck`(2026-12-24、330行・126行の専用テストで精読済み、変異は未実施): 優先度低(既に読み込みで深さを確認済みのため)
2. `BackgroundCallbackCheck`・`DuplicateLiteralKeyCheck`・`MissingResourceCheck`(2026-11-11/11-12): 未監査
3. `StepCheck`・`UnfinishedCodeCheck`・`TypeCheckTimeoutHints`(2026-11-16/11-17/11-23): 未監査

**2026-12-25 追記1**: 上記(当時12件)への変異監査再開は、監督から明示の指示があるまで行わない(「残り12件を続けて」は撤回済み、復活させない)方針のもと、Eden実手順書(`eval/real-use-20261223/EDEN-PROCEDURE-20261225.md`)の⚠️フラグのうちコード確認のみで解消できるもの(手順33・43の送信ボタン識別子と「書き込み先を選ぶ」シート再表示の有無、手順8の通知文言)の解消、およびEdenのlive実行①1aが手順4で停止した際の原因特定・手順書修正に充てた。詳細はそのファイル末尾「解消済み」節を参照。

**2026-12-25 追記2**: その後、監督から「MeasuredLookCheck監査の未完分など、既存計画の残りをEdenの①1a再実行と並行して優先順に進めてほしい」との明示指示があり、上記方針に基づき`MeasuredLookCheck`(旧項目1)のみを対象外とする例外として、その未完分の変異監査を完了した(上の「2. 変異監査」節参照)。残り11件(現行の1〜3)への拡張は、この指示の対象外であり、引き続き監督の明示指示を待つ。

**2026-12-25 追記3**: Edenの①1a・1b実行で実際に拾われた欠陥(`eval/real-use-20261223/RESULTS.md`5節)を受け、この監査の枠組みで新しい検出器`SharedIdentityCheck`(`Sources/HarnessCore/SharedIdentityCheck.swift`)を追加した。生成アプリの`Plant.swift`が`@Attribute(.unique) var note: String = ""`としていて、新しく作るたびに同じ既定値(空文字列)を持つ自由記述フィールドに一意制約を付けていた——2件目を作った時点でSwiftDataが1件目と同一視し、メモが別の植物に付く・植物が消える・古いデータが開けない、のいずれかが起きる。ビルドもテストも通るため、既存の検出器群と同じ「できました」の裏をかく欠陥。`isIdentifierName`(id/identifier/uuid系の名前は対象外)・`sharedDescription`(`""`・`0`・`0.0`・`false`・`[]`のような、新しいインスタンスがどれも同じになる既定値だけを対象)・`@Model`クラス限定、の3つの絞り込みそれぞれを変異させ、専用テスト(`Tests/HarnessAppTests/SharedIdentityCheckTests.swift`、7件)が生存→検出することを確認済み。`FileChangeAutopilot+StaticChecks.swift`の`staticFindings`に配線し、実行時にも効くようにした。もう一つの欠陥(`AddPlantSheet.swift`の`store.plants.first!`、挿入直後に先頭を拾って別オブジェクトに書く)は静的チェック化を見送り、行動検査としての設計を別途記録する(`RESULTS.md`参照)。

swift test: 971/242/0 failures(新設7件を含む)。HarnessCoreChecks: 全項目✓。check_architecture.sh: 22件、既知どおり変化なし。

**2026-12-25 追記4**: `RESULTS.md`5節で「静的チェック化を見送り」とした`.first!`挿入直後取得の欠陥について、監督から「プロンプト文言の追加だけで済ませず、機械判定で検出できる経路まで含めること」との指示があり、コードの形そのものを欠陥と断定するのではなく「リスクのある形があるのに、それを確かめるテストが1つも無いこと」だけを検出する設計で`NewRecordIdentityCheck`(`Sources/HarnessCore/NewRecordIdentityCheck.swift`)を追加した。`staticFindings`に配線し、同じ修理ループに乗る。検出条件: (1)戻り値を使わない`add`系呼び出しの直後に、同じ受け手の`.first!`/`.last!`/`[0]`で選び直したものを別の呼び出しへ渡している、(2)にもかかわらずプロジェクトの既存テストに、同じ作る関数を2回・狙う関数を異なる引数で2回・`#expect`/`XCTAssert`を2件以上含むテストが1つも無い。実際の欠陥形(`AddPlantSheet.swift`)で赤、直した形(戻り値を直接使う/2件作って見分けるテストを足す)で緑になることを確認し、検出器自身の4つの絞り込み(同じ受け手・作る関数2回・狙う引数2通り・確認2件以上)それぞれを変異させて専用テスト(10件)が生存→検出することも確認(2件は当初生存し、テストを追加して塞いだ)。詳細・数字は`RESULTS.md`5節参照。

swift test: 981/243/0 failures(新設10件を含む)。HarnessCoreChecks: 全項目✓。check_architecture.sh: 22件、既知どおり変化なし。

**2026-12-25 追記5**: `SharedIdentityCheck`・`NewRecordIdentityCheck`を、既存の生成プロジェクト群(`~/local-factory-evidence-20261224/accept`配下、Edenが作業中の`redo-3a`は除外)に実際に当てて誤報が出ないかを実測した。対象48プロジェクト(`after-*`・`before-*`・`redo-1a/1b/2/4a〜4d`・`var/v1〜v10`・`copy`・`mut/HarnessRemote`等)。

- `SharedIdentityCheck`: 4件、すべて`after-redo-1a`・`after-redo-1b`・`redo-1a`・`redo-1b`の`Models/Plant.swift:10`(①の実欠陥そのもの、1aとbは同一ソースのため重複)。他44プロジェクトでは0件——誤報なし。
- `NewRecordIdentityCheck`: 4件、同じ4プロジェクトの`Views/AddPlantSheet.swift:40`(同じ①の実欠陥)。他44プロジェクトでは0件——誤報なし。

両検出器とも、既知の実欠陥だけを正確に言い当て、それ以外では沈黙した。測定用の一時テスト(`Tests/HarnessAppTests/ZZAdHocFalsePositiveScan.swift`)はコミットしていない(使い捨てのため実行後に削除)。

**2026-12-25 追記6**: Eden②③④完了後の照合(`RESULTS.md`6〜7節)で確定した3件の判断のうち、③3aの所見を受けて`DirectStoreAccessCheck`(`Sources/HarnessCore/DirectStoreAccessCheck.swift`)を追加した。生成コードが`@Model`のSwiftDataストアを`sqlite3_open`で直接開き、`ALTER TABLE`等の変更系SQLを実行していた実例(③3a、`Plant.swift`+`Store.swift`)を、プロジェクトに`@Model`がある時だけ対象にする条件・`sqlite3_open`を同じファイルで呼んでいることの条件・変更系動詞(ALTER/UPDATE/DELETE/DROP/INSERT/CREATE/REPLACE)限定の3つで絞り込む設計にした。`Tests/HarnessAppTests/DirectStoreAccessCheckTests.swift`(8件)で実例の赤、正規の`SchemaMigrationPlan`形・読み取り専用文・SwiftData不使用プロジェクトでの緑を確認し、3つの絞り込みをそれぞれ変異させて生存→検出を確認(`sqlite3_open`の条件は当初の回帰テストで生存したため、同じファイル内に無い場合のテストを追加して塞いだ)。`FileChangeAutopilot+StaticChecks.swift`に配線済み。

swift test: 994/245/0 failures(新設8件を含む)。HarnessCoreChecks: 全項目✓。check_architecture.sh: 22件、既知どおり変化なし。

**2026-12-26追記(監督指示、複数生成の同時処理を入れる前提として完了)**: 4節「残作業」に挙げていた残り8件(`BackgroundCallbackCheck`・`DuplicateLiteralKeyCheck`・`MissingResourceCheck`・`StepCheck`・`UnfinishedCode`/`UnfinishedCodeCheck`・`TypeCheckTimeoutHints`)すべてに同じ方法(未検証の分岐を1つ変異→既存テストが生存することを確認→回帰テストを新設→変異を再適用して検出を確認→元に戻す)で変異監査を行った。

- `BackgroundCallbackCheck`: 閉じ括弧が次の行で開く場合、監視対象7語のうち4語、が未検証だった
- `DuplicateLiteralKeyCheck`: 同じ見出しが3回以上出た時の重複排除ガード、不釣り合いな`]`で深さが負にならない安全策、が未検証だった
- `MissingResourceCheck`: 該当する種類のファイルが1件も無い場合の文言、`Tests/`配下の除外、が未検証だった
- `UnfinishedCode`: 「対応していない」行が`return`で終わる場合(`}`のみ検証済みだった)、8件の上限(9件目の扱い、`MeasuredLookCheck`で見つけた上限バグと同じ型)、が未検証だった
- `UnfinishedCodeCheck`: `.swift`以外の保存ファイルを一切読まないガード、メッセージの`prefix(3)`切り詰め、が未検証だった
- `StepCheck`: `notYetNoted(in:)`が一度もテストされていなかった(対になる`unchangedFeedback`・`missingNoted`は検証済みなのに)。長いファイルで、頼まれたことにも変更にも出てこない関数しか無い場合の「先頭だけ」フォールバックも未検証だった
- `TypeCheckTimeoutHints`: 大文字型の値(`Type.member`、例: `DSCornerRadius.card`)の分岐が完全に未検証だった——この分岐はこのファイル自身のdocコメントが2026-12-23の発端インシデントとして挙げているものそのもの。見つからなかった時の一般的な助言文言も未検証だった

計18通りの変異すべてがギャップ(既存テストが生存)として確認され、回帰テスト20件を新設して検出を確認済み(コミット`34524b1`・`065dc70`)。`RequestCheck`・`LostFunctionCheck`(330行・126行の専用テストで精読済み)は、他の22件の検出器すべてで変異が見つかっているという実績を踏まえても、既存のテストの厚さに比して優先度は引き続き低いと判断し、今回も対象外とした。

`swift test`: 1012 tests/245 suites/0 failures。`HarnessCoreChecks`: 全項目✓。`check_architecture.sh`: 22件、既知どおり変化なし。

これで本監査文書4節の「残作業」はすべて完了した。残るのは`RequestCheck`・`LostFunctionCheck`のみで、優先度は低いまま。

DONE
