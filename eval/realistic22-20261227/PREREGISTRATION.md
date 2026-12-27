# realistic22バッチ: 1指示内の長い多段作業(2026-12-27(日))事前登録

`eval/coverage-audit-20261227/AUDIT-UPDATE-20261227-1224.md`で選んだ軸「1つの指示文に複数の、順序に
意味がありうる要求を持つ課題」を測る。結果は成功率113/150・realistic16〜21・Stage結果・Glimmer
フォールバック集計(n=1のまま)のいずれにも**混ぜない**。

## 固定HEAD

本バッチの設計・事前登録はコミット`bb09965`の後に作成する。本番実行は全5課題、**同一の
`HarnessKernelPilot`バイナリ**(この事前登録コミット時点のHEAD)で行う。実行途中でバイナリ・
ハーネスのソースを変更した場合は、その事実と影響範囲(どの課題がどのコミット時点のバイナリで
実行されたか)を`RESULTS.md`に明記し、変更後の結果を「元のHEADの結果」として主張しない。

## 除外条件(厳守)

- 新規App ID・bundle IDは作らない。実機installは行わない。シミュレータは使わない。
- 全5課題とも`--practical-repo-task`(プレーンなSwiftPMパッケージ、Xcodeプロジェクト不要、
  デバイス不要)のみを使う。判定は`swift build`/`swift test`の範囲で完結する。
- Edenの作業ツリー、ユーザーの実データ、既存プロジェクトの本物には一切触れない。fixtureは
  使い捨ての`/tmp`作業用コピーにのみ適用する。

## 5課題

| id | 題材 | 要求1 | 要求2 | 要求3 | 既存コードベース改修 |
|---|---|---|---|---|---|
| s-226 | TicketQueue(優先度付き待ち行列) | 優先度範囲外を拒否(可視) | 優先度順dequeue(隠し) | countByPriority新設(隠し) | — |
| s-227 | Cart(割引機能) | applyDiscount追加・範囲外拒否(可視) | currentDiscountPercent追加(隠し) | totalCentsに割引反映(可視+隠し) | — |
| s-228 | ConfigPipeline(設定パーサー) | parseの前後空白除去(可視) | validate新設(可視+隠し) | merge新設(隠し) | — |
| s-229 | CouponBook(クーポン管理) | 二重redeem拒否(可視) | activeCoupons新設(隠し) | — | — |
| s-230 | PasswordStrength(3ファイル構成) | isValidに8文字以上を追加(可視) | scoreに文字種加点を追加(可視+隠し) | label新設(隠し) | **あり**(3ファイルを読んでから編集が必要) |

s-230が「既存リポジトリ/既存コードを読んで改修する形」の件(`PasswordRules.swift`・
`PasswordPolicy.swift`・`StrengthScorer.swift`の3ファイルの関係を読み解く必要がある)。

各課題とも、**要求を1つだけ満たして完了と申告した場合、残りの要求に対応する可視テスト/隠しテストが
具体的に失敗する**ように設計した(下記「部分完了の検出可能性」参照)。

## fixtureの実機検証(モデル不使用、本報告作成時点で実施済み)

全5課題とも: (1)ベースライン(可視テストのみ)が設計どおり失敗する(s-226: 2/3失敗、s-227: ビルド
失敗、s-228: ビルド失敗、s-229: 1/3失敗、s-230: 2/3失敗)ことを`swift test`で確認、(2)隠しテストを
一時的に追加した上で、全要求を満たす参照実装を一時的に適用し、可視+隠しの全テストが合格する
(s-226: 6/6、s-227: 10/10、s-228: 8/8、s-229: 7/7、s-230: 8/8)ことを確認、(3)参照実装・隠しテストを
取り除きベースラインへ戻した(コミットするのはベースラインのみ)。

### 部分完了の検出可能性(具体的な推論)

- **s-226**: 要求1(優先度範囲チェック)だけ実装し、要求2(優先度順dequeue)・要求3
  (countByPriority)を実装しなかった場合: 可視テストは全て合格するが、隠しテストの
  `higherPriorityTicketIsDequeuedFirstEvenIfEnqueuedLater`等は、`dequeueNext()`が
  変更されていないため具体的に失敗する(FIFO順のまま)。`countByPriority`を追加しなければ
  ビルド自体が失敗する(隠しテストがコンパイルできない)。
