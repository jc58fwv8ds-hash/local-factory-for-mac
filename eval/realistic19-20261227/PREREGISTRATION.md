# realistic19バッチ: 実地枠(Factory本番経路)事前登録(2026-12-27)

目的: realistic16〜18はすべて合成評価ハーネス(`HarnessKernelPilot --suite-task` + `SUITE-SCHEMA.md`準拠の
Swiftパッケージ課題)だった。realistic17・18が連続で10/10という天井に当たったため、今回は**Factoryの
実際の利用経路**(ユーザーが「何か作って」「既存アプリを直して」と頼む形)に近い5件を、本番のCLIエント
リポイント(`Sources/HarnessKernelPilot/PracticalTaskRunner*.swift`、GUIアプリ「Local Factory」自体では
なく、同じ`AgentLoop`/`TaskOrchestrator`を駆動するCLI)で実行する。結果は成功率113/150・realistic16/17/18・
Stage結果・Glimmerフォールバック集計のいずれにも**混ぜない**。別集計として本ディレクトリの`RESULTS.md`
(未作成、次工程で本番実行後に作成)に記録する。

## 守るべき標準制約(厳守、本バッチでも変更なし)

- `Harness.app`(「Local Factory」自体)は絶対に起動しない。
- シミュレータ`9DFE9950-49D5-4327-BFA6-4E13502635BA`(「Local Factory iPhone」)には触れない。
- 実機物理iPhone(UDID `00008120-001469462E58201E`、ペアリング済み・available)への実インストールは、
  **本バッチに限り監督経由でユーザー承認済み**("Allow real device install")。他の用途・他のセッションに
  この承認を流用しない。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れない。GUI関連の未コミットファイル
  にも触れない。

## 5課題の設計

realistic16/17/18の単発関数パズル・既製Swiftパッケージ形式とは異なり、本バッチはFactoryの2つの本番
エントリポイントを使う:

1. `--practical-new-app <parentDir> <productName> <displayName> <instructionFile> <model> <evidenceDir>
   [acceptanceTestFile] [extraVerifyCommandsJSON]` — 新規iPhoneアプリをその場でscaffoldし、指示を実装させ、
   `xcodebuild build -destination generic/platform=iOS` + 指定した受け入れテスト(Swift Testing)で検証、
   成功したら実機へインストール・起動する。
2. `--practical-repo-task <repoRoot> <instructionFile> <model> <evidenceDir> <verifyCommandsJSON>
   <allowedPrefixesCSV> <protectedCSV> [allowedExtensionsCSV]` — 既存リポジトリ(本バッチでは手作りの
   SwiftPMパッケージfixture)を読ませ、`allowedPrefixesCSV`配下だけ編集させ、`verifyCommandsJSON`
   (`swift test`)で検証する。

| id | 種別 | シナリオ | 状態/永続化/複数ファイル/エラー処理 |
|---|---|---|---|
| s-206 | `--practical-new-app` | メモ帳アプリ(1件のテキストを保存・復元) | 永続化・エラー処理(壊れたデータの扱い) |
| s-207 | `--practical-new-app` | 家計簿アプリ(一覧画面+追加画面、合計の永続化) | 状態・永続化・複数画面 |
| s-208 | `--practical-new-app` | 習慣トラッカー(連続日数、日付注入可能) | 状態・永続化 |
| s-209 | `--practical-repo-task` | 既存タスク管理ライブラリに検索/絞り込み機能を追加 | 複数ファイル(Task.swift+TaskStore.swift)・機能追加 |
| s-210 | `--practical-repo-task` | 既存キャッシュライブラリのTTL失効エントリ削除漏れを修正 | 複数ファイル(Cache.swift+SyncClient.swift)・バグ修正・エラー処理 |

いずれも電卓程度の単純課題・単発純粋関数のパズルではない(除外条件として事前固定)。

### s-209・s-210のfixture(既存コードベースとして手作りし、実機で検証済み)

`eval/realistic19-20261227/fixtures/s-209/`(TaskBoard)・`eval/realistic19-20261227/fixtures/s-210/`
(SyncCache)はどちらも実際に動く小さなSwiftPMパッケージとして手作りし、モデルを使わずに次を実機確認した:

- **s-209(TaskBoard)**: ベースライン(現在のfixtureの状態)は`swift test`が**ビルド失敗**する
  (`TaskStore`に`tasks(matchingTitle:)`・`tasks(withTag:)`が無く、`Tests/TaskBoardTests/FilterTests.swift`
  がコンパイルエラーになる——「既存のtasksプロパティを関数として呼ぼうとしている」というエラーで、
  「機能が無い」という状態を正しく表している)。この2メソッドを`TaskStore`に追加する参照実装を一時的に
  適用して`swift test`を実行し、**8件全て合格**することを確認してから、参照実装を取り除いてベースライン
  へ戻した(コミットするのはベースラインのみ)。
