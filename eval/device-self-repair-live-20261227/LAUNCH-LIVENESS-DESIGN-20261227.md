# launch成功判定の偽成功経路を塞ぐ: 設計・事前登録(2026-12-27)

監督指示に基づく。`692407e`で発見した課題: `LocalPhysicalDeviceService.run()`のlaunch判定が
`devicectl device process launch`の**終了コードのみ**を見ており、起動後にプロセスが実際に存続するかを
確認していない。実機実証(`exit(0)`版・`fatalError`版)で、起動直後に終了するアプリでも
devicectlの`launch`コマンド自体は終了コード0(成功)を返すことを2回確認済み、かつユーザー自身の
目視確認(「Bは開くとすぐ落ちました」)で裏取り済み。これは`PracticalTaskRunner`が
`"installed-and-launched"`(偽成功)を報告しうる実在の経路であり、特殊ケース分岐を足さず汎用に塞ぐ。

## 現行コードの該当箇所(読んで確定)

`Sources/HarnessCore/LocalPhysicalDeviceService.swift`(`run()`内、install+launchのattemptクロージャ、
`ab8f074`で導入した`installLaunchRetrier.run(attempt:reDetectReachable:)`の`attempt`クロージャ):

```swift
let launchResult = try await run(arguments: ["devicectl","device","process","launch", ...])
guard launchResult.exitCode == 0 else {
    // reason推定(10004/locked等)... return .launchFailed(reason)
}
return nil // 成功
```

`launchResult.exitCode == 0`の時点で即座に`nil`(成功)を返しており、起動後のプロセス存続は
一切確認していない。

## 設計(今回実装するもの)

### 1. `LaunchLivenessChecker`(新規、`Sources/HarnessCore/LaunchLivenessCheck.swift`)

汎用的な、有界時間でのプロセス存続確認。フェイクの`isRunning`クロージャで単体テスト可能にする
(`PhysicalDeviceInstallLaunchRetrier`と同じ設計方針)。

```swift
public struct LaunchLivenessChecker: Sendable {
    public let sampleCount: Int       // 既定3
    public let sampleInterval: Duration  // 既定1秒
    public func staysAlive(isRunning: @Sendable () async -> Bool) async -> Bool {
        // sampleInterval待ってからisRunning()を呼ぶ、をsampleCount回。
        // 1回でも「いない」と判定したら即座にfalse(偽成功を報告しない)。
        // 全sampleCount回「いる」と判定して初めてtrue。
    }
}
```

- 有界(`sampleCount`回で必ず終わる、無限ループ不可能)。
- 1回でも不在ならその場で打ち切り(無駄に待たない)。
- 「一瞬見えてから消えた」場合もfalse(起動直後終了を正しく検出する——1回だけ見えて成功と
  誤判定しない)。

### 2. `LocalPhysicalDeviceService.run()`への配線

launchコマンドが終了コード0を返した**後に**、`LaunchLivenessChecker`で実際のプロセス存続を確認する。
`isRunning`クロージャは実際に`devicectl device info processes --device <id>`を実行し、出力に
`"\(productName).app/\(productName)"`という、どのアプリにも通用する汎用パターン(bundle固有の
特殊ケースではなく、productNameという既に持っている情報だけを使う)が含まれるかで判定する。

存続確認が失敗した場合、**成功(`nil`)を返さず**、`.launchFailed("起動してすぐに終了しました（起動後の
生存確認で検出）")`を返す。この文字列には既存の分類器(`PhysicalDeviceFailureClassifier`)が
`.stopEarly`と判定する既存パターン`"起動してすぐに終了"`をそのまま含めてあるため、**分類器自体には
一切手を加えず**、新しい検出経路が既存の有界リトライ・履歴記録・早期打ち切りの仕組みにそのまま
接続される(監督指示の「自己修復または失敗報告へ正しく接続する」をこの再利用で満たす)。

### 3. ファイル構成・行数制約

新規ファイル`Sources/HarnessCore/LaunchLivenessCheck.swift`に切り出す(`LocalPhysicalDeviceService.swift`
は現在319行、上限350行に近いため、ここに直接追記すると超過するリスクがある)。配線部分のみ
`LocalPhysicalDeviceService.swift`に数行追加する。実装後`check_architecture.sh`で既知2件のまま
であることを確認する。

## 3ケース(事前登録、実行後に基準を変えない)

realistic20の`eval/device-self-repair-live-20261227/`の作法を踏襲。使い捨てbundle ID、既存アプリ・
ユーザーの実データには一切触れない。

### ケースa: 正常系

通常どおり起動して存続するアプリ(前回のSelfRepairA相当)。**成功の判定基準**:
`device.status=="installed-and-launched"`であり、かつ実行後に`devicectl device info processes`で
プロセスが実際に存在することを独立確認する(自己申告だけで判定しない、前回と同じ基準)。

### ケースb: 起動直後終了系

前回実証した`exit(0)`アプリ(起動直後に終了する、実機で2回・ユーザー目視でも確認済みの実在する
挙動)を使い捨てbundle IDで再度作成・実行する。**成功の判定基準**: 新しいliveness確認により、
`summary.json`の`"error"`に`launchFailed`(「起動してすぐに終了しました」を含む理由文字列)が
記録され、`device`フィールドが設定されない(=成功と誤報告されない)こと。有界時間で終わること
(無限ループにならない)ことも確認する。

### ケースc: 到達不能系

前回(692407e)で実証済みのため、今回新規に実機で再試行はしない(同じ機構・同じretrierを使い、
今回の変更はlaunch成功判定部分のみでケースcの経路には影響しないため)。前回の実証結果を
そのまま参照し、「今回未実施」と正直に記録する。

## 除外条件

- 実機のシミュレータ・既存アプリ(`Personal Memory`)・ユーザーの実データには一切触れない。
- Eden・既存プロジェクトの本物には触れない。
- ロック状態を誘発する、接続を切る等、実機の状態を人為的に壊す操作は一切行わない。

## 後片付け

- 使い捨てアプリ(ケースa・b)は実行後`xcrun devicectl device uninstall app`で削除し、
  `devicectl device info apps`で削除を確認する。
- `/tmp`配下の作業物は証拠を転記した後に削除し、削除を確認する。

## 判定基準(再掲、実行後に変えない)

- ケースa: 自己申告+devicectl独立確認の両方で「起動して存続している」ことを確認できれば成功。
- ケースb: liveness確認により`launchFailed`が正しく報告され、偽成功(`"installed-and-launched"`の
  誤報告)が発生しないことを確認できれば成功。有界時間で終わらない、または偽成功を報告した場合は
  失敗として正直に記録する。

## 既存指標との分離

結果は成功率113/150・realistic16〜20・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも
混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れない。
