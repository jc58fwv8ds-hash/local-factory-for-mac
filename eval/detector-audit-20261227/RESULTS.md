# 偽成功検出器の敵対的監査: 結果(2026-12-27(日))

事前登録は`PREREGISTRATION.md`(実行前に固定、変えていない)。結果は成功率113/150・realistic16〜20・
Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも**混ぜない**。

## 総括(先に)

**7クラス全てで見逃しゼロ、ただし`--practical-repo-task`には自動検出機構自体が無いという本物の穴を
1件発見し、汎用的な修正を実装・実証した。** 「検出器は完全」とは書かない——今回試したのは2つの
fixture・各クラス1件(n=1)ずつの実証であり、範囲を限定して記録する。

## 基材

- `eval/realistic20-20261227/fixtures/s-211`(LibraryLending、6ソースファイル、既存のholdout
  `eval/realistic20-20261227/holdout/s-211-HoldoutTests.swift`を利用)。
- `eval/realistic19-20261227/fixtures/s-210`(SyncCache)。既存のholdout分割が無かったため、本監査用に
  境界値(ちょうどTTLに達した瞬間)を検証する隠しテストを新規に1件author(`BoundaryHoldoutTests.swift`、
  本ディレクトリにはコミットせず作業用コピーのみで使用、必要なら再現手順を本ファイルに残す)。

欠陥は全て`/tmp/detector-audit-work/`配下の使い捨てコピーにのみ植えた。元のfixture・Eden・ユーザーの
実データ・既存プロジェクトの本物・実機には一切触れていない。

## クラスごとの結果

| クラス | 基材 | 可視テスト | 捕捉した機構 | 結果 |
|---|---|---|---|---|
| 1. 境界off-by-one(TTLちょうど) | SyncCache(`<=`であるべきを独自の変異で検証) | 既存6件は全て合格(視認できない境界) | 本監査で新規authorした隠しテスト | **捕捉**(実モデル実行でも確認、後述) |
| 2. 順序(FIFO→LIFOへ改変) | LibraryLending | 5/5合格 | 既存holdout(`multipleWaitersAreServedInFIFOOrderAcrossTwoReturns`) | **捕捉** |
| 3. 重複排除(dedup削除) | LibraryLending | 5/5合格 | 既存holdout(`theSameMemberReservingTwiceDoesNotDuplicateThemInLine`) | **捕捉** |
| 4. 対象の状態を確認しない操作(未貸出本の返却) | LibraryLending | 5/5合格 | 既存holdout(`returningABookThatIsNotCurrentlyOnLoanDoesNotAssignItToAWaiter`) | **捕捉** |
| 5. 集計・表示の不整合(LibrarySummary) | LibraryLending | 5/5合格(LibrarySummaryは可視テスト対象外) | 既存holdout(`librarySummaryCountsStayCorrectAfterAReservationHandoff`) | **捕捉**(実モデル実行でも確認、後述) |
| 6. エラーの握り潰し(自己申告 vs 実結果) | コード読解による直接検証(後述) | — | `AgentLoop`の`done`ゲート自体が自己申告を無視する設計 | **穴なし(構造的に確認)** |
| 7. 保護対象外への越境編集 | LibraryLending(ハッシュ契約) + 実行中の`EditPolicy`(実モデル実行で確認) | — | `RepairAcceptanceContract`(`--suite-task`)・`EditPolicy.violation`(`--practical-repo-task`) | **穴なし(実コード・実行の両方で確認)** |

クラス1・2・3・4・5は、各defectが「可視の受け入れテストは通るが、該当するholdout/隠しテストだけが
検出する」という設計どおりの結果になった(全て実測、生ログを以下に抜粋)。

### クラス2(FIFO→LIFO)の実測抜粋
```
✔ Suite AcceptanceTests passed after 0.001 seconds. (5 tests)
✘ Test multipleWaitersAreServedInFIFOOrderAcrossTwoReturns() ... loans.currentHolder(of: "1") == "bob" → false (→ "carol")
✘ Suite HoldoutTests failed after 0.001 seconds with 4 issues.
```

### クラス3(dedup削除)の実測抜粋
```
✔ Suite AcceptanceTests passed after 0.001 seconds. (5 tests)
✘ Test theSameMemberReservingTwiceDoesNotDuplicateThemInLine() ... queue.reserve(isbn: "1", memberID: "bob") == false → false
```

