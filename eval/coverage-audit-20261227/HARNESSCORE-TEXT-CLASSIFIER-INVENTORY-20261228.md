# Sources/HarnessCore横断棚卸し: 文字列一致ベースの分類・判定ロジック(2026-12-28(月)夜着手、06:13 JST再開分で確定)

監督指示への対応(提案承認)。`PhysicalDeviceBuildFailureClassifier`・`ValidationFailureClassifier`で
見つけた同型リスク(「ビルド/テストが成功しても失敗しても必ず出る無害な情報行」が「bare文字列
一致での環境要因判定」に誤って引っかかり、安全な修正や妥当な再試行が止まる)が、
`Sources/HarnessCore`配下の他の箇所にも無いかを横断的に棚卸しした。新規bundle ID/App ID作成・
実機install・GUI起動・新規合成測定は一切行っていない。

## 棚卸しの方法

1. `permitsCodeChanges`・`isEnvironmentOnly`・`case retryable`・`case stopEarly`・
   `ValidationFailureDomain`・`PhysicalDeviceBuildFailure`のいずれかを含むファイルを
   `Sources/`全体から検索(「安全な修正や再試行を止める・許す」という**実際の分岐**を持つ箇所の
   網羅的特定)。
2. 該当した各ファイルについて、**raw textを`.contains()`等で直接解析して分類結果を生成している
   箇所**(消費するだけの箇所は対象外)を特定。

## 該当した全ファイルとその役割

| ファイル | raw text分類を自前で行うか | 判断 |
|---|---|---|
| `PhysicalDeviceServiceError.swift`(`PhysicalDeviceBuildFailureClassifier`) | **する** | 前回・前々回ですでに点検・修正済み(`3953ab8`・`2017055`) |
| `PhysicalDeviceInstallLaunchRetry.swift`(`accountLimitLikely`) | **する**(診断専用、再試行判定自体には影響しない) | 2026-12-28朝に一次情報で裏取り・修正済み(`29b30dc`) |
| `ValidationFailureClassification.swift`(`ValidationFailureClassifier`) | **する** | 今回直前で点検・修正済み(`5a84031`) |
| `RunCoordinator.swift` | **しない** | `ValidationFailureClassifier`が返した`assessment.permitsCodeChanges`を**読むだけ**
  (131行目)。自前のraw text解析は無い。 |
| `WorkPlanReplanContext.swift` | **しない** | 同様に`assessment.permitsCodeChanges`を読むだけ(14行目)。 |
| `AppleAppLibraryError.swift` | **しない** | `.contains()`によるraw text解析自体が無い(grep確認済み)。 |
| `Sources/HarnessApp/`配下のViews(`ProjectValidationView.swift`等) | **しない** | `ValidationFailureDomain`の表示のみ(UI層、分類ロジック無し)。 |
| `Sources/HarnessCoreChecks/BuildFailureAnalysisChecks.swift` | **しない**(実コード全文読了で確定) | `BuildFailureAnalyzer.analyze`・`ValidationFailureClassifier.classify`を呼び出すだけの自己検証チェック(`run()`関数1つ、150行)。独自のraw text分類ロジックは無く、`.contains(` の使用箇所も全て「生成された出力に期待の文字列が含まれるか」というアサーション側であり、入力ログの分類ルールではない。 |

**raw textを自前で解析して「環境要因/失敗理由」を分類しているのは、上記3ファイルのみ**
(`PhysicalDeviceServiceError.swift`・`PhysicalDeviceInstallLaunchRetry.swift`・
`ValidationFailureClassification.swift`)——いずれも今回までの3回の点検(`3953ab8`・`2017055`・
`29b30dc`・`5a84031`)で**既に点検済み**であることを確認した。

## 検討したが対象外と判断した他の候補

