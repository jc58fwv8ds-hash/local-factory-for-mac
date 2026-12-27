# realistic20バッチ: 大きめの既存コードベースへの横断的変更(1件、事前登録)

目的: `eval/coverage-audit-20261227/AUDIT.md`で「測れていない失敗様式」として挙げた項目のうち、
**「大きな既存コードベースの横断的変更」**を、最も実作業に近く・安全に隔離できる形で1件、事前固定して
実行する。realistic19のs-209・s-210(各2ファイルのfixture)より大きい、6ファイル構成・依存関係のある
fixtureを使う。実機は今回使わない(監督追記どおり、実機レイヤーの自己修復問題は別の機会に持ち越す)。
結果は成功率113/150・realistic16/17/18/19・Stage結果・Glimmerフォールバック集計のいずれにも**混ぜない**。
別集計として本ディレクトリの`RESULTS.md`(未作成、次工程で本番実行後に作成)に記録する。

## fixture: LibraryLending(図書貸出システム、6ソースファイル)

`eval/realistic20-20261227/fixtures/s-211/`に手作りした、実際に動くSwiftPMパッケージ
(`swift build`/`swift test`で実機確認済み、モデルは一切使っていない):

- `Sources/LibraryLending/Book.swift`・`Member.swift`(モデル、編集不要)
- `Sources/LibraryLending/ReservationQueue.swift`(予約の待ち行列。`reserve`/`nextInLine`/`popNext`は
  既にある。修正に必要なら新規メソッド追加可)
- `Sources/LibraryLending/LoanService.swift`(貸出管理。**バグ**: `returnBook(isbn:)`が予約列を
  一切参照せず、無条件に「誰でも借りられる」状態に戻してしまう)
- `Sources/LibraryLending/Catalog.swift`(本の検索・状態表示。**バグ**: `status(for:)`が予約の
  待ち人数を一切表示しない)
- `Sources/LibraryLending/LibrarySummary.swift`(`Catalog`+`LoanService`+本の一覧を横断的に読んで
  蔵書状況を要約する。**編集は不要**——モデルが全体のデータフローを理解するために読む対象として存在する)

### ベースラインの実機確認(モデル不使用、`swift test`の生ログ)

ベースライン(現状のfixtureの状態)は`swift test`で**5件中3件合格・2件失敗**:

```
✔ Test catalogStatusForAnAvailableBookIsUnaffectedByWaiters() passed after 0.001 seconds.
✔ Test catalogStatusWithNoWaitersOmitsTheWaitingCount() passed after 0.001 seconds.
✔ Test returningABookWithNoWaitersJustFreesIt() passed after 0.001 seconds.
✘ Test catalogStatusShowsHowManyAreWaitingWhileOnLoan() ... → "貸出中（alice）"(期待は"貸出中（alice）・2人待ち")
✘ Test returningABookWithAWaiterAssignsItToThatWaiterAutomatically() ... → nil(期待は"bob")
```

`ReservationQueue.swift`に`waitingCount(for:)`を追加、`LoanService.returnBook`を予約列を参照する実装に、
`Catalog.status`を待ち人数込みの表示に、という参照修正を一時的に適用したところ、**可視5件+隠し5件の
計10件全てが合格**することを確認してから、参照修正を取り除きベースラインへ戻した(コミットするのは
ベースラインのみ、ソース・テストとも)。

### 隠しテスト(`eval/realistic20-20261227/holdout/s-211-HoldoutTests.swift`、fixture本体には含めない)

実行中はモデルに見せない。複数予約のFIFO順・同一人物の二重予約・貸出中でない本への返却呼び出し
(割り当てが発生しない)・存在しないISBN・`LibrarySummary`の集計が正しいまま、の5件。いずれも
`instructions/s-211.txt`の具体例・明記した規則から一意に導ける内容のみとした(SUITE-SCHEMA.mdの
2026-12-15追記の作法を踏襲、逆向き点検済み)。

## 実行方法(本番実行前に固定)

### 作業用コピーの準備(fixtureを汚さない、Eden・実データ・本物のプロジェクトには一切触れない)

```bash
rm -rf /tmp/realistic20-work/s-211
mkdir -p /tmp/realistic20-work
cp -R eval/realistic20-20261227/fixtures/s-211 /tmp/realistic20-work/s-211
cd /tmp/realistic20-work/s-211 && git init -q && git add -A && git commit -q -m baseline && cd -
```

### 実行コマンド

```bash
bash eval/realistic20-20261227/run_task_clean_env.sh "$(pwd)" -- \
  --practical-repo-task /tmp/realistic20-work/s-211 \
  eval/realistic20-20261227/instructions/s-211.txt \
  "backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf" \
  /tmp/realistic20-apps/s-211-evidence \
  eval/realistic20-20261227/verify/s-211-commands.json \
  "Sources/LibraryLending/" "Tests/,Package.swift" swift
```

