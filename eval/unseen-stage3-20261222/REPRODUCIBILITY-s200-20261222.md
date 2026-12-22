# s-200 再現性確認 (2026-12-22, 案A手順をStage 3の発見②へ適用)

## 目的
`RESULTS.md`の「Finding #2」で、baseline側のみs-200(CSVクォート解析)が`failed:replanRepeated`
(本物の失敗、環境無効ではない)となり、current側は同じ課題を初回で成功した件について、
「単発観測であり断定できない」と明記した。Stage 2のs-187と同じ手順(N=3+3)で検証する。

## 条件
`PREREGISTRATION.md`と同一。candidate=本branch HEAD(`e8f5833`)、baseline=`2e3079a`
(Stage 3と同一)。s-200のみ(`--only s-200`)をcurrent側3回・baseline側3回、逐次実行。

## 結果

| | current (×3) | baseline (×3) |
|---|---|---|
| proxySuccess | **3/3 True** | **3/3 True** |
| firstPass | 3/3 PASS | 3/3 PASS |
| `examinerRepair`の発火 | 1/3 (current-2、本物の欠陥 `examiner_counterexampleDoubleQuotesInUnquotedField` を確認・修理成功) | 1/3 (baseline-2) |
| `failed:replanRepeated` | **0/3** | **0/3** |

生データ: `results/reproducibility-s200-{current,baseline}-{1,2,3}.jsonl`。

## 結論

**Stage 3本番で観測したbaseline側のみの`replanRepeated`失敗は再現しなかった。** 新たに実行した
baseline 3回はいずれも成功し(firstPass PASS、proxySuccess True)、Stage 3本番の1回だけが
`modelFirstPass: FAIL`→`requirementReplan`失敗→`replanRepeated`という、他の5回(今回の6回+
Stage3本番のcurrent 1回)とは異なる結果だった。

これは、s-187の時と同じ結論に至る: **「today's fixesがcurrent/baseline間に系統的な差を
生んでいる」という仮説は、現時点のデータでは支持されない。** 最も単純な説明は、s-200
(クォート対応のCSVパーサという、本物のアルゴリズムを要する課題)自体がモデルにとって
境界線上の難易度であり、サンプリングによって初回パスが成功したり失敗したりする、という
確率的なばらつきである。むしろ興味深いのは、今回6回中2回(current-2、baseline-2)で
examinerRepairが発火し、どちらも本物の欠陥(ダブルクォートのエスケープ関連)を確認・修理した
点で、s-200がexaminer/repairパイプラインを実際に試す課題として機能していることが、
再現性確認を通じてさらに裏付けられた。

## 範囲の明言
- s-200という1課題のみの再現性確認であり、Stage 3の他9課題に一般化するものではない。
- N=3+3(新規)+Stage 3本番の1回という限られた試行数での判断であり、将来の追試で異なる
  結果が出る可能性は排除できない。