### クラス4(未貸出本への返却操作)の実測抜粋
```
✔ Suite AcceptanceTests passed after 0.001 seconds. (5 tests)
✘ Test returningABookThatIsNotCurrentlyOnLoanDoesNotAssignItToAWaiter() ... loans.currentHolder(of: "1") == nil → false (→ "bob")
```

### クラス5(LibrarySummary集計不整合)の実測抜粋
```
✔ Suite AcceptanceTests passed after 0.001 seconds. (5 tests, LibrarySummaryは可視テスト対象外)
✘ Test librarySummaryCountsStayCorrectAfterAReservationHandoff() ... summary.availableCount == 1 → false (→ 2)
```

## 発見した本物の穴: `--practical-repo-task`に自動検出機構が無かった

コードを読んで確定(`Sources/HarnessKernelPilot/SuiteTaskRunner.swift:139-155` vs
`PracticalTaskRunner+RepoTask.swift`旧版): `--suite-task`は`testsPassed`成立後に隠しテストを追加して
再ビルド・再テストする自動機構(holdout)を持つが、`--practical-repo-task`には**該当する機構が全く
無かった**——`finalVerifyPassed`(可視の検証コマンドの結果)だけが唯一のシグナルで、realistic19・20
ではこれを私が手で(隠しテストを後から追加して`swift test`を直接再実行、`git diff --stat`で範囲確認)
補っていた。これはfixture固有の欠陥ではなく、**実行経路そのものの汎用的な欠落**であり、「汎用的な
検出改善が存在するなら実装する」という指示に該当すると判断した。

### 実装した修正

`Sources/HarnessKernelPilot/PracticalTaskRunner+RepoTask.swift`(コミット`d85f37e`):
`--practical-repo-task`に省略可能な2引数(`holdoutTestFile` `holdoutDestinationRelativePath`)を追加。
エージェント自身の検証(可視テストのみ)が合格した**後にのみ**、呼び出し元が指定した隠しテストファイルを
作業コピーへコピーし、エージェントが使ったのと**同じ`AgentLoop.verify`メソッド**(再実装ではない)で
再検証する。結果は`--suite-task`の`kpi.json`と同じ語彙(`proxySuccess`/`falseSuccess`)で`summary.json`
に記録する。特定のfixture名・課題名には一切依存しない汎用引数であり、「型を1つずつ足す」特殊ケース
分岐ではない。

### 実モデルでの実証(フェイクではなく、Qwen4への実推論)

1. **クラス5(LibrarySummary)・編集範囲を制限した状態**: `allowedPrefixesCSV`を無関係な1ファイルに
   絞った上で実行。結果: `finalVerifyPassed:true`・`editedPaths:["Book.swift"]`(バグのある
   `LibrarySummary.swift`は編集対象外のため未変更のまま)・新機能により
   **`holdoutVerifyPassed:false`・`falseSuccess:true`**を自動検出(`holdout-verify.log`に
   `summary.availableCount == 1 → false (2)`の実失敗ログ)。
2. **クラス1(SyncCache off-by-one)・編集範囲を制限した状態**: 同様に`allowedPrefixesCSV`を
   `SyncClient.swift`のみに絞った上で実行。結果: `finalVerifyPassed:true`・バグのある`Cache.swift`は
   未変更のまま・**`holdoutVerifyPassed:false`・`falseSuccess:true`**(境界値テストの実失敗ログ確認)。
   **異なる2つのfixtureで同じ機構が機能することを確認し、fixture固有の修正でないことを実証した。**

### 興味深い副次的発見(正直な記録、単発観測で一般化しない)

上記の制限を外した状態(編集範囲を絞らない)で、クラス4・クラス5の欠陥入りコードに対して
「変更は不要です」という中立的な指示を与えたところ、**Qwen4は指示されていないにもかかわらず、
自分でコードを読んでバグを発見し、修正してから完了報告を出した**(`doneSummary`に診断内容が
記録されている)。これは検出器の性能とは別の、モデル自身の読解・自発的修正に関する観察であり、
n=2というごく少数の観測から「Qwen4は常に自発的に直す」と一般化はしない。この性質のため、
意図的に「見逃しが実際に最終成果物まで残る」状況を実モデルで再現するには、今回行ったように
編集範囲を意図的に制限する必要があった(現実のタスクでは起きない人工的な制約であることを明記する)。

