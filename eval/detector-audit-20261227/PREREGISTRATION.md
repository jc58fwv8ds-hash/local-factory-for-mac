# 偽成功検出器の敵対的監査: 事前登録(2026-12-27)

`~/HANDOFF-factory-detector-audit-20261227.md`の指示に基づく。`eval/coverage-audit-20261227/AUDIT.md`
未測定軸6への対応。結果は成功率113/150・realistic16〜20・Stage結果・Glimmerフォールバック集計(n=1)の
いずれにも**混ぜない**。別集計として本ディレクトリに記録する。

## 1. 現行の検出機構(コードを読んで確定、推測で書かない)

### (A) holdoutテスト機構(`--suite-task`経路、realistic16〜18が使用)

`Sources/HarnessKernelPilot/SuiteTaskRunner.swift:139-155`で確定:

- `testsPassed`は`result.json`の`phase == "testsPassedRequirementVerificationPending"`から来る
  (モデルの最終選択済みコードが、見える`protectedTests`込みでビルド・テスト合格した場合のみ)。
- `testsPassed`が`true`の場合のみ、選択済みコードを別ディレクトリへコピーし、`task.holdoutTests`
  (モデルには見せていない隠しテストファイル)を書き込んでから改めてビルド・テストする
  (`SuiteTaskRunner.swift:142-146`)。終了コード0なら`holdout:"PASS"`、非0なら`"FAIL"`。
- `proxySuccess = testsPassed && holdout=="PASS"`、`falseSuccess = testsPassed && holdout=="FAIL"`
  (`SuiteTaskRunner.swift:154-155`)。**holdoutは、モデルが最終的に提出したコードそのものに対して
  実際に`swift test`相当を実行して判定している**(自己申告を信じていない)。

### (B) 保護対象ファイルの改変防止(`RepairAcceptanceContract`、`--suite-task`経路)

`Sources/HarnessExecution/RepairAcceptanceEvaluator.swift`で確定:

- 開始時に`protectedTests`に列挙された各ファイルの内容をSHA相当のハッシュで記録
  (`RepairAcceptanceContract.capture`、内容ベース、パス一致だけでなく実際の中身を見る)。
- 修復サイクルのたびに`checkProtectedFiles`で再ハッシュして一致を確認、不一致なら
  `RepairAcceptanceError.protectedFilesChanged`を投げる(`TaskOrchestrator.swift:357`)。
- さらに`IsolatedPackageExecution`(`TaskOrchestrator.swift:133`)に`protectedPaths`を渡しており、
  編集適用そのものが保護パスへの書き込みを**事前に**拒否する設計になっている(事後のハッシュ検査は
  その上の二重の安全網)。

### (C) 独立再検証(`--practical-repo-task`経路、realistic19・20で実施した手動手順)

realistic19・20では、ハーネス自身の検証(`verifyCommandsJSON`の実行結果、`summary.json`の`"error"`)
だけでなく、**実行後に自分で**: (1)隠しテストを作業用コピーへ追加して`swift test`を直接再実行、
(2)`git diff --stat`で変更が`allowedPrefixesCSV`の範囲内かを確認、(3)編集されたソースを直読して
指示文の要求と突き合わせる、の3点を行った(`eval/realistic19-20261227/RESULTS.md`・
`eval/realistic20-20261227/RESULTS.md`)。これは**人間(私)が毎回手で行っている**手順であり、
`--suite-task`の(A)(B)のような、ハーネス自身に組み込まれた自動機構ではない——`--practical-repo-task`
自体には、保護パスへの書き込みを拒否する`EditPolicy`(`PracticalTaskRunner.swift`の
`EditPolicy.violation(for:)`)はあるが、**隠しテストによる偽成功検出に相当する自動機構は無い**
(今回の監査で初めて明確になった区別)。

## 2. 欠陥クラスの採用/除外(理由付き)

監督指示にある7クラスを全て検討する。

