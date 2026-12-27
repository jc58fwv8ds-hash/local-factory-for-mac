# 普段使い候補の検証材料整理(2026-12-27(日))

`MAIN-DIFF-AND-PROMOTION-20261227.md`で挙げた反映候補を、各候補ごとの証拠へ直接たどれる形に
整理する(新しい判断は加えない、既存証拠の再整理のみ)。

## 候補1: 実機install/launch/署名ビルドの境界的自己修復

- **コミット**: `ab8f074`(install/launch自己修復)・`316251d`(installFailed診断捕捉)・
  `9d56489`(launch生存確認)・`5bfb0e7`(署名ビルド診断・リトライ)。
- **変更範囲**: `Sources/HarnessCore/PhysicalDeviceInstallLaunchRetry.swift`(新規)・
  `Sources/HarnessCore/LaunchLivenessCheck.swift`(新規)・
  `Sources/HarnessCore/LocalPhysicalDeviceService.swift`・`+Build.swift`。
- **実機検証**: `eval/device-self-repair-live-20261227/`(install/launch自己修復の実機確認)・
  `eval/realistic21-20261227/SIGNED-BUILD-ONLY-VERIFICATION-20261227.md`(署名ビルド診断)。
- **regression**: `Tests/HarnessAppTests/PhysicalDeviceInstallLaunchRetryTests.swift`・
  `LaunchLivenessCheckTests.swift`で単体確認、`swift test`全体で合格(各コミット時点で確認済み)。
- **既存動作への影響**: 実機経路にのみ影響。実機installは今回のルールで凍結中のため、**反映しても
  このセッションでは再実証できない**(反映は利用者側の判断で行う場合、反映後すぐの実機再確認を
  推奨)。

## 候補2: `--practical-repo-task`のholdout再検証機構

- **コミット**: `d85f37e`。
- **変更範囲**: `Sources/HarnessKernelPilot/PracticalTaskRunner+RepoTask.swift`
  (オプション引数、12引数構成の時だけ発動)。
- **検証**: `eval/detector-audit-20261227/`(偽成功検出器の敵対的監査、7クラス0件見逃し)。
  realistic22〜28の全バッチがこの機構を使って判定しており、累計で偽成功0件(各`RESULTS.md`)。
- **既存動作への影響**: オプション引数を渡さない既存呼び出しは無変更(realistic16〜21は9/10引数の
  まま動作)。

## 候補3: ClarifyStageの`--practical-repo-task`配線(既定off)+クラッシュ修正

- **コミット**: `4dffe71`(配線)・`2ad2151`(クラッシュ修正)。
- **変更範囲**: `Sources/HarnessKernelPilot/PracticalTaskRunner+RepoTask.swift`。
- **検証**: `eval/realistic25-20261227/`(self/oracle実測、n=2・5実行)。
- **既定動作**: `clarify`オプション省略時は既存動作と完全同一(realistic26〜28で確認、`clarify`キー
  が`summary.json`に出現しないことを確認済み)。
- **反映時の注意**: `eval/realistic25-20261227/CLARIFY-DECISION-20261227.md`の決定どおり、
  **selfモードを既定の自動実行経路に組み込まないこと**。oracleは参照解が実在する評価用途のみ。

## 候補4: 本日の回帰省略ゲート

- **コミット**: `d1d6ad1`。
- **変更範囲**: `scripts/regression_gate.sh`(新規、`package_release.sh`は変更なし)。
- **検証**: `eval/regression-gate-20261227/`(両分岐の実地検証)。
- **既存動作への影響**: 新規スクリプトの追加のみ、既存の`swift test`・`check_architecture.sh`の
  呼び出し方自体は変更していない(呼ぶかどうかの判断を外側に足しただけ)。

## 整理の結論

4候補とも、(a)変更範囲が特定コミット・特定ファイルに限定され、(b)既存動作への影響が既定off/
オプション引数で無効化されていることを確認済みで、(c)対応する実地検証記録を個別に持つ。
この整理自体は反映の実行ではない——main反映は引き続きユーザー承認待ちで保留。
