# 署名/ビルド層の生ログ保存・分類・signingRepairer配線の再診断(2026-12-27(日)、2回目)

監督指示への対応。realistic21で4/5が`buildFailed(provisioningFailed)`でinstall未到達だった件に
ついて、新規bundle ID・実機installは一切使わず、既存コード・テストのみで切り分けた。

## 結論(先に)

**`5bfb0e7`で実装済みの生ログ保存・汎用分類・有界リトライ・`signingRepairer`配線は、再確認の結果
いずれも正しく実装・配線されており、今回あらためて修理が必要な欠陥は見つからなかった。**
唯一残る未確認範囲は「この経路が本物の失敗に対して実際に発火したことが一度も無い」という事実
そのものであり、これは新規実機activity無しには閉じられない(後述)。単発の再読みであり、
将来さらに別の観点で見直せば何か見つかる可能性を否定はしない。

## 再確認した項目と証拠

### 1. 呼び出し経路が1本であること(配線漏れ・迂回路の有無)

```
$ grep -rn "signedBuildArguments" Sources/HarnessCore/*.swift
LocalPhysicalDeviceService+Build.swift:20:   arguments: signedBuildArguments(...)   ← 唯一の呼び出し
LocalPhysicalDeviceService+Build.swift:119:  func signedBuildArguments(...)          ← 定義
$ grep -rln "xcodebuild" Sources/HarnessApp/*.swift
(該当なし — GUI側に別経路の署名ビルド呼び出しは無い)
$ grep -n "signedBuild(prepared" Sources/HarnessCore/LocalPhysicalDeviceService.swift
130:  try await signedBuild(prepared: prepared, device: device, signing: signing, derivedDataURL: derivedDataURL)
```

`LocalPhysicalDeviceService.run()`から`signedBuild(...)`(`5bfb0e7`で追加した有界リトライ付き版)への
呼び出しは1箇所のみで、GUI側(`HarnessApp`)に別の署名ビルド経路は存在しない——迂回してこの機構を
素通りする経路は無い。

### 2. 分類の網羅性(8種類全てのテスト)

`Tests/HarnessAppTests/PhysicalDeviceInstallLaunchRetryTests.swift`で、`PhysicalDeviceBuildFailure`の
8ケース全てについて個別に`classify(_:)`の結果(`.retryable`/`.stopEarly`)を確認済み
(`provisioningFailed`・`destinationUnavailable`→`retryable`、残り6種→`stopEarly`)。

### 3. 生ログの捕捉範囲(分類と表示ログの分離)

`classify(buildResult.output)`は**切り詰めていない全出力**を見て判定し(`LocalPhysicalDeviceService
+Build.swift:28`)、ユーザー向けの`rawLog`だけを末尾1500文字に切り詰める(表示用)——分類精度を
ログの切り詰めで損なう作りにはなっていない。

### 4. `signingRepairer: nil`が意図的設計であること(既存の確認を再読、変更なし)

`XcodeSigningRepairer`は`AppKit`/Accessibility APIに依存するGUI専用の実装であり、
`HarnessKernelPilot`(`AppKit`非依存のCLI)からは構造的に呼べない——`SIGNING-BUILD-DIAGNOSTIC-
DESIGN-20261227.md`の既存の結論を再読し、変更の必要が無いことを確認した。

### 5. 単体テスト・回帰の再実行(今回の再診断で変更が無いことの確認)

```
$ swift test --filter PhysicalDeviceInstallLaunchRetryTests
✔ Test run with 8 tests in 1 suite passed

$ ./scripts/regression_gate.sh ...
branch: run（直前の状態がe7a0b9b時点の記録のままだったため）→ swift test 1097/1097 合格、
  check_architecture.sh 既知2件のまま → 状態を777dc34(現HEAD)で更新
（2回目の呼び出しでは branch: skip、差分ゼロの証拠つきで確認——回帰省略ゲートの実地動作も
  この診断作業の副次的な実証として記録する)
```

## 未確認のまま残る範囲(正直な記録、今回も閉じられない)

- **この経路(生ログ捕捉・分類・有界リトライ)が実際の本物の`provisioningFailed`に対して発火した
  実績は、`5bfb0e7`のコミット以来一度も無い。** realistic21の4件連続失敗は`5bfb0e7`より**前**に
  発生しており、`SIGNED-BUILD-ONLY-VERIFICATION-20261227.md`での実機検証は**署名ビルドが成功した
  ケース**だったため、この経路の失敗枝は今回も実証されていない。
- 生ログ中の実際のApple側エラー文言(`accountLimitLikely`が見る「maximum number of」「app id
  limit」等)が、本物のxcodebuild出力でどう書かれるかは、本セッションを通じて一度も直接確認できて
  いない——これは`accountLimitLikely`の関数コメント自体が明記している既知の限界であり、今回の
  再診断でも変わっていない。
- これらを閉じるには、本物の`provisioningFailed`(または週次上限相当の失敗)を実機で再現する必要が
  あるが、週次上限仮説が未確証のまま新規bundle ID/実機installを行うことは引き続き禁止されている
  ため、今回は実施しない。

## 既存指標との分離・回帰確認

結果は成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも
混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない。GUI未
コミット分にも触れていない。新規App ID・bundle ID・実機installは一切使用していない。合成課題の
追加測定は行っていない。
