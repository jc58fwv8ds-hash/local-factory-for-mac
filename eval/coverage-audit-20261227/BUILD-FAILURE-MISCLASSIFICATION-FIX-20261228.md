# 既存記録の洗い直しで見つけた誤分類の修正: 実コンパイルエラーがprovisioningFailedに誤判定される経路(2026-12-28(月)夜)

監督指示への対応。既存の記録・ログ・コードのみを使用(新規bundle ID/App ID作成・実機install・
GUI起動は一切行っていない)。再現証拠→汎用経路での最小修正→行動テスト→関連テスト・全テストの順で
進めた。

## 選定理由: まだ行動テストで塞がれていなかった経路

`Sources/HarnessCore/PhysicalDeviceServiceError.swift`の
`PhysicalDeviceBuildFailureClassifier.classify(_ output: String)`(生のxcodebuildログ→失敗理由
enumへの変換)は、既存テストが2ケースのみ(`xcode27MissingAccountIsRecognised`で
`.accountMissing`・`.codeError`を1行ずつ)しか直接検証しておらず、`.teamMissing`・
`.certificateMissing`・`.deviceLocked`・`.destinationUnavailable`・`.provisioningFailed`は
この関数レベルでは一度も直接テストされていなかった(`d218104`の「8/8テスト済み」は、別の関数
`PhysicalDeviceFailureClassifier.classify(_:PhysicalDeviceServiceError)`——すでに確定した
enumケースを渡す再試行判定——を指しており、生ログからの分類ロジック自体の優先順位は未検証
だった)。

関数の実装は上から順に文字列一致で判定する**優先順位依存**の設計であり、複数のフレーズが
同じログに共存した場合にどちらが勝つかは、実際のxcodebuildログの構造を踏まえないと分からない
——これが「まだ行動テストで塞げていない誤分類の経路」の候補として最も具体的だった。

## 再現証拠

実際のxcodebuildログの典型的な構造(署名解決の情報行が先に出力され、その後にコンパイルへ進む)を
踏まえた、現実的なログ文字列で再現した:

```swift
let realisticLog = """
Build settings from command line:
    DEVELOPMENT_TEAM = ABCDE12345

CheckProvisioningProfile /path/to/App.app
    Selected provisioning profile: "iOS Team Provisioning Profile: local.harness.sample" (expires 2027-01-01)
    Signing identity: "Apple Development: Taro Yamada (ABCDE12345)"
Automatic signing is enabled; provisioning profile resolution completed successfully.

CompileSwift normal arm64 /path/to/App/ContentView.swift
/path/to/App/ContentView.swift:42:13: error: cannot find 'undefinedSymbol' in scope
        let x = undefinedSymbol
                ^~~~~~~~~~~~~~~

** BUILD FAILED **
"""
```

修正前のコードに対してこのログで`classify(realisticLog)`を実行した結果(修正前、実際に失敗する
ことを確認済み):

```
PROBE classified as: provisioningFailed
✘ Expectation failed: reason == .codeError → false (reason → .provisioningFailed)
```

**実際にコンパイルエラー(`: error:` + `.swift:`)があるにもかかわらず、ログの前半にある
署名解決の情報行(`provisioning profile`という語を含む、成功した処理の説明文)に反応して
`.provisioningFailed`と誤判定される**ことを確認した。

## この誤分類の実害(偽成功/誤分類としての具体的な影響)

1. **再試行判定への影響**: `PhysicalDeviceFailureClassifier.classify(.buildFailed(.provisioningFailed))`
   は`.retryable`、`.buildFailed(.codeError)`は`.stopEarly`
   (`PhysicalDeviceInstallLaunchRetry.swift`)。誤判定されると、**再試行では絶対に直らない
   コンパイルエラーに対して再試行の予算(最大3回、バックオフ付き)を浪費**する。
2. **ユーザーへの案内文への影響**: `PhysicalDeviceBuildFailure.guidance`——正しくは
   `.codeError`の案内「コードにエラーがあり、iPhone 向けにビルドできませんでした。チャットに
   「直して」と書けば、Local Factory が直します。」が出るべきところ、誤って
   `.provisioningFailed`の案内「Automatic SigningとBundle Identifierを確認してから、もう一度
   実行してください。」が出てしまう——**ユーザーを誤った対処(署名設定の確認)へ誘導する**。

