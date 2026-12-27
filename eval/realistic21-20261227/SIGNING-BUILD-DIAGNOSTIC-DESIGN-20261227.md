# 署名/ビルド層の診断ギャップ解消: 設計・事前登録(2026-12-27(日))

監督指示【2】に基づく。実機・新規App IDは一切使わず、既存コードの改修のみで完結させる。

## 現状確定(コードを読んで確認、推測で書かない)

### 1. `signingRepairer: nil`は意図的設計か配線漏れか(確定)

`Sources/HarnessApp/XcodeSigningRepairer.swift`の`XcodeSigningRepairer`は、`AppKit`/
`ApplicationServices`(AX API)でXcodeのGUIウィンドウを直接操作する実装であり
(`AXIsProcessTrusted()`チェック、ウィンドウ・シートのラベル読み取り)、**GUIセッションと
Accessibility権限を前提とするHarnessApp(GUIアプリ)専用の機構**である。`HarnessKernelPilot`
(`Package.swift`で`AppKit`に依存しない、純粋なCLI実行ファイル)がこれを使う経路はアーキテクチャ上
存在しない——`PracticalTaskRunner.installOnDevice`が`LocalPhysicalDeviceService()`を全てデフォルト
引数(`signingRepairer: nil`)で構築しているのは、**配線漏れではなく、CLIからはGUI自動化を呼べない
という構造的な制約を正しく反映した意図的な設計**だと判断する(根拠: `XcodeSigningRepairer`が
`HarnessApp`ターゲットにのみ存在し、`HarnessKernelPilot`は`AppKit`を一切importしていないことを
`Package.swift`・`grep`で確認済み)。

### 2. 現行の署名ビルド失敗時の挙動

`LocalPhysicalDeviceService.run()`(`Sources/HarnessCore/LocalPhysicalDeviceService.swift:129-149`):
署名済みビルド(`signedBuildArguments`)を**1回だけ**実行し、失敗時は
`PhysicalDeviceBuildFailureClassifier.classify(buildResult.output)`で8種類
(`accountMissing`・`teamMissing`・`certificateMissing`・`provisioningFailed`・
`destinationUnavailable`・`deviceLocked`・`codeError`・`generic`)のいずれかに分類するが、
**`buildResult.output`(xcodebuildの生出力)自体は`PhysicalDeviceServiceError.buildFailed`に
含まれず、呼び出し後に破棄される**(install失敗で以前発見したのと同種の欠落)。

## 設計(今回実装するもの)

### A. 生ログの保存(既存の証拠保存の流儀に合わせる)

`installFailed`修正(`316251d`)・`launchFailed`の`enrichedDescription`(`ab8f074`)と同じ流儀
——**エラーの`reason`文字列に埋め込んでsummary.jsonへそのまま伝播させる**(新しいファイル保存先・
新しいプロトコルシグネチャ変更を避け、既存の確立済みパターンを踏襲する)。`PhysicalDeviceServiceError.
buildFailed`に`rawLog: String?`を追加する(既定値`nil`、使用箇所は1箇所のみ、影響範囲を確認済み)。
末尾1500文字を上限とし、明らかに秘匿情報を含みうる行(例: `"password"`という語を含む行)は伏せる
(xcodebuildの通常出力に認証情報が載ることは無いはずだが、念のための安全策として残す)。

### B. 汎用分類(既存の`PhysicalDeviceFailureClassifier`を拡張、新規の型は作らない)

`PhysicalDeviceFailureClassifier.classify(_:)`(`PhysicalDeviceInstallLaunchRetry.swift`)に
`.buildFailed`のケースを追加する:

- `.provisioningFailed`・`.destinationUnavailable` → `.retryable`(プロファイルの伝播遅延・端末との
  一時的な通信不調の可能性があり、同一ビルドの再試行で解消する余地がある、という判断)。
- `.accountMissing`・`.teamMissing`・`.certificateMissing`・`.deviceLocked`・`.codeError`・
  `.generic` → `.stopEarly`(いずれもXcode設定やコード自体の修正など、**人間の操作かコード修正が
  必要**で、同一コマンドの再試行では解決しない、と各ケースの既存`guidance`文言自体が示している)。

これは監督指示の3分類(「アカウント上限でリトライ無意味」「プロファイル無効で修復可能」
「その他不明」)のうち、**リトライ可否という制御フローの観点では2値(retryable/stopEarly)に
収束させる**——「アカウント上限」と「その他不明」はどちらも「リトライしない」という同じ制御を
取るため、分類器自体は2値のままで良く、両者の違いは次項Cの**診断ラベル**(ログに何が起きたかを
記録する目的)としてのみ表現する(推測に基づく特殊な新しい制御分岐は増やさない)。

### C. アカウント上限らしさの診断ラベル(制御フローには影響しない、記録目的のみ)

生ログに、一般に知られているApple側の上限関連の文言(例: "maximum number of"、"App ID"や
"quota"といった語の組み合わせ)が含まれるかを調べ、含まれていれば
「(アカウント側の上限の可能性: 該当文言を含む)」という注記を付ける。**本日取得できた実際の生ログは
存在しない**(今回の事前登録時点では、過去の失敗時に生ログを保存していなかったため)ため、
この文言一致は**今回は一度も実際のテキストで確認されたことがない、将来の検出のための土台**であり、
一致しない場合は単に注記が付かないだけで、`.stopEarly`/`.retryable`の判定(上記B)には一切影響しない
(=「不明として生ログ付きで止める」という既定動作を壊さない)。

### D. 有界リトライの配線(新しい型を作らず、既存の`PhysicalDeviceInstallLaunchRetrier`を再利用)

署名済みビルドの呼び出し(`LocalPhysicalDeviceService.swift:129-149`)を、install+launchと同じ
`installLaunchRetrier.run(attempt:reDetectReachable:)`で包む。GUI修復(`signingPreparer.prepare()`
内の`repairSigning`呼び出し)自体は**今までどおり1回のみ**(`SigningRepair.swift`の既存コメント
「There is never a second repair in one install」は維持、変更しない)——有界リトライの対象は、
修復後に行う**プレーンなビルドコマンドの実行**のみであり、GUI自動化の再試行ではない。

### 検証方法(実機・新規App ID不使用)

- 単体テスト(`Tests/HarnessAppTests/`、フェイクのみ): (1)分類——`provisioningFailed`/
  `destinationUnavailable`は`.retryable`、それ以外は`.stopEarly`であることを確認。(2)有界性——
  署名ビルド失敗を模したフェイクで、上限回数で必ず終わることを確認(新しいテストではなく、
  既存の`PhysicalDeviceInstallLaunchRetrier`の有界性は既に`PhysicalDeviceInstallLaunchRetryTests.swift`
  で確認済みのため、`.buildFailed`を分類器に渡すケースを追加するだけで十分)。(3)アカウント上限系
  即停止——`.accountMissing`等、既存の「人間の操作が必要」なケースがリトライされず1回で停止する
  ことを確認(分類が`.stopEarly`であることの確認と同じテストで兼ねる)。
- 回帰確認: `swift test`全体・`check_architecture.sh`(既知2件のまま)。

### 既存指標との分離

結果は成功率113/150・realistic16〜21・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも
混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れない。実機・新規App ID
を使った検証は、本指示で禁止されている間は行わない。
