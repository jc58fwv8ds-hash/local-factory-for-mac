# ValidationFailureClassifier: 同観点での系統的点検(2026-12-28(月)夜)

監督指示への対応(前回提案の承認)。既存記録・コードのみを使用(新規bundle ID/App ID作成・
実機install・GUI起動・新規合成測定は一切行っていない)。
`PhysicalDeviceBuildFailureClassifier`で見つけた観点(「常にどのビルド/テストでも出る無害な
情報行」が「bare文字列一致での失敗判定」に紛れ込み、優先順位・分類を誤らせないか)を、
`Sources/HarnessCore/ValidationFailureClassification.swift`の`ValidationFailureClassifier`に
対して系統的に点検した。

## このクラシファイアの構造(他と異なる点)

`PhysicalDeviceBuildFailureClassifier`は「上から順に勝った1つを返す」優先順位チェーンだったが、
`ValidationFailureClassifier.detectedEnvironmentDomains`は**複数のマーカー群を独立に判定し、
該当した全てを`Set`に集める**方式——2つ以上該当、または環境マーカー+実装/テスト証跡が同時に
あれば`.mixed`になる。したがって、ここでの誤分類のリスクは「誤った理由で上書きされる」のでは
なく、**「本当は環境要因が無いのに、無害な情報行のせいで環境マーカーが誤って点灯し、本来
`.implementation`/`.testBehavior`であるべきものが`.mixed`(`permitsCodeChanges == false`)に
変わってしまう」**という形で現れる。

## 誤分類を再現できた: 2件(修正済み)

### 1. `signingMarkers`の`"provisioning profile"`(bare)が、純粋な実装エラーを`.mixed`に変える

**再現(修正前)**:
```swift
classify(
    kind: .build,
    output: """
    Selected provisioning profile: "iOS Team Provisioning Profile: local.harness.sample" (expires 2027-01-01)
    Sources/App.swift:12:4: error: cannot find 'value' in scope
    """,
    analysis: sourceAnalysis()  // 実際のコンパイル診断あり
)
```
修正前の結果: `domain=mixed permitsCodeChanges=false`(誤り、正しくは`domain=implementation
permitsCodeChanges=true`)。

**実害**: 実際には署名の問題は一切無く(「Selected provisioning profile: ...」は**成功した**
署名解決の情報行)、本当にコードを直せば解決する実装エラーであるにもかかわらず、
`.mixed`判定により`permitsCodeChanges`が`false`になり、**モデルによる安全なコード修正が
許可されなくなる**——`PhysicalDeviceBuildFailureClassifier`の修正と同じ根本原因
(「どのビルドでも必ず先に出る無害な情報行」と「bare文字列一致」の衝突)。

### 2. `simulatorMarkers`の`"coresimulator"`(bare)が、純粋なテスト失敗を`.mixed`に変える

**再現(修正前)**:
```swift
classify(
    kind: .xcodeTest,
    output: """
    2026-12-28 03:40:00.000 xcodebuild[1234:5678] [MT] IDETestOperationsObserverDebug: 18.123 elapsed -- Testing started completed.
    CoreSimulatorService: booted iPhone 17 Simulator (iOS 27.0)
    Test Case '-[AppTests.FeatureTests testAddsTwoItems]' failed (0.012 seconds).
    XCTAssertEqual failed: ("1") is not equal to ("2")
    ** TEST FAILED **
    """
)
```
修正前の結果: `domain=mixed permitsCodeChanges=false`(誤り、正しくは`domain=testBehavior
permitsCodeChanges=true`)。

**実害**: `CoreSimulatorService: booted ...`という行は、Simulatorを使うテスト実行であれば
**成功・失敗を問わず、ほぼ必ず出力される**ルーチンのサービスログであり、Simulator自体に問題が
あることを一切示さない。本当は単なるアサーション不一致(典型的な修正可能なテスト不具合)で
あるにもかかわらず、`.mixed`扱いにより修正が許可されなくなる。

## 修正: 汎用の仕組みで対応(個別フレーズの継ぎ足しではない)

- **`"provisioning profile"`**: `signingMarkers`の固定配列から外し、新設した共通ヘルパー
  `sameLineContainsBoth(_:_:_:)`(「同じ行に両方の語があるか」、行単位のチェック——
  `PhysicalDeviceBuildFailureClassifier`で使った原理と同じだが、型が別のため、この
  クラシファイア用に同じ原理で個別に実装——不必要な型間結合を避けた)で、`"provisioning
  profile"`と`"error:"`が**同じ行に共存する場合のみ**signingドメインとして扱うようにした。
  他の`signingMarkers`(`"requires a development team"`・`"no signing certificate"`・
  `"code signing is required"`・`"failed to register bundle identifier"`)はいずれも
  それ自体が明確な失敗表現であり、情報行との衝突リスクが無いため変更していない。
