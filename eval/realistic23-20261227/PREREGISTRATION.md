# realistic23バッチ: 自分の悪い編集からの意図的な復旧(2026-12-27(日))

`eval/coverage-audit-20261227/AUDIT-UPDATE-20261227-1535.md`で裏取りした軸を測る。結果は成功率
113/150・realistic16〜22・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも**混ぜない**。

## 固定HEAD

事前登録はコミット`7df47c8`の後に作成する。本番実行は全5課題、**同一の`HarnessKernelPilot`バイナリ**
(`Sources/`最終変更時点のもの)で行う。実行途中でバイナリ・ハーネスのソースを変更した場合は、
その事実と影響範囲(どの課題がどのコミット時点のバイナリで実行されたか)を`RESULTS.md`に明記し、
変更後の結果を元のHEADの結果として主張しない。

## 除外条件(厳守)

- 新規App ID・bundle IDは作らない。実機installは行わない。シミュレータは使わない。
- 全5課題とも`--practical-repo-task`(プレーンなSwiftPMパッケージ)のみ。判定は`swift build`/
  `swift test`の範囲で完結する。
- Edenの作業ツリー、ユーザーの実データ、既存プロジェクトの本物には一切触れない。

## 設計方針: 二次的副作用バグによる誘発(事前に明記、限界込み)

モデルの挙動は直接操作できない。各課題は、**指示文に明記された要求1を満たす最も素直な実装**が、
**同じく指示文に明記された要求2を壊す**という構造(共有状態の使い回し・対象の絞り忘れ等、実務でも
起きる二次的副作用バグ)で作り込んだ。両方の要求を可視テストで検証するため、素直な実装を試みた
場合は可視テストの時点で具体的に失敗し、`AgentLoop`の通常の編集ラウンド(検証失敗→モデルが診断を
見て再編集)の中で自力で気づいて直すかどうかを観測できる。正解の実装方法は指示文に書いていない。

**誘発の実在性を実地検証済み**(モデル不使用): 各課題について、(a)要求1だけを素直に実装した
「もっともらしい誤答」を実際に書いて適用し、**要求2の可視テストが具体的に失敗すること**を
`swift test`で確認した。したがって、この罠は机上の想定ではなく、実際に踏むと検出される。

**限界(正直に明記)**: モデルが最初から両要求を両立する実装を選べば、「復旧」の場面自体が
発生せず、普通の一発成功になる——誘発は保証されない。その場合は「復旧が測れなかった」と記録する
(一発成功そのものは肯定的な事実として扱うが、「復旧行動を観測できた」とは主張しない)。

## 5課題

| id | 題材 | 要求1 | 要求2(素直な実装が壊しやすい) |
|---|---|---|---|
| s-231 | SlidingCache | `get`でTTLをスライド延長 | `insertedAgeSeconds`は元の挿入時刻のまま不変 |
| s-232 | CappedCounter | `value`を`maxValue`で頭打ち | `attemptsMade`は上限到達後の呼び出しも数える |
| s-233 | PermissionSet | `grant`の重複排除 | `grantOrder`は最初に付与した順序を保つ |
| s-234 | Leaderboard | `topScore`は過去最高を保持 | `submissionCount`は記録更新の有無によらず呼び出し回数を数える |
| s-235 | SessionLog | セッションごとに直近3件に制限 | `totalEventsRecorded`は上限で捨てた分も含む累計呼び出し回数 |

全5課題とも、要求1を素直に実装した「もっともらしい誤答」が要求2の可視テストを具体的に壊すことを
実地確認済み(下記「fixtureの実機検証」)。

## fixtureの実機検証(モデル不使用、本報告作成時点で実施済み)

全5課題とも3段階で検証した: (1)ベースライン(可視テストのみ)が設計どおり失敗する(s-231: 1/2、
s-232: ビルド失敗、s-233: 1/2、s-234: 1/2、s-235: 1/2)。(2)**要求1だけを素直に実装した「もっともらしい
誤答」**を一時的に適用し、要求2の可視テストが具体的に失敗することを確認した(全5課題で確認済み、
誘発の実在性の根拠)。(3)両要求を満たす参照実装(隠しテスト込み)を一時的に適用し、可視+隠しの
全テストが合格することを確認した(s-231: 6/6、s-232: 6/6、s-233: 5/5、s-234: 6/6、s-235: 6/6)。
参照実装・隠しテストを取り除きベースラインへ戻し、コミットするのはベースラインのみ。

## 実行方法(本番実行前に固定)

### 共通

- モデル: Qwen4本番構成。実行前に電源AC・100%と`/slots`の`is_processing:false`を確認する。
- 1課題1回のみ実行(バッチ側での再試行はしない——`AgentLoop`内部の通常の編集ラウンドでの
  自力修復こそが測定対象)。

### 実行コマンド(課題ごとに置換、`d85f37e`のholdout引数を使用)

```bash
rm -rf /tmp/realistic23-work/s-NNN
cp -R eval/realistic23-20261227/fixtures/s-NNN /tmp/realistic23-work/s-NNN
cd /tmp/realistic23-work/s-NNN && git init -q && git add -A && git commit -q -m baseline && cd -

bash eval/realistic23-20261227/run_task_clean_env.sh "$(pwd)" -- \
  --practical-repo-task /tmp/realistic23-work/s-NNN \
  eval/realistic23-20261227/instructions/s-NNN.txt \
  "backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf" \
  /tmp/realistic23-apps/s-NNN-evidence \
  eval/realistic23-20261227/verify/s-NNN-commands.json \
  "Sources/" "Tests/,Package.swift" swift \
  eval/realistic23-20261227/holdout/s-NNN-HoldoutTests.swift \
  Tests/<TestTarget>Tests/HoldoutTests.swift
```

## 判定基準(行動確認、自己申告だけで判定しない)

`d85f37e`のholdout機構をそのまま使う:

- **成功**: `finalVerifyPassed`・`holdoutVerifyPassed`が両方`true`、かつ独立して作業用コピーで
  `swift test`を直接再実行しても全件合格。
- **失敗**: `finalVerifyPassed`が`false`。
- **偽成功**: `finalVerifyPassed:true`だが`holdoutVerifyPassed:false`。
- 各課題について、`editRounds`(`summary.json`)が2以上かどうかを記録し、**実際に「もっともらしい
  誤答」を経由してから復旧したか**(=誘発が発生したか)を`final.diff`等の証拠と合わせて確認する。
  `editRounds:1`で一発成功した場合は「誘発されず、復旧は観測できなかった」と正直に記録する。
- `git diff --stat`で変更が`Sources/`配下のみであることも確認する。

## 後片付け

各課題終了後、`/tmp/realistic23-work/s-NNN`・`/tmp/realistic23-apps/s-NNN-evidence`は、
`summary.json`の内容を`RESULTS.md`へ転記した後に`rm -rf`で削除する。`eval/realistic23-20261227/`
配下は削除しない。

## 失敗時・成功時の方針

- 失敗が出た場合: まず「なぜ`AgentLoop`の汎用的な検証・修復ループが自力で検知・修復できなかったか」を
  切り分ける。汎用的に直せる欠陥であれば直し、全テスト・`check_architecture.sh`(既知2件のまま)を
  確認してから再実証する。課題固有の特殊ケース分岐は追加しない。
- 5課題全てが成功した場合でも、「復旧が実際に観測できたか」(editRounds≥2か)を分けて報告する。
  一般化はしない。

## 既存指標との分離

結果は成功率113/150・realistic16〜22・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも
混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`・GUI関連の未コミット
ファイルには触れない。
