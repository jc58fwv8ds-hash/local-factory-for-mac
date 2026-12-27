# 実機インストール/起動の汎用自己修復: 実装・検証結果(2026-12-27)

設計は`DEVICE-SELF-REPAIR-DESIGN-20261227.md`(実装前に記録、変えていない)。この結果は成功率113/150・
realistic16〜20・Stage結果・Glimmerフォールバック集計のいずれにも混ぜない。

## 実装したもの

- `Sources/HarnessCore/PhysicalDeviceInstallLaunchRetry.swift`(新規): `PhysicalDeviceFailureClassifier`
  (`installFailed`/`launchFailed`の理由文字列を`.retryable`/`.stopEarly`に分類)、
  `PhysicalDeviceAttemptRecord`(試行ごとの証拠)、`PhysicalDeviceInstallLaunchRetrier`(有界リトライ本体)。
- `Sources/HarnessCore/LocalPhysicalDeviceService.swift`(修正): install(旧162-172行)・launch
  (旧174-188行)の直書き2ブロックを、1回の試行を表すクロージャにまとめて`installLaunchRetrier.run(
  attempt:reDetectReachable:)`へ渡す形に変更。`reDetectReachable`は`deviceInventory.listDevices()`の
  再実行(到達性)と`preparationProvider.inspect(deviceIdentifier:)`の再実行(`isReady(for:)`、ロック中の
  passcodeチェックも含む)の両方を行う。最終的に全試行失敗した場合は、試行履歴を
  `PhysicalDeviceInstallLaunchRetrier.enrichedDescription`で1本の文字列に畳み込み、従来どおりの
  `installFailed`/`launchFailed`の`reason`として投げる(`summary.json`の`"error"`フィールドに、
  追加の型を増やさずそのまま載る)。
- `launchFailed(nil)`限定、`installFailed(nil)`限定のような決定的な特殊ケース分岐は追加していない
  (分類器は理由文字列のパターンだけを見ており、どのアプリ・どの課題かは一切参照しない)。

## 単体テスト(実機不使用、フェイクのみ)

`Tests/HarnessAppTests/PhysicalDeviceInstallLaunchRetryTests.swift`(新規、6件、全て合格):

1. `classifiesKnownStandingReasonsAsStopEarly` — ロック中・起動直後終了は`.stopEarly`、理由不明
   (`nil`)は`.retryable`、ビルド系エラーは今回の対象外として`.stopEarly`扱い(リトライ層に来ない)。
2. `aTransientFailureRecoversOnRetry` — 1回目失敗・2回目成功で`attempts==2`、再検出がちょうど1回
   (リトライの直前)だけ呼ばれることを確認。
3. `aStandingFailureStopsEarlyWithoutExhaustingTheBudget` — `maxAttempts:5`でもロック中は1回で打ち切り、
   再検出は一度も呼ばれない(無駄なリトライをしないことの直接確認)。
4. `anUnknownReasonFailureExhaustsTheGenericRetryPathHonestly` — 理由不明(`nil`)は上限(3回)まで
   使い切り、各回の再検出結果(到達可/不可が交互)が履歴に記録され、最後の試行には再検出結果が
   無い(`nil`、リトライしないため)ことを確認。**黙って成功扱いにしない**ことも、この経路が最終的に
   `.gaveUp`を返すことで直接確認している。
5. `theRetryIsStructurallyBoundedNotJustByCount` — `maxAttempts:1`なら1回のみで即終了(無限ループに
   なりえない構造であることの確認)。
6. `enrichedDescriptionCarriesEveryAttemptsReasonAndClassification` — 最終エラーの文字列に、全試行の
   理由と試行番号が含まれることを確認。

```
✔ Test aTransientFailureRecoversOnRetry() passed after 0.001 seconds.
✔ Test theRetryIsStructurallyBoundedNotJustByCount() passed after 0.001 seconds.
✔ Test classifiesKnownStandingReasonsAsStopEarly() passed after 0.001 seconds.
✔ Test enrichedDescriptionCarriesEveryAttemptsReasonAndClassification() passed after 0.001 seconds.
✔ Test aStandingFailureStopsEarlyWithoutExhaustingTheBudget() passed after 0.001 seconds.
✔ Test anUnknownReasonFailureExhaustsTheGenericRetryPathHonestly() passed after 0.001 seconds.
✔ Suite PhysicalDeviceInstallLaunchRetryTests passed after 0.001 seconds.
```

## 既存テストの退行確認

- `swift test`(全件): **1088件合格**(既存1082件 + 新規6件、退行なし)。
- `PATH="/opt/homebrew/bin:$PATH" ./scripts/check_architecture.sh`: 既知2件
  (`PracticalTaskRunner+AgentLoop.swift`・`TaskOrchestrator.swift`)のまま、増えていない。
  `LocalPhysicalDeviceService.swift`は313行(上限350行以内、新規コードを追加しても収まった)。
- `.build/debug/HarnessCoreChecks`: 全項目合格。

## 実機での検証: 範囲と未実証部分(正直な記録)

realistic19のs-206(`launchFailed(nil)`)・s-208(`installFailed(nil)`)という**2件の実機レイヤー失敗
(n=2)**が、今回の実装の直接の動機であり、分類器の`.retryable`判定(`reason==nil`は未知理由として
リトライ対象)はこの2件の実際の挙動と一致するよう設計した。

ただし、**今回は新しいリトライ付きコードを実機で改めて走らせて再現確認する作業は行っていない**
(理由: 1) `--practical-new-app`を1回動かすには実機ビルド・インストールの往復で数分かかり、かつ
実機の接続状態(ロック・接続の揺らぎ)は今操作しても再現性よく誘発できない。2) 「意図的にロック状態を
作って試す」ことは、ユーザーの実機の挙動を人為的に不安定にする操作であり、今回のタスクの範囲
(安全に隔離できる形)を超えると判断した)。**この点は未実証のまま正直に記録する**(単発観測で
「実機でも動く」と断定しない)。実機での検証を行う場合は、次回以降のバッチで新規アプリ系タスクが
選ばれた際に、`summary.json`の`"error"`文字列に試行履歴(`試行N/M`)が実際に現れるかを確認する形で
行うのが安全かつ現実的だと申し送る。

## scripts/package_release.sh・harness-remote-phase2-plan.md・GUI未コミットファイルへの変更

`git status`で確認: 変更したのは`Sources/HarnessCore/LocalPhysicalDeviceService.swift`(修正)・
`Sources/HarnessCore/PhysicalDeviceInstallLaunchRetry.swift`(新規)・
`Tests/HarnessAppTests/PhysicalDeviceInstallLaunchRetryTests.swift`(新規)・本評価ディレクトリの
2ファイルのみ。`scripts/package_release.sh`(既存のローカル差分のみ)・`harness-remote-phase2-plan.md`
(未追跡のまま)には触れていない。他のGUI関連未コミットファイルも存在しなかった。
