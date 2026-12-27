# regression_gate.sh 実装・両分岐の実地検証(2026-12-27(日))

`eval/coverage-audit-20261227/SELF-AUDIT-WASTE-20261227.md`で提案した「結果に影響する差分が
無ければフルリグレッションを省略する」を、提案止まりにせず`scripts/regression_gate.sh`として
実装した(新規ファイル、`scripts/package_release.sh`には一切触れていない)。

## 仕組み

- 状態は`REGRESSION-GATE-STATE.json`(リポジトリ直下、git管理)に前回合格時点の`head`を記録する。
- 毎回、`git diff --stat <前回head> <現在HEAD> -- Sources/ Tests/ Package.swift Package.resolved`
  と、同じパスに対する`git status --porcelain`(作業ツリーの未コミット差分)の両方を確認する。
  **どちらも空のときだけ**省略する。
- 省略するときは、対象HEAD・差分ゼロの証拠(`diff-against-last-known-good.txt`)・前回結果
  (`previous-state.json`のコピー)を証拠ディレクトリに書き出す。
- 差分がある(またはコミット履歴上前回状態が存在しない)ときは、フルの`swift test`・
  `check_architecture.sh`を実行し、`swift test`が合格した場合に限って状態ファイルを新しいHEADで
  更新する(失敗したHEADを「合格済み」として記録しない)。

## 両分岐の実地検証(本ファイル作成時点で実施済み)

1. **実行する分岐(差分あり)**: `Sources/HarnessKernelPilot/HarnessKernelPilot.swift`に未コミットの
   1行を追加した状態で実行 → `branch: run`(`verify-dirty-tree-decision.txt`)、
   `git status --porcelain`の差分が`working-tree-dirty.txt`(`verify-dirty-tree-evidence.txt`)に
   記録され、実際に`swift test`がフル実行されたことを確認(スクリプト自体の標準出力ログで確認、
   該当行追加後に正常終了・元に戻してから状態確認)。
2. **初回実行(前回状態なし)**: `REGRESSION-GATE-STATE.json`が存在しない状態で実行 →
   `branch: run`(`verify-run-branch-decision.txt`)、フル`swift test`が実行され1094/1094合格
   (`verify-run-branch-swift-test-tail.txt`)、状態ファイルが新規作成された。
3. **省略する分岐(差分なし)**: 2の実行後、`Sources/`・`Tests/`・`Package.swift`を一切変更しない
   状態で再実行 → `branch: skip`(`verify-skip-branch-decision.txt`)、
   `git diff --stat <head> <head>`が空であることの証拠(`verify-skip-branch-diff-evidence.txt`)と、
   前回合格結果(`verify-skip-branch-previous-state.json`)が記録され、`swift test`は実行されな
   かった(標準出力に`swift test`のログが一切現れないことを確認)。

両分岐とも証拠付きで確認済み。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には
一切触れていない(`git status`で確認)。
