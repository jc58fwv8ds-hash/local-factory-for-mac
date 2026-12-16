# 関門失敗型の再測定（2026-12-17（木））

関門緩和（コミット d9524e5: 計画・提案・検証関門の実行証拠への寄せ、
境界列挙検証＋型検証 re-ask、計画の出力契約）の効果測定。
第8バッチでは gateRelaxations が一度も発動しなかったため、過去に
ハーネス関門で止まった型の課題だけを再測定した。

## 対象（13件、全て過去ランで関門失敗）

- 計画カバレッジ不全: s-45, s-46, s-53（失敗20件診断）、s-86, s-90（第7バッチ）
- 提案却下: s-33, s-37, s-72（診断）、s-87（第7バッチ）
- 再計画の繰り返し: s-36（診断）
- 検証で要件未達: s-30, s-56, s-80（診断）

課題は凍結済みスイート（realistic〜realistic7）をそのまま使い、
`run_suite.py --only <id>` で1件ずつ実行。生データは
`work/gate-remeasure-20261217/`（gitignore 対象）。

## 環境

- rem5 health ok、暖機確認: 200トークン生成 4.79秒（2回目、思考オフ・温度0）。
  load average 2.4〜5.2、ENVIRONMENT_INVALID なし。
- 電源はバッテリー駆動（開始72%→終了55%）。AC未接続だった点は記録に残す。
- ハーネス d9524e5 以降（HEAD 3f6f930）。GUI等の未コミット変更63件には触れていない。

## 結果: 9/13 合格（過去ランは定義上 0/13）

| id | 元の関門 | 今回 | 秒 | 回復アクション |
|---|---|---|---|---|
| s-30 | 検証 | PASS | 88 | clauseReplan(planSelfContradiction) |
| s-33 | 提案却下 | failed:proposal | 41 | anchorRepair |
| s-36 | 再計画繰り返し | PASS | 72 | なし |
| s-37 | 提案却下 | failed:verification | 103 | requirementReplan, anchorRepair, repeatedReplan, compilerRepair |
| s-45 | 計画カバレッジ | PASS | 65 | なし |
| s-46 | 計画カバレッジ | PASS | 94 | clauseReplan(planContract) |
| s-53 | 計画カバレッジ | 偽成功（隠しFAIL） | 61 | なし |
| s-56 | 検証 | PASS | 118 | clauseReplan(planContract) |
| s-72 | 提案却下 | failed:proposal | 142 | clauseReplan, proposalRepair, requirementReplan, anchorRepair |
| s-80 | 検証 | PASS | 71 | runtimeRepair |
| s-86 | 計画カバレッジ | PASS | 337 | clauseReplan×2, requirementReplan, anchorRepair, repeatedReplan |
| s-87 | 提案却下 | PASS | 69 | なし |
| s-90 | 計画カバレッジ | PASS | 90 | clauseReplan(OBJECTIVE_CLAUSE_UNCOVERED) |

合計1350秒、1件平均103.8秒（s-86の337秒が押し上げている）。

型別:
- 計画カバレッジ 5件: 合格4・偽成功1・関門停止0
- 提案却下 4件: 合格1（s-87）・関門停止3（s-33, s-72 は提案、s-37 は検証で停止）
- 再計画繰り返し 1件: 合格
- 検証 3件: 全件合格

## 読み取り（推測と分ける）

- 関門で止まる形は 13/13 → 3/13 に減り、9件が隠しテストまで合格した（実測）。
- ただし gateRelaxations は今回も全件空で、緩和経路そのものは発動していない。
  効いたのは d9524e5 の他の部分と見られる: planContract re-ask が
  s-46・s-56 で発動して合格、計画プロンプトの境界列挙指示の変更など。
  実行ごとのばらつき（温度0でも生成は完全には決定的でない）の寄与は
  分離できていない。
- 残る関門停止は提案側に集中する（s-33, s-72 の anchor 不一致、
  s-37 は検証まで進んで停止）。proposalRepairFollowUp の発動記録はなく、
  提案関門の緩和はまだ実績がない。
- s-53 は関門停止から偽成功に変わった（`memo.` の拡張子境界取りこぼし）。
  関門を通す分、境界取りこぼしが偽成功として表面化する例で、
  境界列挙検証の対象そのもの。
- 累計成功率（55/80）にはこの再測定を含めない（既出課題の再測定のため）。