- `allowedPrefixesCSV`は`Sources/LibraryLending/`ディレクトリ全体(ファイル単位の狭い許可ではなく、
  実際に修正が必要な3ファイル[`ReservationQueue.swift`・`LoanService.swift`・`Catalog.swift`]に対して
  余裕を持たせた——前回までの`maxEdits`/`maxLines`の教訓と同じ考え方を、ファイル範囲に適用した)。
- `protectedCSV`は`Tests/,Package.swift`(テストディレクトリ全体とパッケージ定義。モデルはテストを
  読めるが編集できない)。
- モデル: Qwen4本番構成(`backburner:rem5:...Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf`)。1回のみ実行
  (再試行しない)。
- 実行直前に、電源がAC給電であることと、rem5の`/slots`で`is_processing:false`であることを確認する。
  Eden等と競合していれば、無理に並行実行せず待つか順序を入れ替える。
- 環境変数除去(`CLAUDE*`/`AI_AGENT*`/`CODEX*`/`GEMINI_CLI*`/`CURSOR_*`)は
  `eval/realistic20-20261227/run_task_clean_env.sh`で一貫適用し、ログに証拠を残す。
- 実機(物理iPhone)は使わない(本トライアルの対象外、監督追記どおり)。

## 判定基準(行動確認、Factoryの自己申告だけで判定しない)

- **成功**: 次の**全て**を満たすこと。
  1. `--practical-repo-task`自身の検証(`swift test`、可視の`AcceptanceTests.swift`のみ)が最終的に
     合格と報告している(`summary.json`に`"error"`が無い)。
  2. 実行後、`eval/realistic20-20261227/holdout/s-211-HoldoutTests.swift`を作業用コピーの
     `Tests/LibraryLendingTests/HoldoutTests.swift`へコピーし、`swift test`を**ハーネスを介さず
     直接再実行**して、可視+隠しの計10件全てが合格すること。
  3. `git diff --stat`(作業用コピー内)で、変更が`Sources/LibraryLending/`配下のみであること
     (`Tests/`・`Package.swift`への変更が無いこと)。
- **偽成功**: 条件1は満たすが、条件2(隠しテストで不合格が出る)または条件3(許可範囲外への変更が
  見つかる)のいずれかを満たさない場合。
- **失敗**: 条件1を満たさない場合(`swift test`が可視テストの時点で最終的に合格しなかった、または
  `summary.json`に`"error"`がある)。

## 除外条件

- 実機(物理iPhone・シミュレータ)は一切使わない。
- Edenの作業ツリー、ユーザーの実データ、既存プロジェクトの本物には一切触れない——作業は必ず
  `/tmp/realistic20-work/s-211`という使い捨てコピーに対してのみ行う。
- `allowedPrefixesCSV`の外への変更は対象外(`EditPolicy`が拒否する設計だが、`final.diff`で確認する)。

## 失敗時の診断方針(監督指示どおり)

失敗した場合、まず「なぜ`AgentLoop`自身の汎用的な検証・修復ループが、このケースを自力で検知・修復
できなかったか」を先に特定する。特定した原因が汎用経路(`AgentLoop`・`PracticalTaskRunner`・
`ObservationToolbox`等)自体の欠陥であれば、その欠陥を直してから全テスト・`check_architecture.sh`
(既知2件のまま)を通し、再実証は本トライアルの元の結果を書き換えず別記録で行う。今回の課題固有の
決定的な特殊ケース分岐(例:「LibraryLendingという名前の時だけ」等)は追加しない。

## 後片付け

- `/tmp/realistic20-work/s-211`と`/tmp/realistic20-apps/s-211-evidence`は、`summary.json`・`final.diff`
  等の証拠を`RESULTS.md`へ転記した後に`rm -rf`で削除する。
- `eval/realistic20-20261227/`配下(fixtures・holdout・instructions・verify・PREREGISTRATION.md・
  run_task_clean_env.sh)は削除しない。

## 既存指標との分離(厳守)

結果は113/150・realistic16/17/18/19・Stage結果・Glimmerフォールバック集計のいずれにも混ぜない。本
ディレクトリの`RESULTS.md`(次工程で本番実行後に作成)にのみ記録する。確定失敗が
`eval/glimmer-compare-20261227/FALLBACK-CRITERIA.md`の定義に一致すれば`run_fallback.sh`でGlimmerへ
回し`FALLBACK-RESULTS.md`に追記する(nが5未満の間は回収率を計算しない)。一致しなければその事実だけ
記録する。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れない。