- **`"coresimulator"`**: 単なるサービス名であり、そもそも失敗を示す語として不適切だったため、
  `simulatorMarkers`から**削除**した(同じ行条件への置き換えではなく削除——既存テスト・
  コードのどこにも、この語が実際の失敗判定に必要だった形跡は無いことを確認した上での判断)。
  実在する失敗語(`"unable to find a destination"`・`"no available devices"`・
  `"simulator is not available"`等)はそのまま維持。

## 誤分類を再現できなかった/再現する必要が無かった範囲(証拠・理由を記録)

- `toolchainMarkers`: いずれも具体的な失敗フレーズ(`"invalid active developer path"`・
  `"xcode license"`等)。`"command line tools"`は成功時の情報(バージョン表示等)に現れうる
  懸念を検討したが、既存テスト・コードに依存箇所が無く、かつ単体では`"command line tools"`
  という語だけでは失敗を主張していない(例えば「Command Line Toolsのバージョン: 16.0」という
  情報行)——ただし、この語が実際にApple側の失敗メッセージ本文にも使われる
  (`xcode-select --install`を促す文脈等)ため、`"xcode-select"`等の他のより具体的な語と
  組み合わさって誤判定した実例は今回の再現では見つからなかった。単独では確証を得られなかった
  ため、**変更していない**(推測で変更しない方針)。
- `dependencyMarkers`・`resourceMarkers`・`sandboxMarkers`: いずれも具体的な失敗フレーズ
  (`"failed to clone repository"`・`"no space left on device"`等)で、成功時の情報行として
  自然に現れる言い回しではない——今回の再現では衝突例を構成できなかった。
- `testMarkers`: `ValidationFailureClassifier`自身の`hasTestBehavior`判定は`hasFailedTestKind`
  (実際に失敗したcheckの種別が`.test`/`.xcodeTest`であること)と組み合わせ済みであり、
  無条件の`.contains`ではあるが、**すでに「実際に失敗したcheck」という文脈に限定**されている
  ため、`PhysicalDeviceBuildFailureClassifier`/今回の2件と同種の「成功時にも出る情報行」問題は
  構造上起きにくい(該当するcheck自体が失敗していなければ`hasFailedTestKind`がfalseになる)。

## 行動テスト(新規2件、`Tests/HarnessAppTests/ValidationFailureClassificationTests.swift`)

- `anInnocuousProvisioningProfileInfoLineDoesNotTurnAPureImplementationFailureIntoMixed`:
  上記1.の再現ケースが修正後`.implementation`・`permitsCodeChanges == true`になることを固定
  (修正前は`.mixed`で失敗することを確認済み)。
- `coreSimulatorServiceBoilerplateDoesNotTurnAPureTestBehaviorFailureIntoMixed`: 上記2.の
  再現ケースが修正後`.testBehavior`・`permitsCodeChanges == true`になることを固定(修正前は
  `.mixed`で失敗することを確認済み)。

既存12件のテスト(`sourceAndEnvironmentEvidenceBecomeMixedAndBlockRepair`——**本物の**環境要因
(`"no space left on device"`)と実装エラーが共存する場合は引き続き`.mixed`であるべき、という
意図的なケースを含む)は全て無傷で合格することを確認した(修正は「成功を装う情報行」と
「本物の失敗語」を区別するだけで、本物の複合要因の検出は変更していない)。

## 回帰確認

```
$ swift test --filter ValidationFailureClassificationTests
Test run with 14 tests in 1 suite passed. (既存12 + 新規2)

$ swift test --filter PackageTroubleTests
Test run with 8 tests in 1 suite passed. (この分類器を間接的に使う既存テスト、無傷)

$ swift test (全件)
Test run with 1118 tests in 256 suites passed. (1116 + 新規2、失敗0件)

$ check_architecture.sh
既知2件のまま変更なし。
```

## 未確証のまま残る範囲(正直な記録)

- `toolchainMarkers`の`"command line tools"`は懸念として検討したが、確証を得られず変更して
  いない(上記参照)。将来、実際の衝突例が見つかれば同じ原理(同じ行チェック)で対応できる。
- 今回の2件の再現ログも、このプロジェクトが実際に捕捉した生ログではなく、現実的な構造を
  模した合成テキストである(`ProjectValidationCheck.output`の実例が本セッションから直接
  読み出せる形では保存されていないため)。
- `ValidationFailureClassifier`以外の分類器(`accountLimitLikely`・
  `PhysicalDeviceBuildFailureClassifier`)は前回・前々回ですでに点検済み。他に同様のbare
  文字列一致を使う分類器が無いかの全体的な棚卸しは、今回の範囲外(次候補として提案可能)。

## 既存指標との分離

成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計のいずれにも混ぜない。
`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない。Local Factory
本体は起動していない(ビルド・swift testのみ)。新規App ID・bundle ID・実機install・新規合成
測定(realistic29以降)は一切使用・開始していない。main反映は実行していない
(ユーザー承認待ちのまま)。単発観測・推測のみでは断定していない(上記「確証を得られなかった
範囲」を参照)。
