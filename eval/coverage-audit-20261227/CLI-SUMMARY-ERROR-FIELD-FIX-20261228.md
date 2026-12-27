# CLI summary.json の "error" フィールドをerrorDescriptionベースに揃える(2026-12-28(月))

監督指示への対応。新規bundle ID/App ID作成・実機installは一切行っていない。

## 問題

`--practical-install`/`--practical-new-app`の`summary.json`の`"error"`フィールドは
`String(describing: error)`で書かれていた。`PhysicalDeviceServiceError`は`LocalizedError`に
準拠しているため、`String(describing:)`はSwiftの既定reflection表現(例:
`buildFailed(HarnessCore.PhysicalDeviceBuildFailure.provisioningFailed, rawLog:
Optional("[事前診断] ... / xcodebuild出力"))`)になり、GUIの`errorDescription`ベースの読みやすい
文言(`eval/coverage-audit-20261227/PREFLIGHT-NOTE-DISPLAY-PATH-20261228.md`で確認済み)とは異なる
形式だった。preflight noteの文字列自体はこの形式でも失われてはいなかったが、`Optional(...)`の
入れ子や生のcase名に埋もれて読みにくかった。

## 着手前の書き手・読み手の洗い出し(根拠)

### 書き手(`summary["error"]`に書き込む箇所、全件)

`grep -rn 'summary\["error"\]' Sources/`で3箇所を特定:

| 箇所 | 扱うエラーの実態 | 今回の対応 |
|---|---|---|
| `PracticalTaskRunner.swift:197`(`runNewApp`のcatch) | `AgentLoop.run()`または`installOnDevice`由来。`PhysicalDeviceServiceError`(LocalizedError)が現実にここに来うる。 | **修正対象** |
| `PracticalTaskRunner.swift:216`(`runInstall`のcatch) | `installOnDevice`由来、`PhysicalDeviceServiceError`が直接ここに来る(実機installの唯一の入口)。 | **修正対象** |
| `PracticalTaskRunner+RepoTask.swift:187`(`runRepoTask`のcatch) | `AgentLoop.run()`・holdout検証由来。repo-taskは実機installを一切行わないため`PhysicalDeviceServiceError`が来ることは構造上ない。 | **対象外**(無関係なエラー型のまま、無理に変更しない) |

(`PracticalTaskRunner+RepoTask.swift:128`の`summary["clarify"]["error"]`も別キーで無関係、対象外。)

### 読み手(この"error"フィールドを機械的にパースする箇所、全件)

- `Sources/`: `HarnessKernelPilot+Subcommands.swift`は`runNewApp`/`runInstall`を呼ぶだけで、戻り値や
  summary.jsonの中身を読み返さない(`grep`で確認、パース箇所無し)。
- `Tests/`: `grep -rln "runInstall|runNewApp|installOnDevice|practical-install|practical-new-app"
  Tests/`は**0件**——この2つのCLIエントリポイントを呼ぶSwiftテストは1件も存在しない(実機が要るため、
  既存の監査でも繰り返し確認済みの既知の制約)。
- `eval/`配下の`run_task_clean_env.sh`群は`HarnessKernelPilot`を`exec`するだけで、summary.jsonを
  読み返すロジックは無い(`grep -n "error\|jq\|python\|json"`で0件)。`RESULTS.md`等は**人間が手で
  summary.jsonを読んで記録**しており(既存の監査記録と同じ前提)、機械パーサーではない。
- `scripts/`配下(`package_release.sh`を除く全件)にも`"error"`や`summary.json`への言及は無い。
- `Tests/HarnessExecutionTests/ValidationArtifactTests.swift`の`summary.json`は**別物**
  (`ProjectValidationArtifact`用、`--practical-install`等とは無関係なファイル)。

**結論: このフィールドを機械可読として依存している読み手は見つからなかった。** よって指示どおり、
別フィールドを追加する迂回策ではなく、**`"error"`フィールド自体をerrorDescriptionベースに直接
揃える**方を採用した。

## 修正内容(汎用fix、個別分岐の継ぎ足しではない)

`PracticalTaskRunner.swift`に`errorSummaryText(_ error: Error) -> String`を追加:

```swift
static func errorSummaryText(_ error: Error) -> String {
    (error as? LocalizedError)?.errorDescription ?? String(describing: error)
}
```

`LocalizedError`に準拠するエラー(`PhysicalDeviceServiceError`等)は`errorDescription`(GUIと同じ
文言、preflight note込み)を使い、準拠しないエラー(例: `PracticalTaskRunner.Failure`は
`CustomStringConvertible`のみで`LocalizedError`ではない)は既存どおり`String(describing:)`に
フォールバックする——`.localizedDescription`に一律切り替えていたら、`CustomStringConvertible`の
`Failure`の読みやすい`"device: 接続中のiPhoneが見つからない"`が、FoundationのNSError橋渡しによる
汎用的な("The operation couldn't be completed...")文言に**劣化**していたはずで、これを避けた
(個別の型ごとに分岐するのではなく、「LocalizedErrorがあれば使う、無ければ今までどおり」という
1つの一般規則)。

`PracticalTaskRunner.swift:197,216`の2箇所を`Self.errorSummaryText(error)`に置き換えた。
`PracticalTaskRunner+RepoTask.swift:187`は対象外のまま変更していない(上記の書き手表のとおり)。

## 新規テスト

`Tests/HarnessKernelPilotTests/`(新規テストターゲット、`Package.swift`に追加——
`HarnessKernelPilot`は従来テスト対象の無い実行ファイルターゲットだったため、`@testable import`
できるテストターゲットを新設した。これは表示修正のための最小限のテストインフラであり、UIの
大改造ではない):

`PracticalTaskRunnerErrorSummaryTests.swift`(3件):
- `prefersLocalizedErrorDescriptionWhenAvailable`: `PhysicalDeviceServiceError.buildFailed`に
  preflight note込みの`rawLog`を渡し、`errorSummaryText`の結果が`errorDescription`と一致し、
  `"Optional("`という生のreflection表現を含まないことを確認。
- `fallsBackToCustomStringConvertibleWhenNotALocalizedError`: `PracticalTaskRunner.Failure`
  (非LocalizedError)で、既存の`"device: ..."`形式が壊れていないことを確認(劣化防止の回帰テスト)。
- `fallsBackToPlainDescribingForAnErrorWithNeitherConformance`: どちらにも準拠しない裸の`Error`で、
  従来の`String(describing:)`のまま変わらないことを確認。

## 回帰確認

```
$ swift test
全テストターゲット合格、失敗(✘)0件。HarnessAppTests: 1109/1109(変化なし)。
新設HarnessKernelPilotTests: 3/3(新規)。

$ check_architecture.sh
既知2件のまま変更なし(PracticalTaskRunner+AgentLoop.swift, TaskOrchestrator.swift)。
```

## 既存指標との分離

結果は成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計のいずれにも混ぜない。
`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない。Local Factory本体は
起動していない(ビルド・swift testのみ)。新規App ID・bundle ID・実機installは一切使用していない。
