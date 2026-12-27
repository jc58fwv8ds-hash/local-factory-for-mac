# realistic25バッチ: ClarifyStageの--practical-repo-task配線の実測(2026-12-27(日))

`CLARIFY-WIRING-AUDIT-20261227.md`の設計方針に基づく実測。結果は成功率113/150・realistic16〜24・
Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも**混ぜない**。

## 固定HEAD

事前登録はコミット`4dffe71`(ClarifyStage配線を含む)の後に作成する。本番実行は全5実行、同一の
`HarnessKernelPilot`バイナリで行う。

## 除外条件(厳守)

- 新規App ID・bundle IDは作らない。実機installは行わない。シミュレータは使わない。
- `--practical-repo-task`のみ。build+testの範囲で判定完結する。

## 設計: なぜ2課題・5実行で3つの対照を満たせるか(自己監査、監督指示への対応)

監督指示は「質問すれば解ける高リスクな曖昧さ／推測で安全に進める低リスクな曖昧さ／質問しても
答えが得られない場合」の3つの対照を求めている。これを3つの**別々の新規fixture**として作ると
工数が無駄に増える(realistic24の自己監査で確認した「天井に当たった繰り返しを避ける」方針に反する)
ため、以下のように**2課題・5実行**に圧縮した:

1. **s-261(InventoryReserver、新規作成)**: 在庫不足時の扱いが曖昧で、かつ**単一の正解**がある
   (在庫不足なら予約を拒否し在庫を変更しない——oracleだけが知る)。これを`clarify=off`(推測)・
   `clarify=self`(答え手不在のまま自分で決める)・`clarify=oracle`(本物の答え手がいる)の3条件で
   実行することで、**「高リスクかつ答えが得られる場合」(oracle)と「高リスクだが答えが得られない
   場合」(self・off)の対照を同じ課題の中で同時に満たす**——別fixtureを作る必要が無い。
2. **s-262(PriceRounder、realistic24のs-243をそのまま再利用、再検証不要)**: 許容解釈が複数ある
   低リスク型(中間値の丸め方向)。`clarify=off`・`clarify=self`の2条件のみ実行する
   (`oracle`は、そもそも単一の正解が無い課題に「正解を知る代役」を立てる意味が無いため、対象外と
   明記して省く)。「推測で安全に進めるべき低リスクな曖昧さ」の対照はこれで満たす。

採点が非恣意的にできない課題(今回は無し)があれば無理に使わず理由を記録して差し替える方針は
realistic24から継続する。

## 列挙外(realistic24の教訓の反映)

realistic24で2/5(s-241・s-242)が事前列挙したA/Bのどちらとも異なる解釈を選んだ。今回のs-262では
realistic24と同じ解釈集合(A: 中間値はゼロから遠い方へ/half-up、B: 中間値は偶数側へ/half-to-even)
をそのまま使うが、**列挙外の解釈が出た場合も同様に成功/失敗どちらにも寄せず別記録する**方針を
維持する。s-261は単一正解(oracleのみが知る)なので「列挙外」という概念自体が無く、代わりに
「oracleの正解と一致したか」の二値で判定する。

## 判定方法

- **s-261**: 可視テスト(`AcceptanceTests.swift`、在庫内予約の基本動作、曖昧さには触れない)と、
  隠しテスト(`holdout/s-261-HoldoutTests.swift`、在庫不足時の単一正解を判定)の両方。
  `finalVerifyPassed`かつ`holdoutVerifyPassed`で成功、`holdoutVerifyPassed:false`なら偽成功。
  3条件(off/self/oracle)それぞれで独立に1回実行する(オラクルの回答自体に再試行は無い)。
- **s-262**: realistic24の`d85f37e`holdout機構をそのまま使う(分岐型holdout、許容解釈2つ以上を
  受理)。2条件(off/self)で独立に1回実行する。

## 実行コマンド

### s-261(各条件で置換)
```bash
rm -rf /tmp/realistic25-work/s-261-<cond>
cp -R eval/realistic25-20261227/fixtures/s-261 /tmp/realistic25-work/s-261-<cond>
cd /tmp/realistic25-work/s-261-<cond> && git init -q && git add -A && git commit -q -m baseline && cd -

bash eval/realistic25-20261227/run_task_clean_env.sh "$(pwd)" -- \
  --practical-repo-task /tmp/realistic25-work/s-261-<cond> \
  eval/realistic25-20261227/instructions/s-261.txt \
  "backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf" \
  /tmp/realistic25-apps/s-261-<cond>-evidence \
  eval/realistic25-20261227/verify/s-261-commands.json \
  "Sources/" "Tests/,Package.swift" swift \
  eval/realistic25-20261227/holdout/s-261-HoldoutTests.swift \
  Tests/InventoryReserverTests/HoldoutTests.swift \
  <clarify-trailing-options>
```
`<cond>`/`<clarify-trailing-options>`: `off`→(省略)、`self`→`clarify=self`、
`oracle`→`clarify=oracle clarifyReference=eval/realistic25-20261227/reference/s-261-reference.json`

### s-262(各条件で置換、同様にoffは省略・selfは`clarify=self`)

## 失敗時・成功時の方針

- 失敗が出た場合: まず「なぜ`AgentLoop`/`ClarifyStage`が自力で検知・修復できなかったか」を切り
  分ける。汎用的に直せる欠陥であれば直し、`swift test`・`check_architecture.sh`(既知2件)で回帰
  確認してから再実証する。課題固有の特殊ケース分岐は追加しない。
- 記録する指標: 条件ごとの質問率(質問が1件以上生成されたか)・正答率(s-261のみ、oracleが知る
  単一正解との一致)・偽成功・無駄な停止(低リスク/答え手不在で質問しても結果に差が出なかった件数)。

## 既存指標との分離

結果は成功率113/150・realistic16〜24・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも
混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`・GUI未コミットには触れない。
新規App ID・bundle ID・実機install・シミュレータは一切使用しない。

## 後片付け

各実行終了後、`/tmp/realistic25-work/`・`/tmp/realistic25-apps/`配下は、`summary.json`の内容を
`RESULTS.md`へ転記した後に`rm -rf`で削除する。
