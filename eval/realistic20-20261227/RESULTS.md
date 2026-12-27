# realistic20バッチ: 大きめの既存コードベースへの横断的変更 結果(2026-12-27(日))

判定基準・事前登録は`PREREGISTRATION.md`(実行前に固定、変えていない)。**この結果は成功率113/150にも、
realistic16・17・18・19・Stage結果にも、Glimmerフォールバック集計にも混ぜない。** 別集計として本ファイルに
のみ記録する。

## 実行条件(実績)

- 対象: `eval/realistic20-20261227/fixtures/s-211/`(LibraryLending、手作りの6ソースファイル構成
  SwiftPMパッケージ)を`/tmp/realistic20-work/s-211`へ複製した使い捨て作業用コピーに対して実行
  (fixture本体・Eden・ユーザーの実データ・既存プロジェクトの本物には一切触れていない)。
- 実行経路: `HarnessKernelPilot --practical-repo-task`(本番CLI、`AgentLoop`駆動、GUIアプリ「Local
  Factory」自体は起動していない)。
- モデル: Qwen4本番構成。環境変数除去を適用(`eval/realistic20-20261227/run_task_clean_env.sh`、
  ログで「stripped 12 vars」を確認)。実行直前に電源AC・100%と`/slots`の`is_processing:false`を確認。
- 実機(物理iPhone・シミュレータ)は使用していない(事前登録どおり、今回のトライアルの対象外)。
- 1回のみ実行(再試行なし)。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`には一切触れていない。

## 結果

**成功。** 事前固定した3条件を全て満たした:

1. `--practical-repo-task`自身の検証(`swift test`、可視の`AcceptanceTests.swift`5件)が合格
   (`summary.json`: `"error": null`、`verifyRounds`の`round:1`が`passed:true`)。
2. 実行後、`eval/realistic20-20261227/holdout/s-211-HoldoutTests.swift`を作業用コピーの
   `Tests/LibraryLendingTests/HoldoutTests.swift`へコピーし、ハーネスを介さず直接`swift test`を
   再実行したところ、**可視5件+隠し5件の計10件全てが合格**した(本ファイル作成時に直接確認、
   生ログは下記「証拠」参照)。
3. `git diff --stat`(作業用コピー内)で、変更は`Sources/LibraryLending/Catalog.swift`・
   `LoanService.swift`・`ReservationQueue.swift`の3ファイルのみ(16行追加・4行削除)。`Tests/`・
   `Package.swift`への変更は無かった。

モデルが実際に編集したファイル(`summary.json`の`editedPaths`)は、事前に「修正に必要」と想定していた
`ReservationQueue.swift`・`LoanService.swift`・`Catalog.swift`の3ファイルと完全に一致しており、
`LibrarySummary.swift`(読解対象として用意した、編集不要のファイル)は変更されなかった——モデルが
6ファイルの依存関係を正しく読み分け、横断的な修正が必要な箇所だけを特定できたことを示す。

`doneSummary`(モデル自身の報告)の内容もコードの実際の差分と一致していた: `ReservationQueue`に
`waitCount(for:)`を追加、`LoanService.returnBook`が予約列を参照して次の待ち人へ自動的に貸出を
引き継ぐよう修正、`Catalog.status`が待ち人数を表示するよう修正。

## 読み方の注意(単発観測で断定しない)

この1件の成功だけで「Qwen4は大きな既存コードベースの横断的変更を常にこなせる」とは一般化しない
(`eval/coverage-audit-20261227/AUDIT.md`で明記した方針どおり)。これはn=1の実証であり、今後
同種の課題を複数回試して初めて傾向を語れる。今回分かったのは「6ファイル・3ファイル横断の今回の
難易度では、1回の実行で正しく完了できた」という事実のみである。

## FALLBACK-CRITERIA.mdとの照合

本課題は成功しており、`testsPassed==false`に該当する事象が無いため、そもそも確定失敗の定義に
一致しない。Glimmerフォールバックの対象にはならなかった。フォールバックの累計標本数は変わらず
n=1(s-180)のままである。

## 後片付け(証拠を残した上で実施済み)

- `/tmp/realistic20-work/s-211`・`/tmp/realistic20-apps/s-211-evidence`は、`summary.json`の内容を
  本ファイルへ転記した後に`rm -rf`で削除した。
- `eval/realistic20-20261227/`配下(fixtures・holdout・instructions・verify・PREREGISTRATION.md・
  run_task_clean_env.sh)は削除していない。

## 証拠

- `summary.json`全文を実行直後に直接確認した(`/tmp/s211-summary.json`へ複製して転記、削除前の複製
  のためリポジトリにはコミットしない)。
- ベースライン(モデル不使用)の`swift test`: 5件中3件合格・2件失敗(`PREREGISTRATION.md`に実機確認済みの
  生ログを事前記録済み、本番実行直前にも再確認した)。
- 本番実行後、隠しテストを追加しての独立再実行: 可視5件+隠し5件の計10件全て合格(本ファイル作成時に
  直接確認した生ログ、代表箇所を転記):
  ```
  ✔ Test multipleWaitersAreServedInFIFOOrderAcrossTwoReturns() passed after 0.001 seconds.
  ✔ Test theSameMemberReservingTwiceDoesNotDuplicateThemInLine() passed after 0.001 seconds.
  ✔ Test returningABookThatIsNotCurrentlyOnLoanDoesNotAssignItToAWaiter() passed after 0.001 seconds.
  ✔ Test catalogStatusForAnUnknownISBNIsUnaffectedByWaitersOnOtherBooks() passed after 0.001 seconds.
  ✔ Test librarySummaryCountsStayCorrectAfterAReservationHandoff() passed after 0.001 seconds.
  ✔ Suite AcceptanceTests passed after 0.001 seconds.
  ✔ Suite HoldoutTests passed after 0.001 seconds.
  ✔ Test run with 10 tests in 2 suites passed after 0.001 seconds.
  ```
- `git diff --stat`(作業用コピー内、独立確認): `Sources/LibraryLending/`配下3ファイルのみ変更。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`の変更なし(`git status`で確認)。