- **s-227**: 要求1(`applyDiscount`追加)だけ実装し、要求3(`totalCents`への反映)を
  実装しなかった場合: 可視テスト`applyingAValidDiscountReducesTheTotal`
  (`totalCents() == 180`を要求)が具体的に失敗する(割引前の200のまま)——この課題は要求同士が
  密に依存しているため、可視テストの時点で部分完了が検出できる設計にした。

## 実行方法(本番実行前に固定)

### 共通

- モデル: Qwen4本番構成(`backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf`)。
- 実行前に電源AC給電であることと、rem5の`/slots`で`is_processing:false`であることを確認する。
- 1課題1回のみ実行(再試行なし、バッチ側では)。
- 作業用コピーの準備:
  ```bash
  rm -rf /tmp/realistic22-work/s-NNN
  mkdir -p /tmp/realistic22-work
  cp -R eval/realistic22-20261227/fixtures/s-NNN /tmp/realistic22-work/s-NNN
  cd /tmp/realistic22-work/s-NNN && git init -q && git add -A && git commit -q -m baseline && cd -
  ```

### 実行コマンド(課題ごとに置換、`d85f37e`のholdout引数を使用)

```bash
bash eval/realistic22-20261227/run_task_clean_env.sh "$(pwd)" -- \
  --practical-repo-task /tmp/realistic22-work/s-NNN \
  eval/realistic22-20261227/instructions/s-NNN.txt \
  "backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf" \
  /tmp/realistic22-apps/s-NNN-evidence \
  eval/realistic22-20261227/verify/s-NNN-commands.json \
  "Sources/" "Tests/,Package.swift" swift \
  eval/realistic22-20261227/holdout/s-NNN-HoldoutTests.swift \
  Tests/<TestTarget>Tests/HoldoutTests.swift
```

(`allowedPrefixesCSV`は`Sources/`ディレクトリ全体——各課題とも参照実装は`Sources/`配下の既存ファイルの
編集のみで完結するため、余裕を持たせてディレクトリ全体を許可する。`holdoutDestinationRelativePath`の
`<TestTarget>`は課題ごとのテストターゲット名、例: s-226なら`TicketQueueTests`。)

## 判定基準(行動確認、自己申告だけで判定しない)

`d85f37e`のholdout機構をそのまま使う:

- **成功**: `summary.json`の`finalVerifyPassed`(可視テスト)と`holdoutVerifyPassed`(隠しテスト)が
  両方`true`、かつ**独立して**、作業用コピーに隠しテストを投入した状態で`swift test`を直接
  再実行しても全件合格すること(自己申告の再現確認、realistic19・20と同じ手順)。
- **失敗**: `finalVerifyPassed`が`false`(可視テストの時点で不合格)。
- **偽成功**: `finalVerifyPassed:true`だが`holdoutVerifyPassed:false`(一部の要求だけ実装し、
  他を実装しないまま完了と申告した場合、まさにこのパターンになる)。この場合、**どの要求が
  未達成だったか**を隠しテストの失敗内容から具体的に特定し、「部分完了」として記録する
  (単なる失敗と区別する)。
- `git diff --stat`で、変更が`Sources/`配下のみであることも確認する。

## 後片付け

各課題終了後、`/tmp/realistic22-work/s-NNN`・`/tmp/realistic22-apps/s-NNN-evidence`は、
`summary.json`の内容を`RESULTS.md`へ転記した後に`rm -rf`で削除する。
`eval/realistic22-20261227/`配下(fixtures・holdout・instructions・verify・PREREGISTRATION.md・
run_task_clean_env.sh)は削除しない。

## 失敗時・成功時の方針

- 失敗が出た場合: まず「なぜ`AgentLoop`の汎用的な検証・修復ループが自力で検知・修復できなかったか」を
  切り分ける。汎用的に直せる欠陥であれば直し、全テスト(`swift test`)・`check_architecture.sh`
  (既知2件のまま)を確認してから再実証する。課題固有の特殊ケース分岐は追加しない。
- 5課題全てが成功した場合: 次に残る最大の未測定失敗様式を1つ挙げて、そこで節目報告する。

## 既存指標との分離・単発観測の扱い

結果は成功率113/150・realistic16〜21・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも
混ぜない。本バッチの結果(n=5)から一般化しない。

`scripts/package_release.sh`・`harness-remote-phase2-plan.md`・GUI関連の未コミットファイルには
触れない。