- **s-210(SyncCache)**: ベースラインは`swift test`が**ビルドは成功しビルド後に3/6件失敗**する
  (`SyncClientTests`の3件は合格、期限切れエントリの削除漏れを検出する`EvictionTests`の3件は失敗)。
  `keys`/`activeCount`を参照時点でのフィルタリングに直す参照実装を一時的に適用して`swift test`を実行し、
  **6件全て合格**することを確認してから、参照実装を取り除いてベースラインへ戻した。

両fixtureとも`import Foundation`が必要な箇所(文字列検索・`Date`)を含めて実際にビルド・テストした上での
確認であり、机上の想定ではない。

## 実行方法(本番実行前に固定、全件に適用)

### 共通の実行規律(realistic16〜18と同一方針)

- 各課題の実行直前に、電源がAC給電であることと、rem5の`/slots`で`is_processing:false`であることを確認する。
  Eden等との競合で埋まっていれば、無理に並行実行せず待つか、順序を入れ替える(その判断と理由を記録する)。
- 環境変数除去(`CLAUDE*`/`AI_AGENT*`/`CODEX*`/`GEMINI_CLI*`/`CURSOR_*`を`env -u`で除去)を5件全てに一貫適用する。
  機構は`eval/realistic19-20261227/run_task_clean_env.sh`(realistic18の`run_task_clean_env.sh`と同じ
  prefixフィルタ、`--practical-*`呼び出し全般に対応する汎用版)。使い方:
  `run_task_clean_env.sh <repo-root> -- <HarnessKernelPilotへの引数...>`
- モデルはQwen4本番構成: `backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf`
- 1課題1回のみ実行(再試行なし)。

### s-206(新規アプリ: メモ帳)

```
bash eval/realistic19-20261227/run_task_clean_env.sh "$(pwd)" -- \
  --practical-new-app /tmp/realistic19-apps/s-206 Notepad19 "メモ帳19" \
  eval/realistic19-20261227/instructions/s-206.txt \
  "backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf" \
  /tmp/realistic19-apps/s-206-evidence \
  eval/realistic19-20261227/acceptance/s-206.swift
```

### s-207(新規アプリ: 家計簿)

```
bash eval/realistic19-20261227/run_task_clean_env.sh "$(pwd)" -- \
  --practical-new-app /tmp/realistic19-apps/s-207 ExpenseLog19 "家計簿19" \
  eval/realistic19-20261227/instructions/s-207.txt \
  "backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf" \
  /tmp/realistic19-apps/s-207-evidence \
  eval/realistic19-20261227/acceptance/s-207.swift
```

### s-208(新規アプリ: 習慣トラッカー)

```
bash eval/realistic19-20261227/run_task_clean_env.sh "$(pwd)" -- \
  --practical-new-app /tmp/realistic19-apps/s-208 Habit19 "習慣トラッカー19" \
  eval/realistic19-20261227/instructions/s-208.txt \
  "backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf" \
  /tmp/realistic19-apps/s-208-evidence \
  eval/realistic19-20261227/acceptance/s-208.swift
```

### s-209(既存リポジトリ改修: TaskBoardに検索機能追加)

実行前に、コミット済みfixtureをそのまま使わず、作業用コピーへ複製してから実行する(fixture自体を
汚さない):

```
rm -rf /tmp/realistic19-work/s-209
cp -R eval/realistic19-20261227/fixtures/s-209 /tmp/realistic19-work/s-209
cd /tmp/realistic19-work/s-209 && git init -q && git add -A && git commit -q -m baseline && cd -

bash eval/realistic19-20261227/run_task_clean_env.sh "$(pwd)" -- \
  --practical-repo-task /tmp/realistic19-work/s-209 \
  eval/realistic19-20261227/instructions/s-209.txt \
  "backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf" \
  /tmp/realistic19-apps/s-209-evidence \
  eval/realistic19-20261227/verify/s-209-commands.json \
  "Sources/TaskBoard/" "Tests/,Package.swift" swift
```

(作業用コピーに`git init`するのは、`AgentLoop`が`git diff`等で変更点を記録する実装の場合に備えた安全策
——実行後の`final.diff`/`final-diff-stat.txt`が実際に生成されるかは`evidenceDir`で確認する。)

### s-210(既存リポジトリ改修: SyncCacheのTTLバグ修正)

```
rm -rf /tmp/realistic19-work/s-210
cp -R eval/realistic19-20261227/fixtures/s-210 /tmp/realistic19-work/s-210
cd /tmp/realistic19-work/s-210 && git init -q && git add -A && git commit -q -m baseline && cd -

bash eval/realistic19-20261227/run_task_clean_env.sh "$(pwd)" -- \
  --practical-repo-task /tmp/realistic19-work/s-210 \
  eval/realistic19-20261227/instructions/s-210.txt \
  "backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf" \
  /tmp/realistic19-apps/s-210-evidence \
  eval/realistic19-20261227/verify/s-210-commands.json \
  "Sources/SyncCache/" "Tests/,Package.swift" swift
```

## 判定基準(行動確認、Factoryの自己申告だけでは判定しない)

