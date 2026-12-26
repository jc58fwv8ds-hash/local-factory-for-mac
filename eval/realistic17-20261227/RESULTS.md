# realistic17バッチ: 本番実行 結果(2026-12-27(日))

判定基準は`PREREGISTRATION.md`(実行前に固定、変えていない)。**この結果は成功率113/150にも、
realistic16・Stage結果にも、Glimmerフォールバック集計にも混ぜない。** 別集計として本ファイルにのみ記録する。

## 重要な経緯(正直な記録): 1回目の実行は全件が実行前クラッシュで失敗していた

本バッチは2回実行を試みている。**1回目(2026-12-26T19:56Z台)は10件全てが`ENVIRONMENT_INVALID`
(`noGeneration`、所要時間約0.04秒)で即座に失敗した。** 監督から「rem5への接続が無い」という指摘を
受け、プロセス・ログ・生成物を実地で確認した結果、プロセス自体は生きて実行されていたが、根本原因は
別にあった: `Sources/HarnessCore/InferencePayloadEncoding.swift`が送る`chat_template_kwargs`に
`enable_thinking:false`と`reasoning_effort:"low"`を**両方**含めていたため、Qwen4自身のchat templateが
「Conflicting thinking settings」というJinja例外を発生させ、サーバーがHTTP 500を返し、本文が一切
得られず`noGeneration`になっていた(直接`curl`で再現・確認済み)。これは2026-12-26に追加した
`reasoning_effort`(Glimmer対応、コミット`5c220d4`)以降の**本物の退行(リグレッション)**であり、
Qwen4への実推論を一度も通さずに「Glimmer向けの修正は安全」と判断していたことが原因。

修正: `enable_thinking`を送らず`reasoning_effort:"low"`のみ送るよう変更(コミット`02de650`)。
`curl`でQwen4単体に対して実機確認: `reasoning_effort`単独でも本文は出る(ヘルスチェックの64トークン
予算内で`content`が返ることを確認)。ただしreasoningを完全に0にはできず(短中文で約44〜276文字の
reasoningが残る——`enable_thinking:false`単独なら0文字だった)、速度面の軽微なトレードオフとして
正直に記録する。修正後、テストスイート全1082件通過・`check_architecture.sh`既知2件のまま・
`HarnessCoreChecks`全通過・Qwen4への実機スモークテスト(s-186)で`proxySuccess:true`を確認してから
2回目の本実行に進んだ。

**2回目の実行(本ファイルの結果)は、この修正を適用した後の、本物の本番実行である。**

## 実行条件(実績)

- モデル: `backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf`
  (現行主力、本物の推論、コミット`02de650`適用後)。
- 環境変数除去: `eval/realistic17-20261227/run_task_clean_env.sh`(`CLAUDE*`/`AI_AGENT*`/`CODEX*`/
  `GEMINI_CLI*`/`CURSOR_*`を`env -u`で除去、`eval/b5-runner/run_suite.py`の`_measurement_environment()`
  と同一のprefixフィルタ)を**10件全てに一貫して適用**(前回realistic16がs-176の1件にしか適用できて
  いなかった反省を踏まえた)。各課題の実行ログに「除去前のCLAUDE*/AI_AGENT*変数12個の一覧」と
  「除去後の実行」の両方を記録済み(`/tmp/realistic17-batch.log`、作業用ログのためリポジトリには
  コミットしない)。
- 各課題の実行直前に`http://127.0.0.1:8088/slots`で`is_processing: false`を確認してから実行(10件
  全て確認済み、ログに記録)。
