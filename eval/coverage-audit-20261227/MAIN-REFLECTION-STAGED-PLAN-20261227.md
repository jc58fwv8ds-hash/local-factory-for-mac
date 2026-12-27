# main反映の段階計画(承認待ち、未実行、2026-12-27(日)、22:xx訂正版)

`MAIN-DIFF-AND-PROMOTION-20261227.md`の続き。監督指示により、本ドキュメントの前提(早送りのみで
進められるという主張)を`git merge-base`・`git merge-base --is-ancestor`・`git rev-list`の実測で
検証した結果、**誤りが見つかったため訂正する**。**本ドキュメントは計画のみであり、`main`には
この検証・訂正作業でも一切触れていない**(`git merge-base`等は読み取り専用コマンドで、
いずれのrefも変更しない)。

## 訂正1(重要): 「早送りのみで進められる」という前提は成り立たない

### 実測(本ファイル作成時点、全てコマンドの生出力)

```
$ git merge-base main harness-remote-phase2
d270affb4b3899a6b79cde6d31e0c875e2e22b74

$ git merge-base --is-ancestor c5da2ff harness-remote-phase2 ; echo $?
1    （NO — c5da2ffはharness-remote-phase2の祖先ではない）

$ git merge-base --is-ancestor main harness-remote-phase2 ; echo $?
1    （NO — mainの現在のtip自体がharness-remote-phase2の祖先ではない）

$ git rev-list harness-remote-phase2..main
c5da2ffc6eae3e04f8acfbf3662bd55b41a170d7    （mainだけが持つコミットは依然この1件のみ）

$ git rev-list main..harness-remote-phase2 | wc -l
413
```

### 何が誤りだったか

前版は「`main`は分岐後`c5da2ff`しか進んでいないので、コンフリクトの恐れなく早送りできる」と
書いたが、これは**「コンフリクトが無いこと」と「早送り可能であること」を混同していた**。
`git merge --ff-only`(早送り)が成立する条件は「移動先が現在のブランチ先端の**子孫**であること」
であり、`main`の現在の先端(`c5da2ff`)自体が`harness-remote-phase2`側のどのコミットの祖先にも
**なっていない**(上記`is-ancestor`の実測でNOを確認)ため、`main`を`harness-remote-phase2`側の
どのチェックポイントへも、**文字どおりの早送りでは一歩も進められない**。
内容面でコンフリクトする変更が無い(`c5da2ff`はREADMEの追記のみ)ことと、gitの参照更新規則上
早送りとして認められることは別の話であり、前版はここを取り違えていた。

### 訂正した安全な手順

1. **事前準備(承認後、`main`には触れない範囲で先に実施可能)**: `c5da2ff`の内容を
   `harness-remote-phase2`側へ`git cherry-pick c5da2ff`で先に取り込む(README追記のみで
   コンフリクトは見込めない)。これは`harness-remote-phase2`ブランチへのコミット追加であり、
   `main`には触れない。
2. **バックアップ**: `main`を動かす前に、必ず`git tag main-backup-pre-reflection-<日付> main`
   のような形で現在の`main`(`c5da2ff`)を指すタグを作る。これにより、以降の操作が
   `git gc`等でreflogが失効しても元の状態へ戻せる。
3. **各段階の実際の操作は「早送り」ではなく「参照の付け替え」**: `git update-ref refs/heads/main
   <段階のチェックポイントコミット>`(mainをチェックアウトしていない場合)、または`main`を
   チェックアウト中なら`git reset --hard <段階のチェックポイントコミット>`。これは
   **non-fast-forwardな参照移動**であり、そのように明記して実行する(「早送りだから安全」という
   説明はしない)。`c5da2ff`というコミット自体は`main`の履歴から外れるが、その内容は手順1で
   `harness-remote-phase2`側に既に取り込まれているため、**内容としては失われない**。
4. **戻し方(訂正)**: 手順2のタグへ`git update-ref refs/heads/main <タグ>`(または
   `git reset --hard <タグ>`)で即座に全段階を取り消して元の`main`(`c5da2ff`)へ戻せる。
   段階単位の巻き戻しも同様に、該当段階の前のチェックポイント(またはタグ)へ`update-ref`/
   `reset --hard`で戻す——この点は前版の記述(ref移動で戻せる)自体は結論として正しいが、
   「早送りだから戻せる」という理由付けは誤りだったので上記のとおり訂正する。
5. 最終段階(段階8)到達後、手順1で取り込んだ`c5da2ff`相当の内容は既に`harness-remote-phase2`の
   履歴に含まれているため、**前版にあった「全段階完了後に`c5da2ff`を`cherry-pick`する」工程は
   不要**(重複適用になるため削除する)。

## 訂正2: 段階ごとの件数の数え直し

前版の表は段階ごとの件数の合計が本文の総数(210件、実測211件)と一致していなかった
(前版: 15+24+25+15+26+18+43+11 = **177**、不一致)。各段階の区間を`git log --oneline
<前段階境界>..<今回境界> -- Sources/ Tests/ scripts/ | wc -l`で区間ごとに数え直し、境界コミットが
正しく祖先関係にあること(`git merge-base --is-ancestor`)も確認した。

