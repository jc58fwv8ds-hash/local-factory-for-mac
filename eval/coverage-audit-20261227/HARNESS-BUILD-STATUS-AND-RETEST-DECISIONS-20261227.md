# origin/mainのビルド確認・outputs版の鮮度・実使用再テストの残り判断事項(2026-12-27(日))

モデル/エフォート: Claude Sonnet 5、このセッション開始時に設定されたエフォート
(`reasoning_effort=20`相当、セッション起動パラメータでありツール呼び出しで変更する手段が無いため
明示する)。

## 1. origin/main(`d1d6ad1`)のビルド確認(起動せず、保護ファイル未使用)

作業ツリーは切り替えず、使い捨ての`git worktree add --detach /Users/yuta/Tools/main-build-verify
origin/main`で別ディレクトリを用意し、そこで`swift build --product Harness`を実行した
(`scripts/package_release.sh`は実行も変更もしていない)。

```
$ swift build --product Harness
...
Build complete! (52.14秒)
```

成功を確認後、`git worktree remove --force`で後片付け済み。`git status --short`で保護ファイル2件
(`scripts/package_release.sh`・`harness-remote-phase2-plan.md`)が本作業の前後で変化していない
ことを確認した。パッケージング(アイコン・署名・`.app`化)自体は`package_release.sh`の領分であり、
今回は踏み込んでいない(ビルド可否の確認のみ)。

## 2. outputs/配下の最新版の鮮度

`outputs/`の最新は`Harness-v0.9.276.app`(署名時刻2026-12-26 9:25:21)で変化なし(新しい版は
増えていない)。`HARNESS-APP-PROVENANCE-20261227.md`の推定(reflog区間`2928723..3b69042`)を
踏まえ、署名時刻がその区間の**直前**であることから、ビルド元は`2928723`(2026-12-26 08:54:19)
である可能性が最も高いと判断した。

```
$ git merge-base --is-ancestor 2928723 d1d6ad1 ; echo $?
0   （2928723はd1d6ad1の祖先 — 整合的）

$ git rev-list 2928723..d1d6ad1 | wc -l
108   （v0.9.276のビルド元からmain(d1d6ad1)までの全コミット差）

$ git log --oneline 2928723..d1d6ad1 -- Sources/ Tests/ scripts/ | wc -l
41    （うちSources/Tests/scriptsに触れるもの）
```

この41件には、**本日のClarifyStage配線(`4dffe71`・`2ad2151`)・holdout再検証機構(`d85f37e`)・
実機自己修復関連の分割リファクタ(`9cd9f3e`)**、およびアーキテクチャ分割リファクタ・SwiftData
検査群(段階B・C相当)が丸ごと含まれる。

### 結論: 既存のoutputs/は実使用再テストに不十分

`v0.9.276`は`main`の現在地(`d1d6ad1`)から108コミット(Sources/Tests/scripts換算41件)遅れており、
**今回反映した内容(ClarifyStage・holdout機構・実機自己修復の分割整理・SwiftDataラウンドトリップ
検査・アーキテクチャリファクタ)を一切含んでいない**。これらの反映内容を実際に使って実使用再
テストを行いたい場合、既存の`outputs/`では確認にならない——**新規パッケージが必要**と判断する。
ただし、新規パッケージの実行(`package_release.sh`の起動)自体は本セッションからは行わない
(ユーザーの判断待ち)。

## 3. 実使用再テスト開始に残る判断事項(箇条書き、ユーザー判断待ち)

`REAL-USE-RETEST-PROCEDURE-20261227.md`(前提条件の確認・安全範囲・記録の分離方針)とは重ならない、
**まだ決まっていない選択肢**のみを挙げる。

- **対象プロジェクト**: 新規の小さなお試しプロジェクトにするか、実際に使っている本物のプロジェクト
  (過去に言及のあった実在アプリ等)にするか。後者なら対象プロジェクトのバックアップ方針(実使用
  テストで壊れた場合の復旧手段)も合わせて決める必要がある。
- **依頼文の出し方**: 今回のバッチ群(realistic16〜28)の指示文はいずれも意図的に明確・具体例付き
  で書いたもの(ambiguous性を排した書式)。実使用再テストでは、ユーザーが普段実際に書くとおりの
  自然な(多少曖昧でもよい)依頼文にするのか、それとも今回同様の明確な書式を踏襲するのかで、
  何を確認したいか(ClarifyStage配線の実地挙動を見たいなら曖昧な依頼文の方が適する等)が変わる。
- **記録先**: 今回の合成評価は`eval/realisticNN-YYYYMMDD/`形式で記録してきたが、実使用再テストは
  合成評価と明確に区別する必要がある(`REAL-USE-RETEST-PROCEDURE-20261227.md`にも明記済みの方針)。
  具体的なディレクトリ名・ファイル形式(例: `eval/real-use-YYYYMMDD/`か、別の場所か)はまだ決めて
  いない。
- **新規パッケージの要否の最終判断**: 上記2の結論(既存outputsは不十分)を踏まえ、実使用再テストを
  v0.9.276のまま行う(今回の反映内容は確認対象に含めない)か、新規パッケージを待つ(`package_release.sh`
  の実行をユーザー側で行う)かの選択。
