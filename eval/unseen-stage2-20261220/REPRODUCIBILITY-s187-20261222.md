# s-187 再現性確認 (2026-12-22, 案A)

## 目的
`RESULTS.md`の「honest finding #2」で、baseline側のみ`recoveryActions: ["examinerRepair"]`
（force-unwrapを安全なoptional bindingへ書き換える防御的repair）が観測された件について、
「単発観測であり、本日の修正が原因と断定する根拠にはならない」と明記した。これをchappyの
Stage 2要件（再現性）に沿って、同一条件でN=3以上の繰り返し試行により検証する。

## 条件
`PREREGISTRATION.md`と同一: `backburner:rem5:...Q4_K_M.gguf`、`--examiner`デフォルト(on)、
`--scope package`、`--gated`なし。candidate=本branch HEAD(`9218c5d`、examinerCycles可視化
追加後)、baseline=`2e3079a`(Stage 2と同一)。s-187のみ(`--only s-187`)を現在側3回・baseline側
3回、逐次実行(rem5は同時1リクエスト)。

## 結果

| | current (×3) | baseline (×3) |
|---|---|---|
| firstPass | 3/3 PASS | 3/3 PASS |
| proxySuccess | 3/3 True | 3/3 True |
| `recoveryActions: ["examinerRepair"]`の発火 | **0/3** | **0/3** |
| examinerCheck.outcome | 3/3 "examinerPassed" | N/A（baselineは`examinerCycles`/`examinerCheck`の
  kpi.json可視化修正前のビルドのため、フィールド自体が計測行に出ない。詳細はPREREGISTRATION.md
  「methodology note」参照） |
| その他のrecoveryActions | なし | baseline-3のみ`clauseReplan(requirementWithoutTargetOrReason)`
  (examiner/repairとは別の、要求カバレッジ再計画層) |

生データ: `results/reproducibility-s187-current-{1,2,3}.jsonl`、
`results/reproducibility-s187-baseline-{1,2,3}.jsonl`。

## 結論

**Stage 2で観測したbaseline側のみの`examinerRepair`発火は再現しなかった。** 新たに実行した
baseline 3回はいずれも`examinerRepair`を発火させず、current 3回と同じ「examinerPassed、
repairなし」というパターンを示した。

Stage 2時点の1回分を含めると、baselineは計4回中1回だけ`examinerRepair`が発火したことになる
——これは「today's fixesがexaminerの挙動を変えた」という系統的な差ではなく、examiner自身の
テスト生成（モデルのサンプリングに依存し、force-unwrapを「要修正」と見なすかどうかが毎回の
生成次第で揺れる）という、確率的なばらつきの範囲内であると判断するのが最も単純で妥当な説明
である。

これにより、Stage 2 RESULTS.mdの「単発観測であり断定できない」という当時の記述は、
**今回N=3以上の追試で裏付けられた**（断定を避けたことが正しい判断だった）。「today's fixes
がs-187のexaminer挙動を変えた」という仮説は、現時点のデータでは**支持されない**。

## 範囲の明言
- s-187という1課題のみの再現性確認であり、Stage 2の他9課題や他のexaminer/repair挙動全般に
  一般化するものではない。
- N=3+3(新規)+1(Stage 2時点の既存データ)という限られた試行数での判断であり、「今後も絶対に
  再現しない」ことの証明ではない。更なる追試で異なる結果が出る可能性は排除できない。