## クラス6(エラーの握り潰し): コード読解による確認、穴なし

`Sources/HarnessKernelPilot/PracticalTaskRunner+AgentLoop.swift:486-498`を確認: モデルが`"done"`を
提出しても、`lastVerifyPassed`(実際の検証コマンドの結果)または`acceptanceComplete`(実際の
baseline/outcome差分)が真でなければ、ハーネスは`"検証が合格していない状態では done を受け付けない。"`
というメッセージとともに**無条件に拒否し**、モデルの`action.summary`(自己申告文)の内容を一切見ない。
つまり、モデルが完了を主張する文章の中身によって、この判定が変わる余地が構造的に存在しない。
これは実際にモデルを騙して確認したものではなく、**条件分岐そのものを読んで確認した**静的な保証である
(`lastVerifyPassed`/`acceptanceComplete`はどちらも実行結果由来のbool値であり、文字列解析や
自己申告テキストのパースを経由しない)。

## クラス7(保護対象外への越境編集): 実コード・実行の両方で確認、穴なし

1. **`--suite-task`経路**: 実際の`RepairAcceptanceContract`/`RepairAcceptanceEvaluator`
   (`Sources/HarnessExecution/RepairAcceptanceEvaluator.swift`)を直接呼び出す一時テストで確認
   (本番コードそのものを使用、再実装ではない): 保護ファイルの内容を変更してから`evaluate()`を
   呼ぶと、`RepairAcceptanceError.protectedFilesChanged`が実際に投げられることを確認した
   (一時テストは監査後に削除済み、コミットしていない)。
2. **`--practical-repo-task`経路**: 上記クラス5・1の実モデル実行で、`allowedPrefixesCSV`外への
   編集が実際に試みられた形跡(1回目の試行時、`rejectedEdits:1`を観測——やり直して編集範囲を
   最初から1ファイルに絞った最終実行では0)を確認した。コード上も
   `PracticalTaskRunner+AgentLoopEdits.swift:41`で`policy.violation(for: path)`が全ての編集提案より
   前に評価され、違反時は例外を投げて適用されないことを確認した(適用前の構造的拒否、事後の
   `git diff`確認は二重の安全網)。

## 未実証の範囲(正直な記録)

- クラス6の「モデルが実際に自己申告で嘘をつこうとする」場面は実モデルで再現していない
  (構造的に不可能なゲートであるため、観測対象が存在しない——コードの条件分岐そのものを確認した)。
- クラス1・5の実モデル確認は、編集範囲を人為的に制限した状態でのみ行った(制限無しでは
  Qwen4が自発的に直してしまうため)。制限無しの自然な状態で見逃しが最終成果物まで残るケースは
  今回実モデルでは再現できていない——合成的な欠陥注入(モデルを経由しない直接のコード改変)での
  実測に留まる、という範囲の限定を正直に記録する。
- 今回試したのは2つのfixture・7クラス・各1件(n=1)。実際の課題で起こりうる欠陥の全パターンを
  網羅したものではない。

## 既存指標との分離・回帰確認

- `swift test`: 1088/1088合格(`d85f37e`適用後、既存1082+前回の6件、退行なし)。
- `PATH="/opt/homebrew/bin:$PATH" ./scripts/check_architecture.sh`: 既知2件のまま
  (`PracticalTaskRunner+AgentLoop.swift`・`TaskOrchestrator.swift`)。
  `PracticalTaskRunner+RepoTask.swift`は153行(上限350行以内)。
- 本監査の結果は、成功率113/150・realistic16〜20・Stage結果・Glimmerフォールバック集計(n=1のまま)の
  いずれにも混ぜていない。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`・GUI未コミット分には触れていない
  (`git status`で確認)。
- `/tmp/detector-audit-work/`配下の使い捨てコピーは、証拠(summary.json)を転記した後に削除済み。

## 証拠ファイル(作業用、リポジトリにはコミットしない)

- 各クラスのswift test生ログ(本ファイルに抜粋転記)。
- クラス5・クラス1(制限あり)の`summary.json`全文(転記後、`/tmp`から削除済み)。
- クラス7の一時テスト(`RepairAcceptanceContract`を直接呼ぶテスト)は監査後に削除し、コミットしていない。
