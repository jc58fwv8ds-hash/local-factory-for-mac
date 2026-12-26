# Glimmer 1.5フォールバック通し経路: 実装・検証結果(2026-12-27)

採用基準は`FALLBACK-CRITERIA.md`(実行前に固定、変えていない)。**この結果は成功率113/150にもStage結果にも
混ぜない。** 別集計として本ファイルにのみ記録する。

## 実装

`eval/glimmer-compare-20261227/run_fallback.sh` — Qwen4の「確定失敗」(`FALLBACK-CRITERIA.md`で定義:
`testsPassed==false` かつ `recoveryActions`に`proposalRepair` かつ `harnessResult=="HARNESS_FAIL"`)が
起きた課題を、Glimmer 1.5へ回して再試行する通し経路。処理順序:

1. 事前確認: ポート8088で現在Qwen4が稼働中であること、`/slots`が`is_processing:false`であることを確認
   (満たさなければ`ABORT`して何もしない)。
2. Qwen4停止(SIGTERM→プロセス終了待ち)。
3. Glimmer起動(`PREREGISTRATION.md`の固定起動コマンドと同一、投機的デコードなし)。
4. 対象課題を`HarnessKernelPilot --suite-task`でGlimmerに対して実行。
5. Glimmer停止。
6. Qwen4を本番構成(`--spec-type draft-mtp,ngram-simple`等を含む全フラグ)で再起動。
7. `/slots`で`speculative:true`かつ`is_processing:false`を確認できなければ`RESTORE_FAILED`で異常終了
   (スクリプト自身が復旧失敗を検知する)。

各ステップの所要時間を`date`で実測し標準出力に記録する(本ファイルの数値はその実行ログからの転記)。

## 検証実行: s-180(唯一の既知の確定失敗)

`s-180`(行列の渦巻き順走査、`maxEdits:1`/`maxLines:4`)はrealistic16 production run(コミット`99e0b29`)で
Qwen4が実際に`testsPassed:false`・`recoveryActions:["proposalRepair"]`・`harnessResult:"HARNESS_FAIL"`と
なった、`FALLBACK-CRITERIA.md`の定義に一致する唯一の既知の確定失敗事例。この1件に対して`run_fallback.sh`を
実行した(2026-12-26T19:19 JST起動、出力先`/tmp/glimmer-fallback-out/`)。

### 実測結果

| ステップ | 実測時間 |
|---|---|
| Qwen4停止 | 1.03秒 |
| Glimmer起動(`/health` ok まで) | 8.18秒 |
| 課題実行(Glimmer、s-180) | 640.75秒 |
| Glimmer停止 | 1.03秒 |
| Qwen4復旧(`/health` ok まで) | 14.30秒 |
| **合計(切替コスト+実行)** | **約665.3秒**(`FALLBACK-CRITERIA.md`の1800秒上限に対して十分小さい) |

Glimmer側の`kpi.json`: `testsPassed: true`, `holdout: "PASS"`, `proxySuccess: true`, `falseSuccess: false`,
`seconds: 635.06`(課題実行そのものの時間)。

復旧確認: スクリプト終了時`/slots` → `[{"id":0,"n_ctx":49152,"speculative":true,"is_processing":false}]`
→ **`RESTORE_OK`**(スクリプト自身の判定、exit code 0)。手動でも再確認済み(本報告の直前に`/slots`を
再取得し同じ結果)。

### 判定(回収率、n=1であることを明記)

**この1件についてはフォールバックが成功した(確定失敗 → Glimmerで`proxySuccess:true`)。**

ただし`FALLBACK-CRITERIA.md`で事前固定した通り、**回収率の基準(5件以上でのみ計算)にはまだ届いていない
(n=1)**。この1件だけで「フォールバックは有効」と断定することはしない(単発観測で断定しない、という
監督指示に従う)。今後のバッチで新たな確定失敗が発生するたびに、同じ`run_fallback.sh`で追加のフォールバック
試行を記録し、5件に達した時点で初めて回収率(60%基準)を計算する。

## realistic17バッチ(2026-12-27)との照合: 新規確定失敗なし

`eval/realistic17-20261227/RESULTS.md`の本番実行(10件、2026-12-27実施)を`FALLBACK-CRITERIA.md`の
確定失敗定義と照合した。10件全てが`testsPassed:true`(`proxySuccess:true`)であり、`testsPassed==false`
を満たす課題が1件も無かったため、定義上そもそもフォールバック対象になり得なかった。

**正直な記録: 今回のバッチでは確定失敗が0件発生したため、フォールバックの累計標本数は変わらず
n=1(s-180)のままである。** 回収率の計算(5件以上必要)にはまだ届いていない。これは「フォールバックが
不要になった」ことを意味しない——単に今回のバッチで確定失敗の条件に一致する事例が出なかっただけであり、
今後のバッチで確定失敗が発生するたびに本ファイルへ追記し、5件に達した時点で回収率を計算する方針を継続する。

## realistic18バッチ(2026-12-27)との照合: 新規確定失敗なし

`eval/realistic18-20261227/RESULTS.md`の本番実行(10件、実作業形の課題、2026-12-27実施)を
`FALLBACK-CRITERIA.md`の確定失敗定義と照合した。10件全てが`testsPassed:true`(`proxySuccess:true`)
であり、`testsPassed==false`を満たす課題が1件も無かったため、定義上そもそもフォールバック対象に
なり得なかった。

**正直な記録: 今回もフォールバックの累計標本数は変わらずn=1(s-180)のままである。** realistic17・18
と2バッチ連続で確定失敗が0件なのは、Qwen4がこの難易度帯の課題に対して安定して成功しているという
観測であって、フォールバック機構自体の評価が進んだわけではない——回収率はn=1のままで計算不能
(5件以上必要)。今後、確定失敗が発生する課題(より難しい・曖昧な課題、あるいは`maxEdits`等が
タイトな課題)が出るたびに本ファイルへ追記する方針を継続する。

## 証拠

- `run_fallback.sh`実行ログ全文(標準出力、上記表の数値の出典)。
- Glimmer側`kpi.json`全文(`/tmp/glimmer-fallback-out/s-180-2026-12-26t191911z/kpi.json`、作業用ディレクトリ
  のため本リポジトリにはコミットしない)。
- 実行後`/slots`応答(`speculative:true`、`is_processing:false`、2回確認——スクリプト自身の判定と、
  本報告直前の手動確認)。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`の変更なし(`git status`で確認)。
