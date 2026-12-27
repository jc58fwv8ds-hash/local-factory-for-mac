# realistic27バッチ: 依存の深さ(3ファイル連鎖)の実測(2026-12-27(日))

`eval/coverage-audit-20261227/AUDIT-UPDATE-20261227-1730.md`で選定した軸。realistic26では
ファイル数(6)は上げたが、編集はいずれも2ファイルに留まり、複雑な判定ロジック自体は既存の
正しいコードを呼ぶだけで済んだ(依存の深さは実質1ホップ)。今回はファイル数を同程度(7)に保ったまま、
**新しい振る舞いを3ファイルの呼び出し連鎖(Service→Validator→Calculator)全てに渡って、モデル
自身が一貫して組み立てる必要がある**設計にし、依存の深さだけを変数として上げる。結果は成功率
113/150・realistic16〜26・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも**混ぜない**。

## 固定HEAD

事前登録はコミット`3c3e285`の後に作成する。本番実行は2課題とも同一バイナリで行う。

## 設計: なぜ「依存の深さ」を測れるか

2課題とも同じ構造: 末端(Calculator/Scorer、新しい分類ロジックを追加)→中間(Validator、末端の
分類結果と別の既存データ(保険対応/最低スコア)を組み合わせて判定)→上位(Service、中間の判定
結果を見てから初めて最終結果を組み立てる)。**3ファイルのどれか1つでも漏れると、可視テストまたは
隠しテストが具体的に落ちる**(実地検証済み、下記):
- Calculator/Scorerだけ直しても、Validatorが新しい分類を呼ばなければ判定は変わらない。
- Validatorまで直しても、Serviceが`.rejected`を無視して常に`.accepted`を返せば結果は変わらない。
realistic26の待機列構造体と異なり、**中間層・末端層のロジックは最初から用意されていない**
(モデル自身が書く)ため、「既存の正しいメソッドを呼ぶだけ」では解けない。

| id | 題材 | 末端(新規ロジック) | 中間(判定) | 上位(結果の組み立て) |
|---|---|---|---|---|
| s-281 | ShipmentTracking | `RateCalculator`(壊れやすい荷物の追加料金・保険要否) | `RouteValidator`(保険要否×配送業者の対応状況) | `ShipmentService`(却下/承認の分岐) |
| s-282 | LoanApproval | `RiskScorer`(信用スコアによるリスク判定・保証人要否) | `ApprovalValidator`(保証人要否×スコア閾値) | `ApprovalService`(却下/承認の分岐) |

ファイル数は両課題とも7(編集対象3・編集不要4: モデル2つ+結果型1つ+集計1つ)で、realistic26(6)と
同程度に保った。

## fixtureの実地検証(モデル不使用、本番実行前に実施済み)

2課題とも2段階で検証した: (1)ベースライン(可視テストのみ)が設計どおり失敗する(s-281: 2/3失敗、
s-282: 2/3失敗)。(2)3ファイル全てを修正した参照実装(隠しテスト込み)を一時的に適用し、可視+隠し
の全テストが合格することを確認した(s-281: 7/7、s-282: 8/8)。参照実装・隠しテストを取り除き
ベースラインへ戻し、コミットするのはベースラインのみ。

## 判定方法

`d85f37e`のholdout機構をそのまま使う(新しい判定ロジックは追加しない)。可視テストは主要な2要求
(末端の新ロジック・上位の却下分岐)の基本ケース、隠しテストは中間層を直接検証する境界ケース・
既存ロジックとの組み合わせ・集計への影響を判定する。各課題1回のみ実行。独立再確認は作業用コピー
で`swift test`を直接再実行して行う。`git diff --stat`で、**3ファイル全てが編集されているか**
(2ファイルだけで部分的に通ってしまっていないか)も確認する。

## 実行方法

```bash
rm -rf /tmp/realistic27-work/s-NNN
cp -R eval/realistic27-20261227/fixtures/s-NNN /tmp/realistic27-work/s-NNN
cd /tmp/realistic27-work/s-NNN && git init -q && git add -A && git commit -q -m baseline && cd -

bash eval/realistic27-20261227/run_task_clean_env.sh "$(pwd)" -- \
  --practical-repo-task /tmp/realistic27-work/s-NNN \
  eval/realistic27-20261227/instructions/s-NNN.txt \
  "backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf" \
  /tmp/realistic27-apps/s-NNN-evidence \
  eval/realistic27-20261227/verify/s-NNN-commands.json \
  "Sources/" "Tests/,Package.swift" swift \
  eval/realistic27-20261227/holdout/s-NNN-HoldoutTests.swift \
  Tests/<TestTarget>Tests/HoldoutTests.swift
```

`clarify`オプションは使わない(`CLARIFY-DECISION-20261227.md`どおり既定off)。モデル: Qwen4本番構成。
実行前に電源AC・負荷を確認する。1課題1回のみ。

## 失敗時・成功時の方針

- 失敗が出た場合: まず3ファイルのうちどこで漏れたか(末端の分類漏れ・中間の判定漏れ・上位の
  分岐漏れ)を切り分ける。`AgentLoop`が自力で検知・修復できなかった理由を特定し、汎用的に直せる
  欠陥は直し、`swift test`・`check_architecture.sh`(既知2件)で回帰確認してから再実証する。
  課題固有の特殊ケース分岐は追加しない。
- 2課題全て成功でも一般化しない(n=2)。失敗が1件でもあれば「依存の深さが実作業枠80%の弱点」と
  いう仮説が補強される。

## 既存指標との分離

結果は成功率113/150・realistic16〜26・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも
混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`・GUI未コミットには触れない。
新規App ID・bundle ID・実機install・シミュレータは一切使用しない。

## 後片付け

各課題終了後、`/tmp/realistic27-work/`・`/tmp/realistic27-apps/`配下は、`summary.json`の内容を
`RESULTS.md`へ転記した後に`rm -rf`で削除する。