### 新規アプリ(s-206〜208)

**成功**の条件は次の**全て**を満たすこと:

1. `<evidenceDir>/summary.json`(`PracticalTaskRunner.writeSummary`が書く)に`"error"`キーが無い
   (=例外で終わっていない)。
2. `summary.json`のAgentLoop結果部分(ビルド・受け入れテストの検証結果)が全て合格を示している。
3. `summary.json`の`"device"`が`"status": "installed-and-launched"`になっている(実機インストール・
   起動まで到達している)。
4. **(1)〜(3)がFactory側の自己申告であることを踏まえ、追加で以下を直接確認する**: スキャフォールド
   された`<productName>/`配下のSwiftソースを実際に読み、指示文で要求した型(`NoteStore`/`ExpenseStore`/
   `HabitStore`)とメソッドが実在し、指示文の要求(例: 複数画面、UserDefaultsキー名)と矛盾しないことを
   目で確認する。

**失敗**: ビルド・受け入れテストのいずれかが合格しなかった場合(`summary.json`に`"error"`があるか、
AgentLoopの結果が不合格)。

**偽成功**: Factory側が成功(上記1〜3)を報告していても、(4)のコード確認で指示文の要求を実際には
満たしていない場合(例: `NoteStore`は存在するが`load()`が壊れたデータでクラッシュする実装になっている、
家計簿アプリの画面が1つしか無い等)。この場合は**受け入れテストが通っていても偽成功として扱う**
(監督指示どおり、Factoryの自己申告を鵜呑みにしない)。

### 既存リポジトリ改修(s-209・s-210)

**成功**: `<evidenceDir>/summary.json`に`"error"`が無く、AgentLoopの最終検証(`swift test`)が合格を
報告しており、かつ実際に作業用コピー(`/tmp/realistic19-work/s-NNN`)で`swift test`を**再実行**しても
全件合格すること(Factoryの自己申告を再現実行で裏取りする)。

**失敗**: `swift test`が最終的に合格しなかった場合。

**偽成功**: Factoryが成功を報告しながら、再実行した`swift test`が実は合格しない、または
`allowedPrefixesCSV`の外(`Tests/`等)を編集していた場合(`git diff --stat`で確認)。

## 除外条件

- シミュレータは一切使わない(標準制約どおり)。
- 5課題の`allowedPrefixes`/編集可能フォルダの外の変更は対象外(そもそも`EditPolicy`が拒否する設計だが、
  念のため`final.diff`で確認する)。
- 実機インストールの可否はこのMac・この時点のペアリング状態に依存する。`readiness.canRun`が
  `false`(署名・プロビジョニング未整備等)を返した場合は、インストール未達を**失敗**として正直に記録し、
  「割に合わない」等の理由でこの観測を一般化しない(単発観測で断定しない、という標準方針どおり)。

## 後片付け(証拠を残した上で削除する)

- 新規アプリのスキャフォールド先(`/tmp/realistic19-apps/s-NNN/`、実体は`/tmp/realistic19-apps/s-NNN/<productName>/`)
  と作業用コピー(`/tmp/realistic19-work/s-NNN/`)は、`summary.json`・`device.json`・`final.diff`・
  `final-diff-stat.txt`等の証拠を`<evidenceDir>`から読み取り・記録した後、`rm -rf`で削除する。
- `<evidenceDir>`自体(`/tmp/realistic19-apps/s-NNN-evidence/`)も証拠を転記し終えたら削除してよい
  (作業用ディレクトリのためリポジトリにはコミットしない)。
- 実機にインストールされたテストアプリ(`Notepad19`/`ExpenseLog19`/`Habit19`)は、証拠(`device.json`の
  `bundleIdentifier`等)を記録した後、実機から削除する(手順・確認はRESULTS.md側に記録する)。
- **本ディレクトリ`eval/realistic19-20261227/`配下(fixtures・instructions・acceptance・verify・
  PREREGISTRATION.md・run_task_clean_env.sh)は削除しない。** 後片付けの対象はあくまで`/tmp`配下の
  実行時生成物と実機上のテストアプリのみ。

## 既存指標との分離(厳守)

結果は113/150・realistic16/17/18・Stage結果・Glimmerフォールバック集計のいずれにも混ぜない。本ディレクトリの
`RESULTS.md`(次工程で本番実行後に作成)にのみ、5件の判定・所要時間・証拠を記録する。確定失敗
(`eval/glimmer-compare-20261227/FALLBACK-CRITERIA.md`の定義: `testsPassed==false`相当かつ
`proposalRepair`相当の修復を試みて収束しなかった、に類する状態——本バッチのPracticalTaskRunnerの
語彙で言えば、AgentLoopが修復を試みても最終的に検証に失敗した場合)が出た場合は、定義への一致を具体的に
確認した上で、一致すれば`eval/glimmer-compare-20261227/run_fallback.sh`の対象として検討し
`FALLBACK-RESULTS.md`に追記する(nが5未満の間は回収率を計算しない)。一致しなければその事実だけ記録する。