- 1課題1回のみ実行(再試行なし)。電源はAC・100%を確認済み(実行開始前)。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`には一切触れていない。

## 結果一覧

| id | テーマ | testsPassed | holdout | proxySuccess | falseSuccess | recoveryActions | 所要時間 |
|---|---|---|---|---|---|---|---|
| s-186 | 連長圧縮(RLE)符号化・復号 | true | PASS | **true** | false | なし | 130.5秒 |
| s-187 | 複数種類の括弧の対応検証 | true | PASS | **true** | false | clauseReplan×2 | 240.8秒 |
| s-188 | ローマ数字↔整数変換 | true | PASS | **true** | false | requirementReplan | 200.4秒 |
| s-189 | 重複区間のマージ | true | PASS | **true** | false | なし | 186.1秒 |
| s-190 | 単語頻度カウント(同数タイブレーク) | true | PASS | **true** | false | clauseReplan×2 | 183.9秒 |
| s-191 | シーザー(シフト)暗号 | true | PASS | **true** | false | なし | 130.5秒 |
| s-192 | アナグラムのグループ化 | true | PASS | **true** | false | なし | 254.2秒 |
| s-193 | 回転済みソート配列の二分探索 | true | PASS | **true** | false | clauseReplan+formatRepair | 278.5秒 |
| s-194 | 行列の90度回転 | true | PASS | **true** | false | clauseReplan | 256.6秒 |
| s-195 | 引用符付きCSV1行パース | true | PASS | **true** | false | clauseReplan | 252.9秒 |

**集計: 10/10 成功(proxySuccess)、0/10 失敗、偽成功 0件。**

判定根拠はすべて`kpi.json`自身の`testsPassed`/`holdout`/`proxySuccess`/`falseSuccess`/`recoveryActions`/
`harnessResult`フィールドをそのまま使用した(手で再計算していない)。単発の結果だけで一般的な結論
(「Qwen4は常に失敗しない」等)を断定しない——これは10件という限られた標本での観測である。

半数(6/10)で`recoveryActions`に何らかの修復(`clauseReplan`/`requirementReplan`/`formatRepair`)が
記録されているが、いずれも最終的に`proxySuccess:true`に到達している。これは「一発で正解」ではなく
「ハーネスの修復機構を使って正解にたどり着いた」件数が多いことを示す——今回のrealistic17課題セットは
realistic16よりも一発成功が難しい設計になっていた可能性があり、今後のバッチ設計で参考にする(この
1バッチだけから「ハーネス修復機構への依存度が上がった」と一般化はしない)。

## フォールバック経路(FALLBACK-CRITERIA.md)との照合

`FALLBACK-CRITERIA.md`の「確定失敗」定義(`testsPassed==false` かつ `recoveryActions`に`proposalRepair`
かつ `harnessResult=="HARNESS_FAIL"`)に一致する課題は**0件**(10件全て`testsPassed:true`のため、
そもそも対象外)。したがって今回のバッチからはGlimmerフォールバックへ回す新規の確定失敗は発生しなかった。

**フォールバック回収率の標本は`eval/glimmer-compare-20261227/FALLBACK-RESULTS.md`記載のs-180の1件
(n=1)のまま変わらない。** 5件に達するまで回収率は計算しない、という事前固定基準を維持する
(正直な記録: 今回は確定失敗が無かったため、n=1のままである)。

## 証拠

- 10件全ての`kpi.json`(`testsPassed`・`holdout`・`proxySuccess`・`falseSuccess`・`seconds`・
  `harnessResult`・`recoveryActions`)を実行直後に直接確認した(本ファイルの数値はその転記)。
- 実行プロセス: PID 32220(`run_realistic17_batch.sh`)、`ps`で生存確認・`ALL_DONE`到達・
  `exit=0`×10を`/tmp/realistic17-batch.log`で確認。
- 各課題実行前の`/slots`応答(`is_processing: false`、10件全て)と、環境変数除去の実行時証拠
  (除去前のCLAUDE*/AI_AGENT*変数12個の一覧、10件全て)。
- 1回目の失敗原因の実機再現(`curl`で「Conflicting thinking settings」エラーを直接確認)と、
  修正後のテストスイート全通過・アーキテクチャチェック・実機スモークテストの結果(コミット`02de650`)。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`の変更なし(`git status`で確認)。
