# Qwen4(rem5) vs Glimmer 1.5 比較評価: 結果(2026-12-27(日))

判定基準・モデル配置・量子化条件は`PREREGISTRATION.md`(実行前に固定、変えていない)。**この結果は成功率
113/150にもStageの結果にも混ぜない。** 別集計として本ファイルにのみ記録する。

## 実行条件(実績)

- 同一10課題(`eval/realistic16-20261226/tasks/s-176.json`〜`s-185.json`)。
- Qwen4側: `eval/realistic16-20261226/RESULTS.md`のproduction run結果(コミット`99e0b29`)をそのまま転記(再実行していない。同一ハーネス・同一課題・同一条件のため比較に使える)。
- Glimmer側: `backburner:rem5:$HOME/Models/muse-glimmer-1.5-30b/Muse-Glimmer-1.5-30B-Q4_K_M.gguf`、
  `.build/debug/HarnessKernelPilot --suite-task "$(pwd)" eval/realistic16-20261226/tasks/s-NNN.json "backburner:rem5:..." /tmp/glimmer-compare-out`。
  各課題実行直前に`/slots`で`is_processing: false`を確認(10件全て確認済み)。1課題1回のみ実行(再試行なし)。
- 2026-12-26〜27にかけて、ハーネス側の実バグを1件発見・修正した上で計測(下記「ハーネス修正」参照)。
  修正はGlimmer側の10件全てに適用済み(修正前に走ったのはs-176の最初の1回だけで、これは`noGeneration`で
  即失敗しており結果に含めていない——修正後に再実行した値のみ採用)。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`には一切触れていない。

## 結果一覧

| id | テーマ | Qwen4: 判定/時間 | Glimmer 1.5: 判定/時間 |
|---|---|---|---|
| s-176 | 最長回文検出 | 成功 / 172.4秒 | 成功 / 603.8秒 |
| s-177 | snake_case→camelCase | 成功 / 195.3秒 | 成功 / 766.2秒 |
| s-178 | 入れ子リスト平坦化 | 成功 / 157.6秒 | 成功 / 608.9秒 |
| s-179 | 2数の組探索 | 成功 / 182.8秒 | 成功 / 603.2秒 |
| s-180 | 行列の渦巻き順走査 | **失敗** / 30.7秒 | **成功** / 721.8秒 |
| s-181 | 最長厳密増加部分列 | 成功 / 181.6秒 | 成功 / 511.2秒 |
| s-182 | 16進カラー明度調整 | 成功 / 300.7秒 | 成功 / 1444.0秒 |
| s-183 | 豚語変換 | 成功 / 343.8秒 | 成功 / 807.5秒 |
| s-184 | 3桁区切り表示 | 成功 / 196.7秒 | 成功 / 757.5秒 |
| s-185 | 重複なし最長部分文字列 | 成功 / 149.8秒 | 成功 / 858.8秒 |

**集計:**
- Qwen4: 9/10 成功(proxySuccess)、1/10 失敗(s-180)、偽成功 0件。
- **Glimmer 1.5: 10/10 成功(proxySuccess)、0/10 失敗、偽成功 0件。**

判定根拠はすべて`kpi.json`自身の`testsPassed`/`holdout`/`proxySuccess`/`falseSuccess`フィールドをそのまま
使用した(手で再計算していない)。Glimmer側の各`kpi.json`は`/tmp/glimmer-compare-out/s-NNN-<timestamp>/kpi.json`
に保存されている(作業用ディレクトリのため本リポジトリにはコミットしない)。

## s-180: Qwen4とGlimmerで判定が分かれた唯一の課題

Qwen4は`maxEdits: 1`・`maxLines: 4`の制約を満たす編集を提案できず(`phase: "failed:proposal"`、
`recoveryActions: ["proposalRepair"]`で1回では収束せず)、`harnessResult: "HARNESS_FAIL"`となった
(診断自体は`coveragePlans`上で正しかった——詳細は`eval/realistic16-20261226/RESULTS.md`参照)。

Glimmerは同一制約下で`testsPassed: true`・`holdout: "PASS"`・`proxySuccess: true`となり、成功した。
これは「Qwen4が診断は正しいが制約内に収まる編集を出せなかった」課題でGlimmerが成功した、という**1件の
具体的な差分**であり、他に根拠を広げず、この1件の事実としてのみ記録する(「Glimmerの方が優れている」という
一般化はこの1件だけでは行わない——冒頭の標準方針どおり、単一観測からの結論は禁止)。

## 速度について(読み方の注意、事前登録どおり)

Glimmer側は全10件でQwen4より遅い(最速でもQwen4の最遅課題の約1.5倍、最も差が開いたs-182では約4.8倍)。
ただし`PREREGISTRATION.md`に明記した通り、この比較には次の非対称性があり、**そのまま「Glimmerは遅いモデルだ」
という結論には直結しない**:

1. **アーキテクチャが違う**: Qwen4はMoE(総35B・活性化約3B/トークン)、Glimmerは30B denseで全パラメータを
   毎トークン計算する。dense 30BはMoE 35B(活性化3B)より1トークンあたりの計算量が本質的に大きい。
2. **投機的デコードの有無が非対称**: Qwen4は`--spec-type draft-mtp,ngram-simple`で投機的デコードを使っているが、
   Glimmer側はドラフトモデル未検証のため使っていない(事前登録で明記済みの既知の制約)。投機的デコードは
   ヒット率次第で数十%の高速化になりうるため、この差の一部(全部ではない)は「同条件比較」になっていない。
3. Glimmer側は`reasoning_content`に相当量のトークンを消費してから`content`を出す挙動が確認されている
   (ハーネス修正の節を参照)。これも素のトークン生成速度とは別の「reasoningオーバーヘッド」であり、
   速度差に寄与している可能性がある(切り分けの実測はしていない——これ以上の分解は今回のスコープ外)。

**結論として言えること(実測のみ):** Glimmer 1.5はこの10課題で実際に動作し、Qwen4と同等以上の正答率
(10/10 vs 9/10、かつQwen4が落とした課題で成功)を示した。速度はQwen4より明確に遅いが、上記3点の
非対称性(アーキ・投機的デコード・reasoningオーバーヘッド)を解消しない限り「Glimmerは本質的に遅い」とは
断定できない——「割に合わない」という結論を今回のデータだけで出すことは、監督からの明示指示により禁止されて
いるため、ここでは出さない。採用可否の判断は監督に委ねる。

## ハーネス修正(今回の副産物、実測で確認・committed)

Glimmer側の最初の1回(s-176)は`ENVIRONMENT_INVALID before start (noGeneration)`で即座に失敗した
(ヘルスチェックの64トークン上限の中で、Glimmerが`reasoning_content`に全予算を使い切り`content`が
空のまま終わっていた——直接の`curl`実測で確認、`finish_reason: "length"`)。

原因はハーネスの`chat_template_kwargs`が`enable_thinking: false`(Qwen系の設定)のみを送っており、
Glimmer側の等価な設定`reasoning_effort: "low"`を送っていなかったこと。`Sources/HarnessCore/InferencePayloadEncoding.swift`
に`reasoning_effort: "low"`を追加(両方送る、認識しないサーバーは無視するだけなので安全)。既存テスト2件
(`Rem5ServerTests.swift`・`BackburnerServerTests.swift`)を更新し、全テストスイート(1082件)通過・
`check_architecture.sh`既知2件のまま・`HarnessCoreChecks`全通過を確認の上でコミット・push済み(`5c220d4`)。
この修正はQwen4側の挙動には影響しない(`enable_thinking: false`は変更していない)。

## 証拠

- Glimmer側10件全ての`kpi.json`(`testsPassed`・`holdout`・`proxySuccess`・`falseSuccess`・`seconds`)を
  実行直後に直接確認した(本ファイルの数値はその転記)。
- 各課題実行前のrem5の`/slots`応答(`is_processing: false`、10件全て)。
- rem5実在確認: `~/rem5-serve/bin/llama-server --version` → `0.9.0-dev (build 64, commit 93c13463c)`。
- Glimmer GGUF実在確認: ダウンロード後のマジックバイト(`GGUF`+version 3)、curl `100%`完了、ファイルサイズ
  19,246,235,712バイト一致。
- ハーネス修正のコミット: `5c220d4`(push済み)。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`の変更なし(`git status`で確認)。
