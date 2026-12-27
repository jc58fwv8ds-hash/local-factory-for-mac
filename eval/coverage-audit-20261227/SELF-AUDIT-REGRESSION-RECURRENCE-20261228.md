# フルリグレッション再発の自己監査(d1d6ad1〜0c08c7f、2026-12-28(月))

監督指示への対応。regression-skip gate(`scripts/regression_gate.sh`、d1d6ad1で導入)以降、
`0c08c7f`までの23コミット全件を`git diff --stat <親> <子> -- Sources/ Tests/ Package.swift
Package.resolved`で確認した。

## 数えた結果

- 23コミット中、Sources/Tests/Package系に変更の無いコミット(ドキュメントのみ): **16件**
  (`f67c024`・`93ce2cf`・`5ea498c`・`76777c1`・`a2e78c4`・`25d6339`・`33c0cc1`・`4d57d31`・
  `a2ebad7`・`777dc34`・`d218104`・`e049c57`・`ce03f79`・`3d2733e`・`db25154`・`0c08c7f`)。
- うち、ゲート(`regression_gate.sh`)を正しく使った(stale→run、current→skip): `ce03f79`・
  `d218104`の2件。commit本文に明記されている。
- うち、何も再実行しなかった(正しい、ゲート未使用でも無駄は発生していない): `f67c024`・
  `93ce2cf`・`76777c1`・`a2e78c4`・`33c0cc1`・`a2ebad7`・`777dc34`・`e049c57`・`db25154`・
  `0c08c7f`の10件。
- `25d6339`(main反映実行)・`4d57d31`(TrialNotes 2/2)・`5ea498c`(手順doc内の前提条件記述)の
  3件の「swift test」言及は、いずれも本ブランチの既存コードの無駄な再実行ではない(別ref/別
  プロジェクトの検証、または前提条件の記述であり、再発の定義に該当しない)。

### 再発: 1件確認

**`3d2733e`(try? await 66件triage)**: ゲートの状態(`e049c57`時点のstateが`ce03f79`で正しく
記録され、直後の`9f2089e`で実コード変更がありゲートが正しくrunしていれば、`3d2733e`時点では
stateは既にcurrent——`regression_gate.sh`を呼べばゼロコストでskipしていたはずの場面で、
`scripts/regression_gate.sh`を一切呼ばず、`swift test`・`check_architecture.sh`を直接Bashで
手動実行した(コミット本文に"swift test (1108/1108)"とあるのみで、ゲートへの言及が無い)。
ゲート導入後、既にツールが存在するにもかかわらず手動で同じ無駄を繰り返した**1件の再発**。

## 対応: 決定的なゲート拡張(手動バイパスを塞ぐ)

ゲート自体は正しく設計されているが、**呼び出すかどうかが各ターンの判断に委ねられており
(opt-in)、覚えていなければ素通りする**ことが今回の再発の直接原因。これを「次からは気をつける」
という記録だけで終わらせず、コミットのたびに**強制的に**ゲートを経由させる仕組みを実装した:

- `scripts/hooks/pre-commit`(新規): `git commit`のたびに`scripts/regression_gate.sh`を無条件に
  呼び出し、失敗(exit非0、実際のswift test失敗)時はcommit自体をブロックする。ゲート自身の
  skip/run判定ロジックには一切手を加えていない(二重実装を避ける)。
- `scripts/install_hooks.sh`(新規): 上記を`.git/hooks/pre-commit`へ導入する(gitの仕様上
  `.git/hooks/`自体は追跡されないため、追跡可能な場所にソースを置きインストーラで配置する形)。
  **本セッションで実際に実行し、現在このリポジトリで有効化済み**(`.git/hooks/pre-commit`存在・
  実行権限を確認済み)。
- `scripts/test_pre_commit_regression_gate.sh`(新規、回帰テスト): 実ビルドを伴わない分離された
  一時gitリポジトリで、フックが(1)ゲートが成功(exit 0)した場合にcommitを許可すること、
  (2)ゲートが失敗(exit 1)した場合にcommitを実際にブロックすること、(3)ゲート自体が存在しない
  場合は無言で壊れずcommitを許可すること、の3シナリオを確認する。実行結果:

```
$ bash scripts/test_pre_commit_regression_gate.sh
PASS: commit allowed when regression_gate.sh exits 0
PASS: commit blocked when regression_gate.sh exits 1
PASS: commit allowed (not silently broken) when regression_gate.sh is absent
ALL PASS
```

## このコミット自体への適用

本コミット(ドキュメント+scripts/のみ、Sources/Tests/Package系の変更なし)も、インストール済みの
`pre-commit`フック経由で`regression_gate.sh`を実際に通している。現在の`REGRESSION-GATE-STATE.json`
記録(head=`e049c57`)は`9f2089e`・`d3d0e85`・`e74e20a`の実コード変更より古いため、**フックが
"run"分岐(フルリグレッション実際に再実行)を選ぶのは正しい動作**(stale状態の解消)であり、これは
今回のゲート拡張が意図どおり機能している証拠そのもの。

## 既存指標との分離

本監査は新しい測定を行っていない(過去コミットの`git diff --stat`確認と、再発1件への対処のみ)。
成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計のいずれにも混ぜない。
`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない。新規App ID・
bundle ID・実機installは一切使用していない。
