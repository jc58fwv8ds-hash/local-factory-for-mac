# 普段使い版での実制作5件: 準備一式(2026-12-28(月))

実使用パイロット(`eval/real-use-retest-20261227/`、instructions/01〜03、合格)を受けた次工程。
**合成測定(realistic16〜28以降)は再開しない。** 成功率113/150・Stage結果・Glimmerフォールバック
集計には混ぜない。新規bundle ID/App ID作成・実機installは行わない。

## これまでとの違い

`real-use-retest-20261227/`は使い捨てのお試しプロジェクト(`TrialNotes`)が対象だったが、今回は
**実際にユーザーが使っている既存プロジェクト2件と、新規の小アプリ3件**が対象——復旧できることを
前提にしつつも、**本物の成果物に対する実制作**として扱う。

## 構成

- `TASKS.md`: 5件の内訳・対象・現状・安全確認の記録。
- `CRITERIA.md`: 判定基準(人による判定、`real-use-retest-20261227/CRITERIA.md`を実制作向けに
  調整)。
- `CHECKLIST.md`: 実行手順チェックリスト(対象プロジェクトのgit安全確認を含む)。
- `records/`: 5件分の記録受け皿(`TEMPLATE.md`+事前記入済みの`20261228-0{1..5}.md`)。

## 対象プロジェクトの事前安全確認(本準備作業中に実施済み、内容変更なし)

- `ShokubutsuMizuyariKanriSuru4`(git未管理だった): `git init`+baseline commit `a6d91bf`を
  実行し、独立した復旧手段(`git diff`・`git checkout`)を確保した(`git status --short`が
  空であることを確認済み)。
- `14Translate`(`FourteenTranslate`): **既にgit管理されていた**が、着手前の`git status
  --short`で**11ファイルに未コミットの変更が既にあった**(過去のHarnessとの作業の続きと
  推測)。これを一切内容を変えずにbaseline commit `4e7d48b`として保存した(discardしていない)。

(`PersonalMemory`に`git init`+baseline commit `9a0258a`を実行していたが、下記の訂正により
対象から外れた——この操作自体は内容変更を伴わないため、実害なくそのまま残している。)

## 訂正1: 当初候補だった`mojisu`/`mojisu2`はフォルダが実在しない

監督への確認で候補に挙がった`mojisu`/`mojisu2`(`workspace.json`記載のパス
`/Users/yuta/Projects/mojisu-src`・`mojisu-src2`)は、**該当フォルダが現在ディスク上に存在しない**
(`/Users/yuta/Projects`自体は空)——Harnessのライブラリに残った古い参照と推測される。

## 訂正2: `PersonalMemory`は2026-12-25に閉じた仕事のため除外、`14Translate`に差し替え

ユーザー確認により、`PersonalMemory`は2026-12-25に不要として閉じた仕事のため対象から除外した。
既存プロジェクト対象は**ShokubutsuMizuyariKanriSuru4・14Translate の2件**に確定した
(詳細は`TASKS.md`参照)。

## 5件の題材・依頼文(確定版、`~/factory-real-production-5.md`反映)

1. 植物の水やり管理アプリ(ShokubutsuMizuyariKanriSuru4)の改修——**依頼文確定**:
   「メモを植物ごとに書けるようにし、一覧にも出て、アプリを閉じても残るようにする。」
2. 14Translate の実改修(1件目、既存の実改修)
3. 懸賞応募記録アプリの新規制作(応募日・締切・当選を記録できる)
4. ヴォコーダーアプリの新規制作(GarageBand等のDAWと連携可能なソフトシンセ、microKORG/Korg
   VC-10資料を参考に——**資料の文章・図版はそのまま複製しない**、`TASKS.md`・`CRITERIA.md`参照)
5. 14Translate の改修(2件目——当初のメルカリ出品・発送管理アプリから差し替え)

既存プロジェクトの実改修が3件(1・2・5)、新規小アプリ制作が2件(3・4)という内訳になった。

## 既存指標との分離

本準備・今後の実施結果は、成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック
集計のいずれにも混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`・root
所有残滓には触れていない。新規bundle ID/App ID・実機installは使用しない予定(5件はいずれも
ビルド・テストでの検証を基本とし、実機への配備は求めない)。
