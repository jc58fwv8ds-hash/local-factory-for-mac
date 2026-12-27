# realistic28バッチ: 3ファイル連鎖の深さをnで広げる(2026-12-27(日))

監督判断への対応。realistic27で観測した「3ファイル連鎖で初めて摩擦(editRounds=2)が出た」という
単発観測(n=2、うち摩擦はn=1)について、深さを4へ上げず、**同じ3ファイル連鎖の深さでnを広げる**ことで
再現性を判定する。変数を複数同時に変えない(深さを上げるとファイル数・深さの両方が動き、どちらが
効いたか再び切り分けられなくなるため)。結果は成功率113/150・realistic16〜27・Stage結果・
Glimmerフォールバック集計(n=1のまま)のいずれにも**混ぜない**。

## 固定HEAD

事前登録はコミット`17a60eb`の後に作成する。本番実行は3課題とも同一バイナリで行う。

## 設計: realistic27と同じ骨格、ドメイン・ロジックは別物

realistic27(ShipmentTracking・LoanApproval)と同じ構造(末端で分類→中間で分類結果と別の既存
データを組み合わせて判定→上位で判定結果から最終結果を組み立てる)を保ちつつ、3件ともファイル数
(7)・編集対象ファイル数(3)をrealistic27と揃え、ドメインと具体的な判定ロジックだけを変えた:

| id | 題材 | 末端(新規分類) | 中間(判定、既存データと組み合わせ) | 上位(結果の組み立て) |
|---|---|---|---|---|
| s-291 | StreamingPlayback | `ContentRating`(成人向けか) | `PlaybackValidator`(保護者同意×成人向け) | `PlaybackService` |
| s-292 | RestaurantReservation | `PartySizeClassifier`(8人以上か) | `ReservationValidator`(デポジット×既存の席数上限) | `ReservationService` |
| s-293 | InsuranceClaim | `ClaimRiskClassifier`(高額(50万以上)か) | `ClaimValidator`(承認者承認×既存の契約有効性) | `ClaimService` |

これでrealistic27の2件と合わせ、この深さでの累計はn=5(s-281・282・291・292・293)になる。

## fixtureの実地検証(モデル不使用、本番実行前に実施済み)

3課題とも2段階で検証した: (1)ベースライン(可視テストのみ)が設計どおり失敗する(3課題とも2/3失敗)。
(2)3ファイル全てを修正した参照実装(隠しテスト込み)を一時的に適用し、可視+隠しの全テストが合格
することを確認した(s-291: 7/7、s-292: 8/8、s-293: 8/8)。参照実装・隠しテストを取り除き
ベースラインへ戻し、コミットするのはベースラインのみ。

## 判定方法

`d85f37e`のholdout機構をそのまま使う。各課題について`editRounds`(1か2以上か)を記録し、
realistic27のs-281のような摩擦(検証失敗→自力修復)が再現するかを確認する。`git diff --stat`で
3ファイル全てが編集されているかも確認する。

## 実行方法

```bash
rm -rf /tmp/realistic28-work/s-NNN
cp -R eval/realistic28-20261227/fixtures/s-NNN /tmp/realistic28-work/s-NNN
cd /tmp/realistic28-work/s-NNN && git init -q && git add -A && git commit -q -m baseline && cd -

bash eval/realistic28-20261227/run_task_clean_env.sh "$(pwd)" -- \
  --practical-repo-task /tmp/realistic28-work/s-NNN \
  eval/realistic28-20261227/instructions/s-NNN.txt \
  "backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf" \
  /tmp/realistic28-apps/s-NNN-evidence \
  eval/realistic28-20261227/verify/s-NNN-commands.json \
  "Sources/" "Tests/,Package.swift" swift \
  eval/realistic28-20261227/holdout/s-NNN-HoldoutTests.swift \
  Tests/<TestTarget>Tests/HoldoutTests.swift
```

`clarify`オプションは使わない(既定off)。モデル: Qwen4本番構成。実行前に電源AC・負荷を確認する。
1課題1回のみ。独立再確認は作業用コピーで`swift test`を直接再実行して行う。

## 失敗時・成功時の方針

- 失敗が出た場合: どの階層(末端・中間・上位)で漏れたかを切り分け、汎用的に直せる欠陥は直し、
  `swift test`・`check_architecture.sh`(既知2件)で回帰確認してから再実証する。課題固有の特殊
  ケース分岐は追加しない。
- 3課題全て成功でも一般化しない。この深さでのn=5(累計)でeditRounds≥2の発生率がどの程度かを
  正直に記録する(realistic27のn=2では1/2だった)。

## 既存指標との分離

結果は成功率113/150・realistic16〜27・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも
混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`・GUI未コミットには触れない。
新規App ID・bundle ID・実機install・シミュレータは一切使用しない。

## 後片付け

各課題終了後、`/tmp/realistic28-work/`・`/tmp/realistic28-apps/`配下は、`summary.json`の内容を
`RESULTS.md`へ転記した後に`rm -rf`で削除する。
