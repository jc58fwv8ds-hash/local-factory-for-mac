# realistic18バッチ: 本番実行 結果(2026-12-27(日))

判定基準は`PREREGISTRATION.md`(実行前に固定、変えていない)。**この結果は成功率113/150にも、
realistic16・17・Stage結果にも、Glimmerフォールバック集計にも混ぜない。** 別集計として本ファイルに
のみ記録する。

## 実行条件(実績)

- モデル: `backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf`
  (現行主力、本物の推論、コミット`02de650`適用後——`enable_thinking`/`reasoning_effort`競合修正済み)。
- 環境変数除去: `eval/realistic18-20261227/run_task_clean_env.sh`(realistic17と同一機構、`CLAUDE*`/
  `AI_AGENT*`/`CODEX*`/`GEMINI_CLI*`/`CURSOR_*`を`env -u`で除去)を10件全てに一貫適用(除去前の変数
  一覧・除去後の実行の両方をログに記録、`/tmp/realistic18-batch.log`、作業用ログのためコミットしない)。
- 各課題の実行直前に`/slots`で`is_processing: false`を確認してから実行(10件全て確認済み)。
- 1課題1回のみ実行(再試行なし)。電源AC・100%を確認済み(実行開始前)。
- 実行プロセス: PID 61354(`run_realistic18_batch.sh`)。`ps`で生存確認しながら本ターン内で
  `ALL_DONE`到達・プロセス終了まで実地でポーリングし、各課題`exit=0`であることを確認した。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`には一切触れていない。

## 結果一覧

| id | シナリオ | testsPassed | holdout | proxySuccess | falseSuccess | recoveryActions | 所要時間 |
|---|---|---|---|---|---|---|---|
| s-196 | ToDo永続化往復でisDoneが落ちるバグ | true | PASS | **true** | false | なし | 185.4秒 |
| s-197 | 設定v1→v2移行の通知設定マッピング誤り | true | PASS | **true** | false | clauseReplan×2 | 220.3秒 |
| s-198 | 接続状態機械がerrorから再接続できない | true | PASS | **true** | false | なし | 192.1秒 |
| s-199 | リトライ/バックオフの上限判定が1回早い | true | PASS | **true** | false | なし | 131.4秒 |
| s-200 | カート集計(割引・負値クランプ、2ファイル) | true | PASS | **true** | false | なし | 125.2秒 |
| s-201 | 一覧へのページング機能追加(新機能、2ファイル) | true | PASS | **true** | false | なし | 152.2秒 |
| s-202 | イベントスケジューラーの重複排除境界バグ(2ファイル) | true | PASS | **true** | false | なし | 133.4秒 |
| s-203 | TTLキャッシュの期限切れ・ストレージ削除漏れ(2ファイル) | true | PASS | **true** | false | なし | 191.2秒 |
| s-204 | フォーム検証のエラー種別混同・送信可否誤り(2ファイル) | true | PASS | **true** | false | なし | 214.4秒 |
| s-205 | 通知キュー+配信トラッカーの相互作用バグ(2ファイル) | true | PASS | **true** | false | なし | 225.9秒 |

**集計: 10/10 成功(proxySuccess)、0/10 失敗、偽成功 0件。**

判定根拠はすべて`kpi.json`自身の`testsPassed`/`holdout`/`proxySuccess`/`falseSuccess`/`recoveryActions`/
`harnessResult`フィールドをそのまま使用した(手で再計算していない)。

## 読み方の注意(単発観測で断定しない)

realistic17(単発関数パズル中心)が10/10だったのに続き、本バッチ(実作業・複数ファイル中心、6/10が
`multiFile:true`)でも10/10だった。これは「Qwen4がこの難易度帯では常に成功する」という一般化の根拠には
**しない**——2バッチ・計20件という限られた標本であり、課題の難易度・曖昧さの作り込み次第で結果は
変わりうる。realistic16ではs-180で`maxEdits`の余裕不足により実際に失敗が発生しており、課題設計の
質によって結果が変動することは既に実証済みである。recoveryActionsが使われたのは1件(`s-197`)のみで、
realistic17(6/10で何らかの修復機構を使用)より一発成功の比率が高かった——これも今回の10件固有の
観測として記録するに留め、「複数ファイル課題の方が一発成功しやすい」等の一般化はしない。

## フォールバック経路(FALLBACK-CRITERIA.md)との照合

`FALLBACK-CRITERIA.md`の「確定失敗」定義(`testsPassed==false` かつ `recoveryActions`に`proposalRepair`
かつ `harnessResult=="HARNESS_FAIL"`)に一致する課題は**0件**(10件全て`testsPassed:true`のため、
そもそも対象外)。したがって今回のバッチからも新規の確定失敗は発生しなかった。

**フォールバック回収率の標本は`eval/glimmer-compare-20261227/FALLBACK-RESULTS.md`記載のs-180の1件
(n=1)のまま変わらない。** 5件に達するまで回収率は計算しない、という事前固定基準を継続する。

## 証拠

- 10件全ての`kpi.json`(`testsPassed`・`holdout`・`proxySuccess`・`falseSuccess`・`seconds`・
  `harnessResult`・`recoveryActions`)を実行直後に直接確認した(本ファイルの数値はその転記)。
- 実行プロセス: PID 61354、`ps`で生存確認・`ALL_DONE`到達・`exit=0`×10を`/tmp/realistic18-batch.log`
  で確認(本ターン内でプロセス終了まで実地ポーリングして待機、推測・記憶に頼らず確認した)。
- 各課題実行前の`/slots`応答(`is_processing: false`、10件全て)と環境変数除去の実行時証拠
  (除去前のCLAUDE*/AI_AGENT*変数12個の一覧、10件全て)。
- 実行後`/slots`: `is_processing:false`、Qwen4本番構成のまま変更なし(スワップ不要だったため)。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`の変更なし(`git status`で確認)。