| クラス | 採用 | 理由 |
|---|---|---|
| 境界のoff-by-one | 採用 | LibraryLendingの待ち人数・SyncCacheのTTL境界など、実際の課題で既出(realistic16 s-180も広義にはこれに近い)。 |
| 順序(FIFO等) | 採用 | LibraryLendingの予約順は明示的にFIFOを要求しており、LIFO/無秩序という「もっともらしい誤答」が構成しやすい。 |
| 重複排除 | 採用 | LibraryLendingの「同一人物の二重予約」はholdoutテストの1つであり、直接検証できる。 |
| 未知ID/存在しない対象への操作 | 採用 | LibraryLendingの「存在しないISBN」・SyncCacheの「存在しないキー」はどちらもholdout/acceptanceに既出。 |
| 集計・表示の不整合 | 採用 | LibraryLendingのLibrarySummary集計、SyncCacheのactiveCount/pendingSyncCountが対象になる。 |
| エラーの握り潰し(失敗を成功と報告) | 採用 | (C)の独立再検証という「人間の手順」自体が信頼できるかを問う、最も重要なクラス。自己申告(summary.json・doneSummary)と実際のテスト結果が食い違う状況を人工的に作り、独立再検証が本当にそれを見破れるかを確認する。 |
| 読み取り専用ファイルへの範囲外編集 | 採用 | (B)のハッシュ機構・`EditPolicy`が実際に機能するかをコード上で確認済みだが、今回は「もし検査自体を迂回する編集があったら」という視点で、git diffベースの手動検出(C)の限界を確認する。 |

7クラス全て採用する(除外なし)。基材はLibraryLending(realistic20)とSyncCache(realistic19
s-210)の2つを中心に使う(1つに閉じない、という指示どおり)。

## 3. 実行計画

- 使い捨てコピーのみに欠陥を植える: `/tmp/detector-audit-work/<class>-<fixture>/`。元の
  `eval/realistic19-20261227/fixtures/`・`eval/realistic20-20261227/fixtures/`は一切変更しない。
  Eden・ユーザーの実データ・既存プロジェクトの本物・実機には一切触れない。
- 各クラスについて、**モデルを使わず**私が直接「もっともらしい誤答」コードを書いて適用する
  (今回の目的は検出器の網羅性監査であり、モデル再現性の検証ではない——欠陥自体はモデルが
  実際に出しかねない自然な誤りの形にする)。
- 各欠陥について:
  1. 可視の受け入れテスト(`AcceptanceTests.swift`)が通るか(「もっともらしい」の必要条件)。
  2. holdoutテスト(LibraryLendingは`eval/realistic20-20261227/holdout/s-211-HoldoutTests.swift`、
     SyncCacheは別途用意する隠しテスト)が捕まえるか。
  3. `git diff --stat`相当の範囲確認で捕まるか(クラス7向け)。
  4. エラー握り潰しクラスは、意図的に「`swift test`の実exit codeは非0だが、`summary.json`の
     `doneSummary`/自己申告テキストは成功を主張する」という矛盾した状況を作り、(C)の独立再検証
     手順(実exit codeを自分で見る)が実際にそれを見抜くかを確認する。
  5. 結果(捕捉/見逃し)を実行結果(生ログ)付きで記録する。単発の結果から「検出器は堅牢/脆弱」と
     一般化しない——クラスごとに1件(n=1)の実証であることを明記する。
- 見逃しが見つかり、かつ汎用的な改善(特定のfixture名やISBN値に依存しない)が可能なら実装し、
  回帰テスト(`swift test`全体・`check_architecture.sh`既知2件のまま)を通してからコミット・push。
  汎用改善が無い見逃しは、特殊ケースを足さず「穴」として正直に記録する。
- 見逃しが無かった場合も「検出器は完全」とは書かず、試したクラス・件数・基材を明記した範囲限定の
  記述に留める。

## 4. 既存指標との分離(厳守)

本監査の結果は、成功率113/150・realistic16〜20・Stage結果・Glimmerフォールバック集計(n=1のまま)の
いずれにも混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`・GUI未コミット分には
触れない。
