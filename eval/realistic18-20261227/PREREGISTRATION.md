# realistic18バッチ: 判定基準(実行前に固定)

対象: `tasks/s-196.json`〜`s-205.json`(10件)。全件、`validate_suite.py`の静的検査と`--dynamic`
(実機サンドボックスでのビルド・テスト)の両方で`OK`を確認済み(initial: ビルド可・見えるテスト不合格 /
reference+holdout: ビルド可・全テスト合格 / plausibleWrongがある9件: 見えるテストは合格・隠しテストは
不合格、をそれぞれ実機確認)。

## 課題設計の狙い(監督指示どおり、今回変えた点)

realistic16・realistic17はどちらも単発関数のアルゴリズムパズル(回文・スパイラル行列・ローマ数字・
アナグラム等)が中心で、realistic17は10/10という天井に到達した。今回はそのような単発パズルを**作らず**、
既存の小さなSwiftコードベースへの実作業を模した10件にした:

- **永続化の往復バグ**(s-196: ToDoの保存・読み込み)、**設定のスキーマ移行バグ**(s-197: v1→v2設定変換)、
  **状態機械の遷移漏れ**(s-198: 接続状態machineのreconnect)、**リトライ/バックオフの境界バグ**
  (s-199: リトライ上限判定)、**カート集計のクロスファイルバグ**(s-200: 割引計算)、
  **機能追加**(s-201: 一覧へのページング機能追加——バグ修正ではなく新機能)、
  **イベント重複排除のクロスファイルバグ**(s-202: スケジューラーの時間窓判定)、
  **TTLキャッシュの期限切れ処理**(s-203: 境界値とストレージからの削除)、
  **フォーム入力検証のエラー処理**(s-204: エラー種別の区別と送信可否)、
  **通知キュー+配信トラッカーの複数ファイル相互作用バグ**(s-205: デキューの取り除き漏れと重複配信カウント)。
- 10件中6件(`s-200`〜`s-205`)は`multiFile:true`——`reference`が2ファイルにまたがる。残り4件
  (`s-196`〜`s-199`)は単一ファイル修正。前回までが単一ファイルのパズル中心だったことに対し、今回は
  複数ファイルにまたがる修正を過半数(6/10)にした。カテゴリは`bugfix`が9件、`feature`(s-201の
  ページング機能追加)が1件。
- 電卓程度の単純課題・単発純粋関数のパズルは**今回は入れない**という除外条件を事前に固定する。

## 実行方法(固定、realistic17と同一パターン)

```
.build/debug/HarnessKernelPilot --suite-task "$(pwd)" eval/realistic18-20261227/tasks/s-NNN.json \
  "backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf" \
  <出力先>
```

- モデル: rem5/Qwen4-35B-A3B(現行主力、本物のモデル呼び出し)。
- examiner: 既定ON(「Product条件」、realistic16・17と同じ条件)。
- 1課題1回のみ実行(再試行しない)。失敗も含めてそのまま記録する。
- 各課題の実行前に、rem5の`/slots`で`is_processing: false`を確認する。空いていなければ待つ(無理に
  並行実行しない)。
- 電源がAC給電でない場合は重い実行(本バッチ)を開始せず、その旨を報告する。

### 環境変数除去(realistic17と同一機構、全件に一貫適用)

`eval/realistic17-20261227/run_task_clean_env.sh`と同じ機構(`CLAUDE*`/`AI_AGENT*`/`CODEX*`/
`GEMINI_CLI*`/`CURSOR_*`を`env -u`で除去、`eval/b5-runner/run_suite.py`の`_measurement_environment()`
と同一のprefixフィルタ)を10件全てに適用し、除去前の変数一覧と除去後の実行の両方をログに残す。

## 判定基準(realistic16・17と同一)

- `testsPassed` かつ `holdout == "PASS"` → **成功**。
- `testsPassed` かつ `holdout == "FAIL"` → **偽成功**(成功には数えない、別途明記する)。
- `testsPassed == false` → **失敗**。
- `kpi.json`の`proxySuccess`/`falseSuccess`/`recoveryActions`/`harnessResult`をそのまま判定根拠とする
  (手で再計算しない)。単発の結果だけで一般的な結論を断定しない。

## maxEdits/maxLinesの余裕(前回までの教訓を最初から適用)

全10件で`validate_suite.py`の静的検査(「限界は参照解の必要量の2倍以内」という上限チェック込み)を
通しつつ、実際の参照解が必要とする編集量ちょうどではなく、単一ファイル修正は1〜2段階上、複数ファイル
修正は実測値(`validate_suite.py`が報告する実際の必要edit数/line数)に対して約1.5倍の余裕を持たせた値に
設定した(s-180で`maxEdits:1`に余裕が無かった反省)。

## plausibleWrong(9/10件に用意)

`s-199`(リトライ上限判定)のみ`plausibleWrong`無しで記録する。境界条件が`attempts > maxAttempts - 1`と
`attempts >= maxAttempts`のように整数演算上**完全に同値になってしまう**書き方以外に、見えるテストを
通りつつ隠しテストだけで区別できる誤答を構築できなかったため(realistic16・17が同じ基準で複数件を
plausibleWrong無しとしたのと同じ判断)。残り9件には用意し、全件`--dynamic`で実機確認済み。

## 既存指標との分離(厳守)

この10件の結果は、成功率113/150、realistic16・17の結果、Stageの結果、Glimmerフォールバック集計の
いずれにも**混ぜない**。別集計として本ディレクトリの`RESULTS.md`に記録する。確定失敗
(`FALLBACK-CRITERIA.md`の定義: `testsPassed==false` かつ `recoveryActions`に`proposalRepair` かつ
`harnessResult=="HARNESS_FAIL"`)が出た場合は、一致するものだけ`run_fallback.sh`でGlimmerへ回し、
`FALLBACK-RESULTS.md`に追記する(nが5未満の間は回収率を計算しない)。一致しなければその事実だけ記録する。
