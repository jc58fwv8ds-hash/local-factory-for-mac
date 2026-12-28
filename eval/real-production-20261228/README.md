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

既存プロジェクト2件はいずれも**git管理されていなかった**(`WRITE-TARGET-PROCEDURE-20261228.md`の
仕組み上、選択中のプロジェクトがそのまま書き込み先になるため、復旧手段の無い実フォルダへ直接
変更が入るリスクがあった)。本準備作業中に、**ファイル内容を一切変更せず**、`git init`+baseline
commitのみを実行し、独立した復旧手段(`git diff`・`git checkout`)を確保した:

- `/Users/yuta/Library/Application Support/Harness/Projects/ShokubutsuMizuyariKanriSuru4`:
  baseline commit `a6d91bf`
- `/Users/yuta/Tools/PersonalMemory`: baseline commit `9a0258a`

(どちらも`git status --short`が空であることを確認済み——ベースラインコミット後に未コミットの
変更は残っていない。)

## 訂正: 当初候補だった`mojisu`/`mojisu2`はフォルダが実在しない

監督への確認で候補に挙がった`mojisu`/`mojisu2`(`workspace.json`記載のパス
`/Users/yuta/Projects/mojisu-src`・`mojisu-src2`)は、**該当フォルダが現在ディスク上に存在しない**
(`/Users/yuta/Projects`自体は空)——Harnessのライブラリに残った古い参照と推測される。このため
既存プロジェクト対象は**ShokubutsuMizuyariKanriSuru4・PersonalMemory の2件**に差し替えた
(詳細は`TASKS.md`参照)。

## 既存指標との分離

本準備・今後の実施結果は、成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック
集計のいずれにも混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`・root
所有残滓には触れていない。新規bundle ID/App ID・実機installは使用しない予定(5件はいずれも
ビルド・テストでの検証を基本とし、実機への配備は求めない)。
