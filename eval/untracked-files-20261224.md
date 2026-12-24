# 未追跡3件の分類(2026-12-24)

`git status` に出ていた `eval/success-baseline12/`、`eval/success-pm-real/`、`harness-remote-phase2-plan.md` の中身を確認した結果。
指示どおり削除はしていない。コミットすべきと判断した2件はコミットした。

## コミットした: `eval/success-baseline12/`

- `SUITE-FREEZE.json`(ハッシュ固定、`frozenAt: 2026-12-15T15:39:25+09:00`、12タスク)・`SUITE-SCHEMA.md`・`validate_suite.py`・`tasks/s-01〜12.json` の構成
- `SUITE-SCHEMA.md` 冒頭に明記: 「Sample task suite — schema」。Swift パッケージを渡し、エージェントに本番コードを直させ、隠しテスト(holdout)で過剰適合を見分ける形式
- この形式は `eval/anchor-probe-20261218/`・`eval/analysis-20261217/` など、このリポジトリに既に多数committed されている評価スイートと完全に同じ構造(`SUITE-FREEZE.json`+`SUITE-SCHEMA.md`+`tasks/`+`validate_suite.py`)
- 秘密情報の走査(`api_key`/`secret`/`password`/`token`/`credential` 等)で引っかかったのは `dateToken`(日付検索のテスト関数名)1件のみ。実害なし
- **判断: コミットする。** 完成・凍結済みの評価アーティファクトで、既存の committed 資産と同形式。成功率 113/150(`eval/realistic13-20261219/` の `s-150.json` などに相当)とは明確に別物の12件スイートであり、混ぜて使わない限り問題は生じない

## コミットした: `eval/success-pm-real/`

- `README.md` に目的が明記されている:「2026-12-15（火）開始のFactory成功率測定で、受け入れ課題12件（基準線）とは分離して測る実作業層」「初期ファイルは PersonalMemory の CalendarDomain 実コードそのもの」
- 初期ファイルの出どころ(`~/Tools/PersonalMemory`)はこのリポジトリと同じ利用者が持つ別プロジェクトで、第三者の非公開コードではない
- 同じ理由(凍結済み・既存資産と同形式・秘密情報なし)でコミットする判断は baseline12 と同じ
- README 自身が「基準線12件とは分離して測る」と明記しているため、**このスイートの結果を 113/150 や Stage の結果に混ぜてはいけない、という指示とむしろ整合している**(分離がこのスイート自身の存在理由)

## コミットしなかった: `harness-remote-phase2-plan.md`

- 作成日 2026-12-09、このブランチ(`harness-remote-phase2`)の7項目のロードマップ。参照先がすべてリポジトリ外のホームディレクトリ(`~/harness-remote-design-20261208.md` 等)で、このリポジトリに同梱する前提になっていない
- 項目7(配布の恒久対応)は「`package_release.sh` を修正し…」とあり、**今まさに未コミットのまま残っている `scripts/package_release.sh` の変更と直接対応している**。つまりこの計画は実装途中であり、実装(package_release.sh側)がどう決着するか分からないうちに計画だけを確定稿としてコミットするのは早い
- このリポジトリの committed な計画・判断の置き場所は `eval/` 配下の日付付きディレクトリ(`eval/gui-parity-decisions-20261224.md` 等)という慣例があるのに対し、このファイルはリポジトリ直下に15日間置かれたままで、その慣例に沿っていない
- **判断: コミットしない(削除もしない)。** 個人の作業メモとして未追跡のまま残すのが安全。`scripts/package_release.sh` の変更が決着し、計画自体が利用者の意図どおり確定した時点で、置き場所を含めて利用者に確認してから扱うのがよい
