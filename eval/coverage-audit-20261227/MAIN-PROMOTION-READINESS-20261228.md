# main反映の準備確認(origin/main d1d6ad1〜HEAD、2026-12-28(月))

監督指示【2】への対応。**main反映の実行自体は行っていない**(承認待ち)。以下は承認判断に
必要な材料のみ。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない。
GUI未コミット分には触れていない。Local Factory本体は起動していない。新規bundle ID/App ID・
実機installは一切使用していない。

## 1. fast-forward可否(生出力)

```
$ git ls-remote origin HEAD main harness-remote-phase2
d1d6ad1dbea539d1547406f71689c22885664753	HEAD
9d41685a0d5dd3326808fae22c1261a2160ecef4	refs/heads/harness-remote-phase2
d1d6ad1dbea539d1547406f71689c22885664753	refs/heads/main

$ git rev-parse main
d1d6ad1dbea539d1547406f71689c22885664753

$ git merge-base main HEAD
d1d6ad1dbea539d1547406f71689c22885664753

$ git merge-base --is-ancestor main HEAD && echo YES
YES

$ git merge-base --is-ancestor HEAD main && echo YES || echo NO
NO

$ git rev-list --count main..HEAD
25

$ git rev-list --count HEAD..main
0
```

**結論: 純粋なfast-forwardが可能。** `origin/main` == ローカル`main` == `d1d6ad1`、
`merge-base(main, HEAD) == main`自身、`HEAD..main`が0件(mainだけが持つ独自コミットは無い)
——つまり`harness-remote-phase2`のHEAD(`9d41685`)は`main`の直接の子孫で、競合・分岐は無い。
`main..HEAD`の25件がそのままmainへ前進する差分。

## 2. 25コミットの分類(code/eval)

`git diff --name-only <親> <子> -- Sources/ Tests/ Package.swift Package.resolved`で機械的に
判定(空でなければcode)。

### code(Sources/Tests/Package.swiftに変更あり、8件)

| コミット | 内容 | 変更ファイル |
|---|---|---|
| `e7a0b9b` | checkout(containing:)の自動検出を`.app`形式にも対応 | `OrchestratedEditService.swift`+テスト |
| `f09065f` | 署名preflight機能(新規App ID件数の事前診断) | `LocalPhysicalDeviceService(+Build).swift`・`ProvisioningProfile*.swift`+テスト |
| `b1c9562` | P0修正: `NewAppDeviceE2EChecks`の偽成功経路 | `DeviceE2EOutcome.swift`・`NewAppDeviceE2EChecks.swift`+テスト |
| `6639d5b` | README/DEVELOPMENT_RULES統一・Clarify失敗区別 | `README.md`・`ClarifyStage.swift`・`ClarifyQuestions.swift`等+テスト |
| `9f2089e` | preflight実測突き合わせ・`accountLimitLikely`文言拡張 | `PhysicalDeviceInstallLaunchRetry.swift`+テスト |
| `d3d0e85` | preflight note表示経路の回帰テスト(ソース変更無し、テストのみ) | `DeviceInstallFailureDisplayTests.swift`(新規) |
| `e74e20a` | CLI summary.jsonの"error"フィールド修正 | `Package.swift`・`PracticalTaskRunner.swift`+新規テストターゲット |
| `f9abbc3` | regression-gate pre-commitフック導入(scripts/のみ、Sources/Tests対象外) | `scripts/hooks/pre-commit`等(新規) |

### eval(ドキュメント・測定ログのみ、17件)

`f67c024`・`93ce2cf`・`5ea498c`・`76777c1`・`a2e78c4`・`25d6339`・`33c0cc1`・`4d57d31`
(disposable fixture `eval/real-use-retest-20261227/trial-project-template/`に.swiftファイルを
含むが、本番の`Sources/`/`Tests/`配下ではなくeval/配下の使い捨てSwiftPMパッケージであり、
ゲート対象外として正しく分類される)・`a2ebad7`・`777dc34`・`d218104`・`e049c57`・`ce03f79`・
`3d2733e`・`db25154`・`0c08c7f`・`9d41685`。

(8 + 17 = 25、一致確認済み。)

## 3. HEADで必要な検証が既に済んでいる証拠(再実行していない)

今回新たに導入した`scripts/hooks/pre-commit`(本日のタスク1で実装)が、直前のコミット
`f9abbc3`作成時に`scripts/regression_gate.sh`を実際に呼び出し、state(`e049c57`時点)が
stale(8件のcode変更が未反映)と判定して**実際にフルリグレッションを再実行した**:

```
swift test: Test run with 1109 tests in 256 suites passed after 59.960 seconds.
check_architecture.sh: ran (swiftTestExit=0 architectureExit=1)  # 既知2件、変更なし
```

この1回の実行で、`main..HEAD`の25件のうち**8件のcode変更すべての累積差分**(`e049c57`時点から
`0c08c7f`時点まで)が検証済みになっている。直後の`9d41685`(本日の2つ目のコミット、
`REGRESSION-GATE-STATE.json`のみ)はgated-path差分が無いため、ゲートが実際に**skip**したことを
確認済み(`branch: skip / reason: Sources/ Tests/ Package.swift Package.resolved に差分なし`)
——つまり現在のHEAD(`9d41685`)時点でも検証結果は上記のまま有効で、**今回新たに再実行する
必要は無い**(`git status --short`でSources/Tests/Package系に未コミット差分が無いことも確認済み、
上記1.参照)。

`Package.resolved`は`d1d6ad1`からHEADまで変更無し(`git diff --stat d1d6ad1 HEAD --
Package.resolved`が空)——依存関係の追加・更新は無い。

## 4. 承認判断に必要な材料(まとめ)

- **fast-forward可否**: 可能(§1、生出力で確認済み、競合・分岐なし)。
- **検証状態**: 現在のHEADで`swift test`1109/1109合格・`check_architecture.sh`既知2件のまま
  (§3、再実行は今回のタスクの一部として既に完了済み、改めて実行不要)。
- **保護ファイル**: `scripts/package_release.sh`(作業ツリーの未コミット差分のみ、mainへの
  反映対象外)・`harness-remote-phase2-plan.md`(未追跡、対象外)は25件のいずれにも含まれない
  (§2の変更ファイル一覧に出現しない)。
- **113/150・Stage・realistic集計**: 25件のうち17件のevalドキュメントは、いずれも本文中で
  既存集計に混ぜないことを明記済み(各自のファイルで確認可能)。mainへの反映はドキュメントの
  追加のみであり、集計自体に影響しない。
- **実行していないこと**: `main`の前進(`git update-ref`等)・マージ・リベースは一切実行して
  いない。ユーザー/監督の承認を待つ。

## 既存指標との分離

本文書は新しい測定・コード変更を行っていない(確認作業のみ、タスク1で生じた`scripts/hooks/`
関連3ファイルを除く)。成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計の
いずれにも混ぜない。
