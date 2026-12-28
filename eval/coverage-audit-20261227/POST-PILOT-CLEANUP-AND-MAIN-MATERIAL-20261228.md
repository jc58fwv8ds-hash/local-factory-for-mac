# パイロット事後処理の棚卸しとmain反映判断材料(2026-12-28(月))

監督指示への対応。main反映自体は実行していない(ユーザー判断待ち、監督側も承認していない)。

## 1. `eval/real-use-retest-20261227/CHECKLIST.md`の事後項目: 棚卸し(証拠付き)

| 項目 | 状態 | 証拠 |
|---|---|---|
| 使い捨てコピーの削除 | **未了、理由を記録して削除しないことにした**(下記参照) | — |
| 記録ファイルのcommit | **完了** | commit `2b59301` |
| 113/150等への不混入 | **遵守** | 各記録ファイルに明記済み |
| 新規App ID/実機installの回避 | **遵守** | 実施していない |

### 使い捨てコピーの削除可否(確認結果: 削除しないことにした)

```
$ jq -r '.selectedProjectID' ~/Library/Application\ Support/Harness/workspace.json
5C6A2A9F-D2AE-4FAD-BAA3-236C3811E46B

$ jq -r '.records[] | select(.sourceLocation != null and (.sourceLocation | contains("trial-notes"))) | .sourceLocation' ...
/Users/yuta/trial-notes-20261228-01
/Users/yuta/trial-notes-20261228-02
```

稼働中Harness(PID 91191)の現在選択中プロジェクト(`5C6A2A9F-...`)は、いずれの使い捨て
コピーでもない(別の無関係なチャット)ことを確認した——**今すぐこの操作がクラッシュ等を
誘発する直接的なリスクは無い**。

ただし、`workspace.json`には`~/trial-notes-20261228-01`・`02`を指す**プロジェクトレコードが
依然として残っている**。このレコードを残したままフォルダだけを削除すると、`mojisu`/`mojisu2`
で見つかったのと**全く同じ「フォルダが実在しない壊れた参照」**を自分で新たに作ることになる
——「ワークスペース参照を壊さない」という条件を、厳密には満たせない。これを解消するには
Harness自身のGUI操作(プロジェクトを「一覧から削除」)でレコードごと取り除く必要があるが、
これは稼働中アプリへのGUI操作であり、本セッションのBashツールからは実行できない
(`DAILY-USE-APP-CRASH-FIX-AND-GUI-ACCESS-BLOCKER-20261228.md`参照)。

**結論: フォルダは削除せず、テンプレート本体(`trial-project-template/`)にも触れていない。**
削除は、監督側のGUI操作でプロジェクトレコードを先に削除してから(あるいは削除してもよいと
判断した上で)行うべき、として保留する。

## 2. 陳腐化した記述の更新(実施済み)

- `eval/real-use-retest-20261227/HANDOVER-20261228.md`: 「未確認のまま残る範囲」節が
  「起動未確認」「パイロット未実施」のままだったのを、「2026-12-28追記: パイロット実施済み、
  両方とも合格」節に更新し、commit `2b59301`を参照する形にした。未確認のまま残る範囲は
  **誇張せず**別立てで明記(01の確認質問3点の文面未確認、02で提案されたテストが実際には
  追加されていないこと)。
- `eval/real-use-retest-20261227/README.md`: 「使うビルド」節の選択肢1が「起動確認は
  ユーザー/Eden側で初めて行うことになる」という未来形のままだったのを、「実施済み」
  「両方とも合格」「PID 91191稼働継続中」に更新した。

## 3. main反映判断材料: origin/main a68eeb9..HEAD 2b59301 の検証

```
$ git log --oneline a68eeb9..2b59301
2b59301 eval: fill in real-use pilot records 01-03 with independently verified evidence (both passed)
65639ba eval: document how a chat message's write target is actually determined, before the pilot sends anything
95c478e eval: record main fast-forward to a68eeb9 (user-approved, 2nd reflection this session)

$ git diff --stat a68eeb9 2b59301 -- Sources/ Tests/ Package.swift Package.resolved
(出力なし——ゼロ差分)

$ git diff --stat a68eeb9 2b59301
(eval/配下の5ファイルのみ、具体的には MAIN-REFLECTION-RESULTS-20261228-UPDATE2.md・
real-use-retest-20261227/CHECKLIST.md・WRITE-TARGET-PROCEDURE-20261228.md・
records/20261228-01.md・records/20261228-02.md)

$ git merge-base --is-ancestor a68eeb9 2b59301 && echo "fast-forward可能"
fast-forward可能

$ git rev-list --count a68eeb9..2b59301
3
$ git rev-list --count 2b59301..a68eeb9
0
```

**結論: 3件とも`Sources/Tests/Package.swift/Package.resolved`への変更はゼロ、eval文書のみ。
origin/mainからの早送りは技術的に可能(競合・分岐なし)。コード面でのリスクは無い。**

### 重要な注記: 現在のHEADは2b59301よりさらに先へ進んでいる

本文書作成時点で、`harness-remote-phase2`のHEADは`2b59301`からさらに`65639ba`
(※上記3件に含まれる)の後、`ba64c1c`(実制作5件の準備kit)・本文書を含むコミットまで進んでいる。
上記の判断材料は**監督指示で明示された`a68eeb9..2b59301`の範囲に限定**しており、それ以降の
追加コミットについては別途確認が必要——現在のHEAD全体をmainへ反映する場合は、改めてこの先の
差分も同じ手順(`git diff --stat`でのコード差分ゼロ確認)で確認すること。

## 既存指標との分離

本文書は新しい測定ではない。成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック
集計のいずれにも混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`・GUI
未コミット・root所有残滓には触れていない。main反映自体(前進・マージ・リベース・update-ref)は
実行していない。新規App ID・bundle ID・実機install・新規合成測定は一切使用・開始していない。
