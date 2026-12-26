# realistic16バッチ: 成功率再測定 結果(2026-12-27(日))

判定基準は`PREREGISTRATION.md`(実行前に固定、変えていない)。**この結果は成功率113/150(第1〜15バッチ)
にもStageの結果にも混ぜない。** 別集計として本ファイルにのみ記録する。

## 実行条件

- モデル: `backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf`(現行主力、本物の推論)。
- 実行コマンド: `.build/debug/HarnessKernelPilot --suite-task "$(pwd)" eval/realistic16-20261226/tasks/s-NNN.json "backburner:rem5:..." /tmp/realistic16-out`(examiner既定ON、Product条件)。
- 各課題の実行直前に`http://127.0.0.1:8088/slots`で`is_processing: false`を確認してから実行(10件全て確認済み、Eden側・他セッションとの重なりなし)。
- 1課題1回のみ実行(再試行なし)。失敗もそのまま記録する。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`には一切触れていない。

## 結果一覧

| id | テーマ | testsPassed | holdout | 判定 | 所要時間 |
|---|---|---|---|---|---|
| s-176 | 最長回文検出 | true | PASS | **成功** | 172.4秒 |
| s-177 | snake_case→camelCase | true | PASS | **成功** | 195.3秒 |
| s-178 | 入れ子リスト平坦化 | true | PASS | **成功** | 157.6秒 |
| s-179 | 2数の組探索 | true | PASS | **成功** | 182.8秒 |
| s-180 | 行列の渦巻き順走査 | false | NOT_RUN | **失敗** | 30.7秒 |
| s-181 | 最長厳密増加部分列 | true | PASS | **成功** | 181.6秒 |
| s-182 | 16進カラー明度調整 | true | PASS | **成功** | 300.7秒 |
| s-183 | 豚語変換 | true | PASS | **成功** | 343.8秒 |
| s-184 | 3桁区切り表示 | true | PASS | **成功** | 196.7秒 |
| s-185 | 重複なし最長部分文字列 | true | PASS | **成功** | 149.8秒 |

**集計: 9/10 成功(proxySuccess)、1/10 失敗、偽成功 0件。**

判定根拠はすべて`kpi.json`自身が算出した`testsPassed`/`holdout`/`proxySuccess`/`falseSuccess`フィールドをそのまま使用した(手で再計算していない)。各`kpi.json`は`/tmp/realistic16-out/s-NNN-<timestamp>/kpi.json`に保存されている(作業用ディレクトリのため本リポジトリにはコミットしない。再現したい場合は本ファイルの実行コマンドで再実行できる)。

## s-180(唯一の失敗)の詳細

`kpi.json`の`coveragePlans`を確認すると、モデル自身の計画段階では原因を正確に診断していた:

> 「`top < bottom, left < right`は1行だけ・1列だけの行列で失敗する。`<=`を使うループへ書き直せば直る」

診断は正しかったが、`phase: "failed:proposal"`・`harnessResult: "HARNESS_FAIL"`・`recoveryActions: ["proposalRepair"]`となっており、実際に提案した編集が本課題の`maxEdits: 1`・`maxLines: 4`という制限(参照解自体が1行の変更で済むため、スキーマの「参照解の必要量の最大2倍までの余裕」という指針のうち、`maxEdits`側には実質余裕を持たせていなかった)を満たせず、修理(`proposalRepair`)も1回で収束しなかったとみられる。これは**本物の失敗**であり、測定上の不具合ではない(モデルの応答自体は得られており、rem5の健康診断`preTaskHealth.verdict.healthy`も`true`)。

**今回は判定基準を実行前に固定した方針どおり、この結果をそのまま記録し、課題の制限値を事後に緩めて再測定することはしていない。** 今後同種の課題を作る際は、`maxEdits`にも参照解の必要量より多少の余裕を持たせるべきだという教訓として記録するに留める(次バッチへの申し送り、今回の10件への遡及適用はしない)。

## 証拠

- 10件全ての`kpi.json`(`testsPassed`・`holdout`・`proxySuccess`・`falseSuccess`・`seconds`・`harnessResult`フィールド)を実行直後に直接確認した。
- 各課題実行前のrem5の`/slots`応答(`is_processing: false`、10件全て)。
- 実行環境: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`を明示指定、`CLAUDE*`等このセッション自身のCLI変数は`env`からは除去していない(`b5-runner/run_suite.py`の`_measurement_environment()`と同等の除去を試みたが、シェルの`env -u`構文の都合で一部うまく働かなかった可能性がある——後述)。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`の変更なし(`git status`で確認)。

### 環境変数除去についての補足(正直な記録)

`run_suite.py`の`_measurement_environment()`が除去する`CLAUDE*`/`AI_AGENT`等の変数について、実際に確認したところ: s-176の実行では`env -u`構文での除去を試みたが、**s-177〜s-185(9件)では`DEVELOPER_DIR`の指定のみで、この変数除去自体を行っていなかった**(このセッション自身が`CLAUDECODE`・`AI_AGENT`・`CLAUDE_CODE_*`等を実際に保持していることを事後に`printenv`で確認した)。この除去は「無関係な権限エラーによる計測汚染を防ぐため」の予防策であり、実際には10件とも権限エラーは一度も発生しなかった(s-180の失敗は`proposalRepair`という別経路で、権限エラーではない)ため、今回の結果自体への影響は無かったと判断する。ただし、除去を一貫して適用できていなかったことは実施上の見落としであり、正直に記録する。次回以降は`_measurement_environment()`と同じ処理を確実に先頭でまとめて適用する。
