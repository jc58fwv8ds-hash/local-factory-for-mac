# realistic26バッチ: 大きめの既存コードベースへの横断的変更(n=3) 事前登録(2026-12-27(日))

`eval/coverage-audit-20261227/AUDIT-UPDATE-20261227-1700.md`で選定した軸(実作業枠80%の信頼性に
最も効く、realistic20のn=1を最小限拡張)。結果は成功率113/150・realistic16〜25・Stage結果・
Glimmerフォールバック集計(n=1のまま)のいずれにも**混ぜない**。

## 固定HEAD

事前登録はコミット`44efd5e`の後に作成する。本番実行は3課題全て、同一の`HarnessKernelPilot`
バイナリで行う。

## 規模(realistic20と同程度、監督指摘「天井に当たった小課題の繰り返しにならない」への対応)

3課題とも6ソースファイル構成(realistic20のLibraryLendingと同数)。各課題で**編集が必要なファイルは
3つ**(状態保持・待機列を使うビジネスロジック2ファイル)、**編集不要で壊してはいけないファイルは
2〜3つ**(単純な値型・集計ロジック)。待機列構造体(`SubstituteQueue`/`EscalationBacklog`/
`WaitlistQueue`)自体はrealistic20の`ReservationQueue`と同様、**既に正しく実装済み**(モデルが
使うだけでよい、または新しいメソッドを追加してもよいが既存メソッドは変えない)。3課題は同じ
骨格(「解放イベントで待機列の先頭に割り当て直す」「状態表示に待機人数を出す」)だが、待機列の
判定ロジックを互いに異なるものにして、単純な使い回し(reskin)で解けないようにした:

| id | 題材 | 待機列の判定ロジック(課題ごとに異なる) |
|---|---|---|
| s-271 | WarehouseShift(シフト代替) | 単純FIFO |
| s-272 | HelpDeskQueue(ヘルプデスク) | 優先度2段(urgent優先、同優先度内はFIFO)——到着順だけでは解けない |
| s-273 | ParkingGarage(駐車場) | サイズ適合(区画の大きさに収まる先頭の車両を選ぶ、収まらない車両は待機列に残したままスキップ) |

## fixtureの実地検証(モデル不使用、本番実行前に実施済み)

3課題とも2段階で検証した: (1)ベースライン(可視テストのみ)が設計どおり失敗する
(s-271: 2/3、s-272: 2/3、s-273: 2/3)。(2)両要求(解放時の再割当て+状態表示)を満たす参照実装
(隠しテスト込み)を一時的に適用し、可視+隠しの全テストが合格することを確認した
(s-271: 7/7、s-272: 7/7、s-273: 7/7)。参照実装・隠しテストを取り除きベースラインへ戻し、
コミットするのはベースラインのみ。

## 判定方法

`d85f37e`のholdout機構をそのまま使う(新しい判定ロジックは追加しない)。可視テスト
(`AcceptanceTests.swift`)は主要な2要求の基本ケースのみ、隠しテスト(`holdout/`)は
境界ケース(未割当て状態での解放、複数待機者の順序、待機0件時の表示、編集不要ファイルの
非劣化)を判定する。各課題1回のみ実行。`finalVerifyPassed`かつ`holdoutVerifyPassed`で成功。

## 実行方法

```bash
rm -rf /tmp/realistic26-work/s-NNN
cp -R eval/realistic26-20261227/fixtures/s-NNN /tmp/realistic26-work/s-NNN
cd /tmp/realistic26-work/s-NNN && git init -q && git add -A && git commit -q -m baseline && cd -

bash eval/realistic26-20261227/run_task_clean_env.sh "$(pwd)" -- \
  --practical-repo-task /tmp/realistic26-work/s-NNN \
  eval/realistic26-20261227/instructions/s-NNN.txt \
  "backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf" \
  /tmp/realistic26-apps/s-NNN-evidence \
  eval/realistic26-20261227/verify/s-NNN-commands.json \
  "Sources/" "Tests/,Package.swift" swift \
  eval/realistic26-20261227/holdout/s-NNN-HoldoutTests.swift \
  Tests/<TestTarget>Tests/HoldoutTests.swift
```

`clarify`オプションは使わない(直前の決定記録`eval/realistic25-20261227/CLARIFY-DECISION-20261227.md`
どおり既定off)。モデル: Qwen4本番構成。実行前に電源AC・負荷を確認する。1課題1回のみ。独立再確認は
作業用コピーで`swift test`を直接再実行して行う。`git diff --stat`で変更が`Sources/`配下のみ、
かつ指定の3ファイル(編集不要ファイルは変更されていないこと)を確認する。

## 失敗時・成功時の方針

- 失敗が出た場合: まず「なぜ`AgentLoop`が自力で検知・修復できなかったか」を切り分ける。汎用的に
  直せる欠陥は直し、`swift test`・`check_architecture.sh`(既知2件)で回帰確認してから再実証する。
  課題固有の特殊ケース分岐は追加しない。
- 3課題全て成功でも一般化しない(n=3)。

## 既存指標との分離

結果は成功率113/150・realistic16〜25・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも
混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`・GUI未コミットには触れない。
新規App ID・bundle ID・実機install・シミュレータは一切使用しない。

## 後片付け

各課題終了後、`/tmp/realistic26-work/`・`/tmp/realistic26-apps/`配下は、`summary.json`の内容を
`RESULTS.md`へ転記した後に`rm -rf`で削除する。
