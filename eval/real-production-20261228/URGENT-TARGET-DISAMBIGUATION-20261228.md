# 緊急: タスク1(植物の水やり管理アプリ)の対象選択に実在する誤爆リスク(2026-12-28(月))

入力操作の前に必ず読むこと。`CHECKLIST.md`の「対象プロジェクトが正しく選択されていること」を
確認する手順そのものが、名前だけでは不十分であることが**実際に確認できた**。

## 確認した事実

```
$ jq -r '.selectedProjectID as $id | .records[] | select(.project.id == $id) | "\(.project.name) | \(.sourceLocation)"' ~/Library/Application\ Support/Harness/workspace.json
ShokubutsuMizuyariKanriSuru4 | /Users/yuta/local-factory-evidence-20261224/accept/redo-26c/ShokubutsuMizuyariKanriSuru4
```

**稼働中のHarness(PID 91191)で現在選択されているプロジェクトは、タスク1の対象(実物の植物
水やり管理アプリ)ではなく、過去の評価証跡の凍結コピー(`local-factory-evidence-20261224/
accept/redo-26c/ShokubutsuMizuyariKanriSuru4`)だった。**

```
$ jq -r '.records[] | select(.project.name == "ShokubutsuMizuyariKanriSuru4") | .sourceLocation' ...
(18件、全て /Users/yuta/local-factory-evidence-20261224/accept/redo-*/ShokubutsuMizuyariKanriSuru4)
```

**ライブラリ内には、表示名が一字一句同じ「ShokubutsuMizuyariKanriSuru4」というプロジェクトが
18件存在し、全て過去の評価証跡の凍結コピーである(本物ではない)。** 名前だけを見て選ぶと、
この18件のどれかを誤って選んでしまう具体的なリスクがある。

## 本物の対象との見分け方(確認済み)

本物(タスク1の対象)の表示名は**別物**——`workspace.json`で確認したところ、本物は
**「植物の水やりを管理するアプリ 4」**(日本語のフルタイトル)という表示名を持ち、評価証跡の
凍結コピー群(「ShokubutsuMizuyariKanriSuru4」という英数字のみの表示名)とは**文字列として
異なる**。

**実行前に必ず、プロジェクト一覧で「植物の水やりを管理するアプリ 4」を探して選ぶこと。
「ShokubutsuMizuyariKanriSuru4」という英数字だけの表示名のものは、18件とも対象外
(評価証跡、触れてはいけない)。**

選択後、`WRITE-TARGET-PROCEDURE-20261228.md`の手順どおり、画面上部の表示が
「植物の水やりを管理するアプリ 4」になっていることを目視確認してから依頼文を送信すること。

## このセッションからの実行可否(正直な記録)

本セッション(Claude CodeのBashツール)は、GUIへの文字入力・送信・目視確認そのものを行う
手段を持たない(`DAILY-USE-APP-CRASH-FIX-AND-GUI-ACCESS-BLOCKER-20261228.md`で網羅的に
確認済み——screencapture・osascript・launchctl asuser、いずれも同じセッション分離の壁に
当たる、今回新たに再試行しても状況は変わらない)。**タスク1の実際の入力・送信は、監督側の
GUI操作経路で行うこと。**

準備済みの依頼文(確定): 「メモを植物ごとに書けるようにし、一覧にも出て、アプリを閉じても
残るようにする。」(`TASKS.md`・`records/20261228-01.md`参照)

## 既存指標との分離

本文書は新しい測定ではない。成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック
集計のいずれにも混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`・root
所有残滓には触れていない。読み取り専用の確認のみ(`workspace.json`を変更していない)。
