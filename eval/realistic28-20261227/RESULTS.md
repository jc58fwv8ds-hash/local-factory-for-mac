# realistic28バッチ: 3ファイル連鎖の深さをnで広げる 結果(2026-12-27(日))

判定基準は`PREREGISTRATION.md`(実行前に固定)。結果は成功率113/150・realistic16〜27・Stage結果・
Glimmerフォールバック集計(n=1のまま)のいずれにも**混ぜない**。

## 総括

**3/3成功、偽成功0件。全3課題とも`editRounds:1`(摩擦なし)。**realistic27のs-281で観測された
摩擦(検証失敗→自力修復、editRounds:2)は、同じ深さ(3ファイル連鎖)の別ドメイン3課題では
**再現しなかった**。この深さでの累計はn=5(realistic27のs-281・s-282+本バッチのs-291・s-292・
s-293)で、摩擦の発生は5件中1件(20%)——**単発観測(n=1)ではなく偶発的な事象だった可能性が高い**
と判定する(ただし依然n=5であり、断定しない)。

## 実行条件

- モデル・エフォート: Claude Sonnet 5、セッション開始時の`reasoning_effort=20`相当(変更手段なし)。
- 固定HEAD: 事前登録は`81da293`。本番実行は3課題とも同一バイナリ。
- `--practical-repo-task`のみ、`clarify`オプションは使わない(既定off)。各実行前に電源AC・100%・
  `/slots`の`is_processing:false`を確認した。応答時間に大きな幅があった(s-291: 98秒、
  s-292: 340秒、s-293: 32秒)——システム負荷の変動と見られるが、AC電源は全件で確認済み。

## 結果一覧

| id | 題材 | 結果 | 編集ファイル(3件とも一致) | editRounds | 偽成功 | 独立再確認 |
|---|---|---|---|---|---|---|
| s-291 | StreamingPlayback | 成功 | ContentRating・PlaybackValidator・PlaybackServiceの3件全て | 1 | 無し | 7/7 |
| s-292 | RestaurantReservation | 成功 | PartySizeClassifier・ReservationValidator・ReservationServiceの3件全て | 1 | 無し | 8/8 |
| s-293 | InsuranceClaim | 成功 | ClaimRiskClassifier・ClaimValidator・ClaimServiceの3件全て | 1 | 無し | 8/8 |

## FALLBACK-CRITERIA.mdとの照合

3件全て成功のため確定失敗の定義に一致しない。Glimmerフォールバックの累計標本数は変わらずn=1
(s-180)のまま。

## 既存指標との分離・回帰確認

- 本バッチはコードを変更していない。`swift test`: 1094/1094合格。`check_architecture.sh`: 既知2件
  のまま。
- 結果は成功率113/150・realistic16〜27・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも
  混ぜていない。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない。
- 新規App ID・bundle ID・実機install・シミュレータは一切使用していない。

## 本バッチ終了後の方針(監督指示)

監督判断により、realistic29(合成課題の追加測定)は開始しない。天井に当たった合成課題の追加測定は、
到達目標の未達部分に直接効く理由を事前に示せた場合のみ再開する。次工程は、(1)無駄なテスト・
手順の自己監査を証拠付きで提出、(2)実使用テスト再実施の準備、(3)普段使い版へ反映できる候補の
確定、(4)mainとの差分確認——別途進める。
