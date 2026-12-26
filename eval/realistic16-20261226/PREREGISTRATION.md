# realistic16バッチ 成功率再測定: 判定基準(実行前に固定)

対象: `tasks/s-176.json`〜`s-185.json`(10件)。全件、設計段階で`validate_suite.py --dynamic`により
initial(build ok/test fail)・reference+holdout(ok)・plausibleWrong(ある場合、acceptance pass/holdout
fail)を実機(サンドボックス)確認済み(コミット履歴参照)。

## 実行方法(固定)

```
.build/debug/HarnessKernelPilot --suite-task "$(pwd)" eval/realistic16-20261226/tasks/s-NNN.json \
  "backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf" \
  <出力先>
```

- モデル: rem5/Qwen4-35B-A3B(現行主力、本物のモデル呼び出し)。
- examiner: 既定ON(「Product条件」、第15バッチと同じ条件)。
- 1課題1回のみ実行(再試行しない)。失敗も含めてそのまま記録する。
- 環境変数は`eval/b5-runner/run_suite.py`の`_measurement_environment()`と同じ方針で、`CLAUDE*`/`AI_AGENT*`等
  このセッション自身のCLIツール系変数を除去してから起動する(無関係な権限エラーによる計測汚染を防ぐため)。
- 各課題の実行前に、rem5の`/slots`で`is_processing: false`を確認し、空いていなければ無理に並行実行せず待つ
  (監督指示どおり)。

## 判定基準

- `testsPassed`(見えるテスト合格) かつ `holdout == "PASS"` → **成功**。
- `testsPassed` かつ `holdout == "FAIL"` → **偽成功**(見えるテストは通ったが隠しテストで不合格)。
- `testsPassed == false` → **失敗**(ビルド不能または見えるテスト不合格のまま)。
- `kpi.json`の`proxySuccess`/`falseSuccess`フィールドをそのまま判定の根拠とする(ツール自身が算出する値、
  手で再計算しない)。

## 既存指標との分離(厳守)

この10件の結果は、成功率113/150(第1〜15バッチ)にも、Stageの結果にも**混ぜない**。別集計として
`RESULTS.md`に記録する。batch番号は「第16バッチ」として記録するが、113/150の累計には加算しない
(小課題トラックの既存運用と区別するための新規追跡として扱う)。
