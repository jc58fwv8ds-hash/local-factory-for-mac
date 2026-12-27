# main反映の実行結果(2026-12-27(日)、ユーザー承認済み)

`MAIN-REFLECTION-STAGED-PLAN-20261227.md`(訂正版、origin/main起点・4段階)を実行した。
結果は成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計のいずれにも混ぜない。

## 実行方法(安全策)

`harness-remote-phase2`ブランチ(保護ファイル2件の未コミット差分を含む作業ツリー)は一度も
チェックアウトを切り替えず、各段階の検証は`git worktree add --detach <段階のコミット>`で
別ディレクトリに作った使い捨てworktreeの中だけで行った。`main`の前進は`git update-ref
refs/heads/main <コミット>`(プラム管理コマンド、作業ツリーに影響しない)で行い、
`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には実行前・実行後とも一切触れて
いない(各段階後に`git status --short`で確認済み、全て本ファイル作成時点でも未変更のまま)。

バックアップ: 実行前に`git tag main-pre-reflection-20261227 origin/main`(=`50ff233`)を作成済み。

## 副次的な発見: `/tmp`配下のworktreeでは一部テストが誤って失敗する(環境要因、コード起因ではない)

段階Aの検証を最初`/private/tmp/main-reflection-verify`で行ったところ、`IsolatedPackageExecutionTests`
等(`HarnessExecutionTests`、サンドボックス隔離実行の機構そのものを検証するテスト群)が
決定的に失敗した(2回再実行して再現)。本来のチェックアウト(`/Users/yuta/Tools/
local-factory-for-mac`)では同じテストが合格することを確認し、worktreeを`/Users/yuta/Tools/
main-reflection-verify`(mainリポジトリと同じ階層)へ作り直したところ合格した——**サンドボックス
機構が`/tmp`配下のパスを許可リストに含んでいない(または`.git`がファイル参照になるworktree特有の
構造を想定していない)ことによる環境要因**であり、コミットそのものの欠陥ではないと判断した。
以降の全段階の検証は`/Users/yuta/Tools/main-reflection-verify`で統一して行った。

## 各段階の検証結果

| 段階 | 到達コミット | swift test | check_architecture.sh | 削除安全性(段階Aのみ) |
|---|---|---|---|---|
| A | `d87f5a0`(2026-12-26 07:14、HarnessRemote/HelperNode削除含む) | **1008/1008合格** | 14件(段階Bで解消される既知のリファクタ待ち件数、新規項目ではない) | `rg`で`HarnessRemote`/`HelperNode`の残存参照を確認——全て「削除済み」と明記する歴史コメントか、テストfixtureの文字列("HarnessRemote"をサンプルプロジェクト名として使うテスト)のみで、機能コードからの依存は無し |
| B | `d3622ec`(2026-12-26 12:34、アーキテクチャ分割リファクタ群) | **1031/1031合格** | **2件**(既知の2件まで解消、リファクタの意図どおり) | — |
| C | `4f7e832`(2026-12-26 21:23、SwiftData/PerCallContext検査群) | **1082/1082合格** | 2件(既知のまま) | — |
| D | `d1d6ad1`(本セッション、2026-12-27) | **1094/1094合格** | 2件(既知のまま) | — |

4段階とも`git merge-base --is-ancestor`で祖先関係を確認済みの上で`update-ref`により前進させた
(実際には早送りと同一の結果——目標コミットが現在のrefの子孫であることを保証してから動かした)。
途中で不合格の段階は無く、全段階が計画どおり完了した。

## 最終状態の確認

```
$ git fetch origin main   （push直前、origin/mainが動いていないことを再確認）
$ git rev-parse origin/main
50ff233...   （変化なし、push前）

$ git push origin main
To https://github.com/jc58fwv8ds-hash/local-factory-for-mac.git
   50ff233..d1d6ad1  main -> main

$ git ls-remote origin main
d1d6ad1dbea539d1547406f71689c22885664753	refs/heads/main

$ git rev-parse main
d1d6ad1dbea539d1547406f71689c22885664753
```

**`origin/main`(ls-remoteで確認)とローカル`main`は`d1d6ad1`で完全に一致した。**
`harness-remote-phase2`ブランチは`a2e78c4`のまま(今回の反映で得られた対象コミットの先にある
今回の評価・監査ドキュメントのみのコミット群)——作業ブランチ自体は変更しておらず、分岐の形を
保っている。

## 遵守事項の確認

- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`: 全段階・push前後を通じて
  未変更(`git status --short`で継続確認)。
- `outputs/`(2.1GB)・`.build`系: 削除・変更なし。
- 新規App ID/bundle IDを作る実機測定: 実施していない。
- 新規合成測定(realistic29以降): 開始していない。
- 成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計には混ぜていない
  (本ファイル自体がそれらのどの集計の対象にもなっていない)。
