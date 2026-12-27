# main反映の段階計画(承認待ち、未実行、2026-12-27(日)、23:xx再訂正版 — origin/main起点)

監督指示により、ローカルの`main`(`c5da2ff`)と実際の`origin/main`(`50ff233`)を取り違えていたことが
判明したため、`origin/main`を起点に全面的に訂正する。**`main`・`origin/main`の参照はこの検証・
訂正作業でも一切動かしていない**(下記は全て読み取り専用コマンドの生出力)。

## 訂正2回目: ローカルmainと実main(origin/main)は別物だった

### 実測(本ファイル作成時点)

```
$ git branch -vv | grep main
  main  c5da2ff [origin/main: ahead 1, behind 293] README: related repositories

$ git ls-remote origin main
50ff233c5560b92f51ab1c7f873b8ba02348463b	refs/heads/main

$ git fetch origin main            （refs/remotes/origin/mainの更新のみ。main・harness-remote-phase2は動かない）
$ git rev-parse origin/main
50ff233c5560b92f51ab1c7f873b8ba02348463b   （ls-remoteと一致）

$ git merge-base --is-ancestor origin/main harness-remote-phase2 ; echo $?
0    （YES — origin/mainはharness-remote-phase2の祖先）

$ git merge-base origin/main harness-remote-phase2
50ff233c5560b92f51ab1c7f873b8ba02348463b   （origin/main自身。文字どおりharness-remote-phase2の直線上にある）

$ git rev-list origin/main..harness-remote-phase2 | wc -l
121

$ git rev-list harness-remote-phase2..origin/main | wc -l
0    （origin/mainはharness-remote-phase2に無い独自コミットを持たない）

$ git merge-base --is-ancestor main origin/main ; echo $?
1    （NO — ローカルmain(c5da2ff)はorigin/mainの祖先ではない。ローカルmainはorigin/mainとは
        別系統に分岐したローカル専用ブランチ）
```

**前版(21:xx訂正版)の誤り**: `main..harness-remote-phase2`(ローカルの`main` = `c5da2ff`起点)で
数えていたが、これは実際にpushされている`origin/main`(`50ff233`)とは別物だった。`c5da2ff`は
ローカルにしか存在せず、`origin/main`からは祖先関係にない(=`c5da2ff`は一度も`origin/main`へ
pushされていない、ローカルだけの孤立コミット)。前版の「早送り不可」という結論自体は**ローカルの
`main`を基準にすれば正しかった**が、反映の実務で使うべき基準は`origin/main`であり、
`origin/main`を基準にすれば結論が変わる。

## ローカルmain(c5da2ff)の内容の扱い: 既に両方に吸収済み、持ち出す必要なし

`c5da2ff`の差分(README「Related repositories」5行)を`git show c5da2ff -- README.md`で確認し、
以下の2箇所と**バイト単位で同一内容**であることを確認した:

- `origin/main`の`README.md` 155行目(`git show origin/main:README.md | grep -n`で確認)。
- `harness-remote-phase2`の`README.md` 156行目(現在の作業ツリーで確認)。

`git log -S"Related repositories" --all`で調べると、この内容は`c5da2ff`(ローカルmain)・
`e92b4e6`(harness-remote-phase2側で独立に、おそらく既に過去に反映された同内容のコミット)の
**2つの独立したコミットとして、両系統に既に収束している**。したがって、**ローカルmainの内容を
どこかへ持ち出す(cherry-pickする)必要は無い**——前版(21:xx版)で提案した「`c5da2ff`を
`harness-remote-phase2`へcherry-pickしてから進める」という工程は不要だったと判明したため削除する。
残る論点は、ローカルの`main`という**参照**(孤立した`c5da2ff`というコミットオブジェクトへの
ポインタ)を今後どう扱うか(`origin/main`へ合わせて早送りする、削除する等)だけであり、これは
反映実行の承認と合わせて別途判断する——**今回は何も変更しない**。

## 訂正後の段階分け: origin/main基点、121件(うちSources/Tests/scripts 49件)

`origin/main..harness-remote-phase2`の全コミットは121件、うち`Sources/`・`Tests/`・`scripts/`に
触れるものは49件(`git log --oneline origin/main..harness-remote-phase2 -- Sources/ Tests/
scripts/ | wc -l`で実測)。前版の8段階(211件)のうち、段階1〜6の境界コミット(`206b1af`〜`00f7fd4`)
は**全て既に`origin/main`の祖先に含まれていた**(`git merge-base --is-ancestor <境界> origin/main`
で6件とも確認)——つまり、監督の実測どおり、残っている実際の差分は前版の「段階7」の途中から
「段階8」まで(`origin/main`以降の49件)だけである。この49件を、境界コミット4つに区切り直した:

```
origin/main..d87f5a0:  7件   ancestor-check: OK
d87f5a0..d3622ec:     19件   ancestor-check: OK
d3622ec..4f7e832:     12件   ancestor-check: OK
4f7e832..d1d6ad1:     11件   ancestor-check: OK
合計: 7+19+12+11 = 49   ← origin/main..harness-remote-phase2の実測49件と一致
```

境界の連鎖(`origin/main → d87f5a0 → d3622ec → 4f7e832 → d1d6ad1 → harness-remote-phase2`)は
各区間で`git merge-base --is-ancestor`がOKであることを確認済み——**この連鎖は文字どおりの早送りが
成立する**(各境界は前の境界の子孫であり、`origin/main`自身もharness-remote-phase2の祖先である
ため)。