- **`LocalAppleAppInstaller.swift`の`launchProblem(_:platform:)`**: `output.contains("explicitly
  trusted") || output.contains("invalid code signature")`で2択のユーザー向けメッセージを選ぶ。
  ただし呼び出し元(`launched.exitCode != 0`の場合のみ呼ばれる)がすでに失敗出力に限定しており、
  かつ両フレーズとも成功時の情報行には現れない表現(「信頼されていない」「署名が無効」は
  失敗以外に書かれる動機が無い)——**同型リスクの再現を試みたが、現実的な成功情報行との衝突
  例を構成できなかった**。また`permitsCodeChanges`等の修正許可には影響しない
  (単なる表示メッセージの選択)ため、仮に誤判定してもリスクの性質が異なる。
- **`ModelCommandFailureExplainer.swift`**: モデル取得・ランタイム接続の失敗メッセージを選ぶ
  3〜4択の分類器だが、`permitsCodeChanges`・`isEnvironmentOnly`等の**修正許可や再試行を
  左右する分岐には接続されていない**(純粋な表示文言の選択のみ)。指示の「安全な修正が止まる」
  という定義に該当しないため、今回の棚卸し対象外と判断した(影響範囲が異なるため優先度低)。
- **`RepeatedFailureHints.swift`**: iPhoneアプリ自体(翻訳・音声認識アプリ等)のランタイムログを
  解析するヒント生成器で、対象がXcodeビルド出力ではなくユーザーアプリの動作ログであり、
  「ビルド/テストが成功しても失敗しても必ず出る情報行」という前提が成立しない(そもそも
  アプリが起動しなければこのログ自体が出ない)。3回以上の繰り返しという条件も、単発の無害な
  情報行とは性質が異なる。対象外と判断。

## 結論: 新たな同型の修正対象は見つからなかった

今回の横断棚卸しの範囲では、`PhysicalDeviceBuildFailureClassifier`・`accountLimitLikely`・
`ValidationFailureClassifier`の3つ(いずれも既に点検・修正済み)以外に、「常に出る無害な情報行が
bare文字列一致で安全な修正・再試行の可否を誤らせる」という同型のraw text分類ロジックは
**見つからなかった**。これは「3回の点検で候補が尽きた」という意味であり、**将来的に新しい
分類器が追加された場合にこのリスクが再発しないことまでは保証しない**(単発の棚卸しであり、
継続的な保証ではない)。

## 回帰確認

本ラウンドはコード変更を行っていない(棚卸しと記録のみ——`BuildFailureAnalysisChecks.swift`の
実読了も、自前の分類ロジックが無いことの確認であり、修正は発生しなかった)。セッション上限の
ため前回は「実行に入ったところ」で止まっており未確認のままだった。2026-12-28 06:13 JST、
再開後に実際に再実行し、結果を確認した(先行して記載していた数値は仮置きであり、以下が実測値):

```
$ date
Mon Dec 28 06:13:30 JST 2026

$ swift test
Test run with 98 tests in 17 suites passed after 0.005 seconds.
Test run with 15 tests in 5 suites passed after 0.012 seconds.
Test run with 3 tests in 1 suite passed after 0.001 seconds.
Test run with 409 tests in 64 suites passed after 27.118 seconds.
Test run with 1118 tests in 256 suites passed after 61.719 seconds.
(全ターゲット合計、失敗(✘)0件。前回の5a84031時点と同数——新規テスト無し、コード変更無しのため
想定どおり。)

$ check_architecture.sh
Architecture: Sources/HarnessKernelPilot/PracticalTaskRunner+AgentLoop.swift is 548 lines (limit: 350).
Architecture: Sources/TaskOrchestrator/TaskOrchestrator.swift is 438 lines (limit: 350).
Architecture checks failed: 2 issue(s).
(既知2件のまま変更なし。)
```

## 既存指標との分離

成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計のいずれにも混ぜない。
`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない。Local Factory
本体は起動していない(ビルド・swift testのみ)。新規App ID・bundle ID・実機install・新規合成
測定(realistic29以降)は一切使用・開始していない。main反映は実行していない(ユーザー承認待ちの
まま)。単発の棚卸し結果を将来の保証として断定していない(上記「結論」節を参照)。
