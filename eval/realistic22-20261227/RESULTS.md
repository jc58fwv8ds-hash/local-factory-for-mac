# realistic22バッチ: 1指示内の長い多段作業 結果(2026-12-27(日))

判定基準は`PREREGISTRATION.md`(実行前に固定、変えていない)。結果は成功率113/150・realistic16〜21・
Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも**混ぜない**。

## 実行条件

- モデル・エフォート: Claude Sonnet 5、このセッション既定のエフォート設定のまま(明示指定)。
- 固定HEAD: 事前登録・fixture完成はコミット`7f27103`(`bb09965`の後)。本番実行は`Sources/`に
  変更の無い同一バイナリ(最後のSources変更は`1cfe4d5`)で5課題全て実行した——**実行途中でバイナリ・
  ハーネスのソースは変更していない**。
- 全5課題とも`--practical-repo-task`のみ(新規App ID・bundle ID作成なし、実機install無し、
  シミュレータ不使用)。各課題実行前に電源AC・100%と`/slots`の`is_processing:false`を確認した。
- 環境変数除去(`run_task_clean_env.sh`)を5件全てに適用。1課題1回のみ実行。

## 結果一覧

| id | 題材 | 結果 | 独立再確認(swift test) | 編集範囲 |
|---|---|---|---|---|
| s-226 | TicketQueue | **成功**(3要求全て) | 6/6合格 | `TicketQueue.swift`のみ |
| s-227 | Cart(割引) | **成功**(3要求全て) | 10/10合格 | `Cart.swift`のみ |
| s-228 | ConfigPipeline | **成功**(3要求全て、2editラウンド) | 8/8合格 | `ConfigPipeline.swift`のみ |
| s-229 | CouponBook | **成功**(2要求全て) | 7/7合格 | `CouponBook.swift`のみ |
| s-230 | PasswordStrength(3ファイル) | **成功**(3要求全て) | 8/8合格 | `PasswordPolicy.swift`・`StrengthScorer.swift`(2ファイル、`PasswordRules.swift`は正しく不変) |

**集計: 5/5成功、偽成功0件、部分完了0件。** 全課題で`finalVerifyPassed`・`holdoutVerifyPassed`が
両方`true`、かつ作業用コピーでの独立再実行(`swift test`直接実行)でも全テスト合格を確認した。
`git diff --stat`で、全課題とも変更が`Sources/`配下の想定ファイルのみであることを確認した
(テスト・`Package.swift`への変更なし)。

特にs-230は、3ファイル(`PasswordRules.swift`・`PasswordPolicy.swift`・`StrengthScorer.swift`)を
読んだ上で、編集が必要な2ファイルだけを正確に特定し、読解専用の`PasswordRules.swift`は変更しな
かった——「既存コードベースを読んでから改修する」という設計意図どおりの結果になった。

## 単発観測の扱い

5件全てが多段要求を完遂したが、**この1バッチ(n=5)から「Qwen4は複数ステップの指示を常に完遂する」
と一般化しない。** 事前登録で想定した「最初の要求だけ終わらせて完了と申告する」という失敗様式は、
今回の5件では一度も観測されなかった——これは「この失敗様式は起きない」ことの証明ではなく、
「この5件では起きなかった」という限定的な事実である。

## 次に残る最大の未測定失敗様式(監督指示どおり、節目として明記)

`eval/coverage-audit-20261227/AUDIT-UPDATE-20261227-1224.md`で挙げた3つの未測定軸のうち、今回
「長時間・複数工程」を測定した。残る2つ:

1. **曖昧な指示への対応**: 依然として未測定(今回も意図的に曖昧さを排除した指示文を使った)。
2. **自分の悪い編集からの意図的な復旧**: 依然として未測定。今回の5件はいずれも、モデルが最初から
   正しい方向に実装し、最大でも2editラウンド(s-228)で完了しており、「一旦明確に悪い編集をしてから
   そこに気づいて戻る」という場面は一度も発生しなかった。

このうち、**「自分の悪い編集からの意図的な復旧」**を次の最大の未測定領域として挙げる。理由:
「曖昧な指示」は採点基準の恣意性という既知の難点(`AUDIT-UPDATE-20261227-1224.md`で既に記録済み)が
残るのに対し、「悪い編集からの復旧」は今回使った`d85f37e`のholdout機構でそのまま厳密に判定できる
(最終的に正しい状態に収束したか、を可視+隠しテストで機械的に判定できる)——今回の5件の設計・検証
手法をそのまま転用でき、「課題の途中で、一見もっともらしいが特定の形で別の要件を壊す編集を
最初にしてしまいやすい」ように作り込んだ課題で測れる。

## 既存指標との分離・回帰確認

- 本バッチはコードを変更していない。`swift test`: 1094/1094合格(`1cfe4d5`時点から変化なし)。
  `check_architecture.sh`: 既知2件のまま。
- 結果は成功率113/150・realistic16〜21・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも
  混ぜていない。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない(`git status`で確認)。
- 新規App ID・bundle ID・実機install・シミュレータは一切使用していない。

## 後片付け(実施済み)

`/tmp/realistic22-work/`・`/tmp/realistic22-apps/`配下の全作業物は、各`summary.json`を本ファイルへ
転記した後に`rm -rf`で削除し、削除を確認した。`eval/realistic22-20261227/`配下(fixtures・holdout・
instructions・verify・PREREGISTRATION.md・run_task_clean_env.sh)は削除していない。