## 4段階(訂正後、origin/main起点)

| 段階 | コミット範囲(到達点) | 件数 | 主な内容(ラベル) | リスク |
|---|---|---|---|---|
| A | `origin/main`→`d87f5a0`(2026-12-26 07:14) | 7 | HarnessRemote・HelperNode機能削除、Eden/モデル復帰通知の小修正 | **中**(機能削除を含む——削除対象への参照が残っていないことの確認が要る) |
| B | `d87f5a0`→`d3622ec`(2026-12-26 12:34) | 19 | アーキテクチャ行数制限への分割リファクタ群(`AgentLoop`・`LocalPhysicalDeviceService`等)、検査器2件追加 | **低〜中**(リファクタ中心、挙動不変を意図した変更が大半) |
| C | `d3622ec`→`4f7e832`(2026-12-26 21:23) | 12 | PerCallContext系SwiftData検査・SwiftDataラウンドトリップ検査生成の新規導入 | **中**(新しい検査機構の追加、実機/Simulator実証済みとコミットメッセージにあるが本セッションでは未再実証) |
| D | `4f7e832`→`d1d6ad1`(本セッション、2026-12-27) | 11 | 本セッション分: Qwen4 chat_template修正、実機自己修復・生存確認・署名診断、holdout再検証機構、ClarifyStage配線、回帰ゲート | **低**(個別にregression確認済み、`MAIN-DIFF-AND-PROMOTION-20261227.md`・`PROMOTION-CANDIDATES-EVIDENCE-20261227.md`で反映候補として既出) |

前版の8段階中、段階1〜6(ラベル上は「rem5/Qwen4モデル統合」「初期harness基盤」「examiner構造化
診断」「examiner再検証」「偽完了検査群・機能削除」「偽完了検査続き」)は、**origin/mainに既に
含まれているため、今回の反映計画には含めない**(既に実質的に「main」に存在する)。

## 各段階の検証手順(origin/main基点に合わせて更新)

1. 段階を進める直前に、その時点の`swift test`・`check_architecture.sh`の結果を記録する。
2. `git merge --ff-only origin/main <段階の到達コミット>`(文字どおりの早送り、コンフリクト前提の
   マージコミットは作らない)。これが拒否された場合(祖先関係の前提が崩れていた場合)は**即座に
   中断し、再度`merge-base --is-ancestor`で前提を再確認してから報告する**(前版の反省を踏まえ、
   「早送りできるはず」で押し切らない)。
3. 早送り後、`swift test`・`check_architecture.sh`を独立に再実行する。
4. 段階A(機能削除)は、削除対象(`HarnessRemote`・`HelperNode`)への参照が残っていないことを
   `rg`で確認し、`check_architecture.sh`の警告件数に新規項目が無いことを確認する。
5. 段階B(リファクタ)は、分割前後でテスト数・合格数が変わっていないこと(リファクタは挙動不変を
   意図しているため)を`swift test`の実行結果で確認する。
6. 段階C(SwiftData検査の新規追加)は、対応するコミットメッセージが言及する実機/Simulator証拠
   (当時のもの)を`eval/`配下で探し、現在のコードでも該当検査が動作することを可能な範囲で
   確認する(新規の実機/Simulator実行はこのセッションでは行わない)。
7. 段階Dは`MAIN-DIFF-AND-PROMOTION-20261227.md`・`PROMOTION-CANDIDATES-EVIDENCE-20261227.md`の
   既存証拠をそのまま使う(個別のcommit単位で既に検証済み)。

## 戻し方(訂正: 真の早送りなので単純)

早送りのみで進めるため、各段階の巻き戻しは`git update-ref refs/heads/main <前段階の到達コミット、
またはorigin/main>`で即座に行える(マージコミットが存在しないため、コンフリクト解消のやり直しは
発生しない)。安全のため、実行前に`git tag main-pre-reflection-<実行日> origin/main`を打っておく
ことを推奨する(origin/mainの現在地を明示的に記録しておくため)。

## 承認後の実行順序(訂正済み、即実行できる形)

1. `git tag main-pre-reflection-<実行日> origin/main`でタグ作成。
2. 段階A〜Dを順に、`git merge --ff-only`で進め、各段階で上記検証を実行・記録。
3. 全段階合格後、ローカルの`main`参照を`origin/main`の最終到達点(段階Dのコミット)へ合わせる
   かどうか(そのまま早送り、または別途`origin`へのpushを承認するか)を、ここで改めて監督・
   利用者の判断を仰ぐ——**ローカルブランチの更新とリモートへのpushは別の承認事項として扱う**。
4. 途中で不合格の段階があれば、その段階の`update-ref`による巻き戻しと、不合格の原因(どの
   コミットが疑わしいか)を記録して止める——後続段階には進まない。

## 保留事項(変更なし)

- 本計画はまだ未実行。`main`・`origin/main`には一切触れていない(本訂正の検証コマンドは
  `git branch -vv`・`git ls-remote`・`git fetch`(リモート追跡refのみ更新)・`git merge-base`・
  `git rev-list`・`git show`・`git log`のみで、いずれもローカル`main`ブランチの参照自体は
  動かしていない)。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`は、この計画の実行過程でも
  触れない。
- 新規App ID/bundle IDを作る実機測定はこの計画にもこの訂正作業にも含まれていない。
- 承認が得られ次第、上記順序(訂正後)で止まらず実行できる。
