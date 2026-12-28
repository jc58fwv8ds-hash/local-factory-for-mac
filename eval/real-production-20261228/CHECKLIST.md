# 実行手順チェックリスト(実制作5件用、2026-12-28(月))

実際の入力操作は監督側の画面操作経路で行う(`DAILY-USE-APP-CRASH-FIX-AND-GUI-ACCESS-BLOCKER-20261228.md`
参照、このセッションのBashツールからはGUI操作ができない)。

## 事前(毎回、特に既存プロジェクト対象の場合は必須)

- [ ] 使うビルドを確認する: `outputs/Harness-manual-main-ba5469d.app`(版`0.0.0-manual-ba5469d`、
      対応コミット`ba5469d`、起動時クラッシュ修正済み)。
- [ ] 電源をAC接続・バッテリー残量を確認する。
- [ ] **対象プロジェクトがgit管理下にあり、未コミットの変更が無いことを確認する**
      (`git status --short`が空であること)。無ければ`git init && git add -A && git commit -m
      baseline`で確保してから進める(2026-12-28時点、ShokubutsuMizuyariKanriSuru4・
      PersonalMemoryはこの手順を既に完了済み)。
- [ ] `WRITE-TARGET-PROCEDURE-20261228.md`の手順どおり、「コード」タブで対象プロジェクトが
      **正しく選択されていること**を画面上部の表示で確認してから依頼文を入力する
      (選択を誤ると別の既存プロジェクトが変更される——同文書参照)。

## 実行

- [ ] `records/20261228-0N.md`(Nは実行順)に実行条件を記入する。
- [ ] 依頼文を普段どおりの自然な書式で入力する(言い換え・補足をしない)。
- [ ] 完了まで待ち、やりとり・完了報告をそのまま記録にコピーする
      (`~/Library/Application Support/Harness/workspace.json`の保存済み会話ログから、
      本セッションが読み取って転記することもできる)。
- [ ] 対象プロジェクトで`git diff`・ビルド/テストを直接実行し、実際の変更内容を確認する。
- [ ] `CRITERIA.md`に沿って判定し、記録ファイルへ記入する。

## 事後(毎回)

- [ ] 判定・記録が済んだら、対象プロジェクト側で変更を**コミットするかどうかを確認する**
      (実制作なので、合格した変更は対象プロジェクト自身の履歴に残してよい——ただし、これは
      対象プロジェクトの持ち主(ユーザー)の判断であり、本リポジトリ(local-factory-for-mac)の
      コミットではない)。
- [ ] 記録ファイルを`eval/real-production-20261228/records/`へコミットする
      (`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れない)。
- [ ] 成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計には混ぜない。
- [ ] 新規App ID/bundle IDを作る実機installは行わない。合成課題の追加測定(realistic29以降)は
      開始しない。