```
段階1 (main..206b1af):        20   ← 前版「15」は誤り
段階2 (206b1af..4f852ea):     24   （前版と一致）
段階3 (4f852ea..5d25866):     39   ← 前版「25」は誤り
段階4 (5d25866..21f74e1):     15   （前版と一致）
段階5 (21f74e1..0c51da7):     41   ← 前版「26」は誤り
段階6 (0c51da7..00f7fd4):     18   （前版と一致）
段階7 (00f7fd4..4f7e832):     43   （前版と一致）
段階8 (4f7e832..d1d6ad1):     11   （前版と一致）
合計: 20+24+39+15+41+18+43+11 = 211   ← 本文総数(実測211件)と一致
```

境界の祖先関係(全て`is-ancestor`で`OK`を確認): `206b1af→4f852ea→5d25866→21f74e1→0c51da7→
00f7fd4→4f7e832→d1d6ad1→harness-remote-phase2`。

## 8段階(訂正後)

| 段階 | コミット範囲(到達点) | 件数(訂正後) | 主な内容(ラベル) | リスク |
|---|---|---|---|---|
| 1 | 〜`206b1af`(2026-12-08) | **20** | rem5/Qwen4モデル統合(既定モデルの切替)、会話プロンプトのキャッシュ再利用 | **中**(既定モデルが変わる、実動作に直結) |
| 2 | 〜`4f852ea`(2026-12-13) | 24 | 初期harness基盤(invariant検査・analysis frame・install repair・practical end-to-end)、GUI再設計初期 | **中**(基盤機能の新規追加、範囲が広い) |
| 3 | 〜`5d25866`(2026-12-19) | **39** | examiner構造化診断・修理ラウンド導入(chappy review 1回目) | **中〜高**(examinerの挙動変更、偽成功判定に直結) |
| 4 | 〜`21f74e1`(2026-12-22) | 15 | examiner再検証・部分修理採用(chappy review 2回目)、kpi.json欄の是正 | **高**(判定ロジックの核心部分) |
| 5 | 〜`0c51da7`(2026-12-24) | **41** | 偽完了検査群の変異監査、GUI parity、HelperNode/HarnessRemote/Strata削除 | **中**(機能削除を含む——削除対象への依存が無いことの確認が要る) |
| 6 | 〜`00f7fd4`(2026-12-25) | 18 | 偽完了検査の変異監査続き、Backburnerデッドロック修正、GUI CRTスタイル | **低〜中** |
| 7 | 〜`4f7e832`(2026-12-26) | 43 | SwiftDataラウンドトリップ検査生成・PerCallContext系検査、アーキテクチャ行数制限への分割リファクタ群 | **中**(1日で最多の43件、リファクタの範囲が広い) |
| 8 | 〜`d1d6ad1`(本セッションまで) | 11 | 本セッション分: Qwen4 chat_template修正、実機自己修復・生存確認・署名診断、holdout再検証機構、ClarifyStage配線、回帰ゲート | **低**(個別にregression確認済み、`MAIN-DIFF-AND-PROMOTION-20261227.md`で反映候補として既出) |

太字が前版からの訂正箇所。ラベル・リスク評価自体は各段階の中身(コミット一覧)を変えていないため
前版から変更していない——変わったのは件数の数え直しのみ。

## 各段階の検証手順(前版から変更なし、再掲)

1. `main`を対象コミットへ(訂正1の手順で)進める直前に、その時点での`swift test`・
   `check_architecture.sh`の結果を記録する。
2. 進めた後、`swift test`・`check_architecture.sh`を**独立に**再実行する。
3. 該当段階がGUI変更を含む場合(段階1・2・5・6・7)は、`swift build --product Harness`が成功
   することを確認する(起動はしない)。
4. 該当段階がexaminer/判定ロジックを含む場合(段階3・4)は、対応する`eval/`配下の既存監査
   ドキュメントを再読し、記載された結果が現在のコードでも再現することを可能な範囲で確認する
   (新規の実機/新規App ID測定は行わない)。
5. 該当段階が機能削除を含む場合(段階5)は、削除前後の`check_architecture.sh`の警告件数に新規
   項目が出ていないこと、削除対象への参照が残っていないことを`rg`で確認する。

## 承認後の実行順序(訂正済み、即実行できる形)

1. `git tag main-backup-pre-reflection-<実行日> main`でバックアップタグを作成。
2. `git cherry-pick c5da2ff`を`harness-remote-phase2`側へ適用(`main`には触れない)。
3. 段階1〜8を順に、`git update-ref refs/heads/main <段階のコミット>`(non-fast-forwardな参照
   付け替えとして明示的に実行、`merge --ff-only`は使わない)で進め、各段階で上記検証を実行・記録。
4. 全段階合格後、最終状態で`swift test`・`check_architecture.sh`をもう一度通し、`eval/`配下に
   `MAIN-REFLECTION-RESULTS-<日付>.md`として全段階の証拠を1つにまとめて記録する。
5. 途中で不合格の段階があれば、その段階の`update-ref`/`reset --hard`による巻き戻し(直前の
   段階のコミット、または手順1のバックアップタグ)と、不合格の原因(どのコミットが疑わしいか)を
   記録して止める——後続段階には進まない。

## 保留事項(変更なし)

- 本計画はまだ未実行。`main`には一切触れていない(本訂正の検証コマンドも全て読み取り専用)。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`は、この計画の実行過程でも
  触れない。
- 新規App ID/bundle IDを作る実機測定はこの計画にもこの訂正作業にも含まれていない。
- 承認が得られ次第、上記順序(訂正後)で止まらず実行できる。