これは、同じコードベースで過去に繰り返し確認してきた「安全側のフォールバック」パターン(失敗を
`nil`/`false`として扱い呼び出し側が判断する)とは異なり、**判定自体が実際に間違った値を返す**
という、より直接的な誤分類である。

## 修正: 汎用経路での最小修正(優先順位の入れ替えのみ)

個別のログパターンを特別扱いする分岐を足すのではなく、**コンパイルエラーの判定を関数の先頭に
移動した**(他の判定より後ろに置かれていたものを、最初のチェックにしただけ)。根拠: 実際の
xcodebuildの実行順序では、署名・アカウント・destinationの解決が**先に**完了して初めて
コンパイルに進む——つまり本物のコンパイルエラー診断行(`: error:` + ファイル拡張子)が出ている
ログには、本物のaccount/team/certificate/destination失敗が**同時に存在することはあり得ない**
(それらの失敗はコンパイルが始まる前にビルドを止めるため)。一方、コンパイルより前の署名解決の
情報行が「provisioning profile」等の語を無害に含むことは現実によくある。この非対称性から、
「コンパイルエラーの診断行が見つかったら、他の判定より優先する」という並べ替えが唯一の変更で
十分である、と判断した。

## 行動テスト(新規2件、`Tests/HarnessAppTests/PhysicalDeviceParserTests.swift`)

- `aRealCompileErrorLogIsNotMisclassifiedAsProvisioningFailedByItsOwnSigningBoilerplate`:
  上記の再現ログで`.codeError`になることを固定(修正前は失敗、修正後は合格することを確認済み)。
- `aGenuineProvisioningFailureWithNoCompileErrorStillClassifiesCorrectly`: コンパイル診断行が
  一切無い本物のprovisioningFailedログが、並べ替え後も正しく`.provisioningFailed`のままである
  ことを固定(優先順位変更による既存ケースの破壊が無いことの回帰ガード)。

## 回帰確認

```
$ swift test --filter PhysicalDeviceParserTests
Test run with 5 tests in 1 suite passed. (既存3 + 新規2、修正前の`xcode27MissingAccountIsRecognised`
も引き続き合格——account/team/certificate等の判定順位は変更していないため無傷)

$ swift test --filter PhysicalDeviceInstallLaunchRetryTests
Test run with 13 tests in 1 suite passed. (無変更、再試行判定ロジック自体は触れていない)

$ swift test (全件)
1回目: Test run with 1113 tests in 256 suites failed with 2 issues
  (ChatChangeTests.aChosenAlternativeIsRememberedAndSentWithTheNextInstruction、
  本修正と無関係なファイル・機能——単独実行で合格することを確認し、既知のflaky挙動と判断)
2回目(単独再実行で合格確認後、全件を再実行): Test run with 1113 tests in 256 suites passed.
  (1111 + 新規2、失敗0件)

$ check_architecture.sh
既知2件のまま変更なし。
```

**flakyと判断した根拠**: `ChatChangeTests`は本修正のファイル(`PhysicalDeviceServiceError.swift`・
`PhysicalDeviceParserTests.swift`)と依存関係が無く、`--filter ChatChangeTests`で単独実行すると
13/13合格した。全件実行を直後にもう一度行うと0失敗で通ったため、並列実行時の既知の不安定性
(単発観測として記録、断定しない)と判断し、本修正による新しい回帰ではないと結論した。

## 未確証のまま残る範囲(正直な記録)

- 実際にこのプロジェクトのビルドで、コンパイルエラーと署名解決の情報行が同じログに共存する
  ケースが本当に発生したことがあるかどうかは、生ログの捕捉が5bfb0e7以降にしか無いため、
  今回も実測では確認できていない(今回のログは現実的な構造を模した合成テキストであり、この
  プロジェクトが実際に捕捉した生ログではない)。
- `.teamMissing`・`.certificateMissing`・`.deviceLocked`・`.destinationUnavailable`の各判定
  同士の優先順位(例: 両方のフレーズが同じログに共存する場合)は、今回の修正範囲(コンパイル
  エラー判定の先頭移動)の対象外であり、個別に再現・検証していない——これらの間で同様の問題が
  無いとは断定しない。

## 既存指標との分離

成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計のいずれにも混ぜない。
`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない。Local Factory
本体は起動していない(ビルド・swift testのみ)。新規App ID・bundle ID・実機install・新規合成
測定(realistic29以降)は一切使用・開始していない。単発観測で断定していない(上記flaky判断・
他の優先順位ペアの未検証範囲を参照)。
