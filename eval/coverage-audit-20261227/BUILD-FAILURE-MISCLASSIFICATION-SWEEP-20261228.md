# PhysicalDeviceBuildFailureClassifier: 残り理由間の優先順位競合の系統的再現調査(2026-12-28(月)夜)

監督指示への対応。既存記録・コード・現実的なxcodebuildログ構造のみを使用(新規bundle ID/App ID
作成・実機install・GUI起動は一切行っていない)。前回の修正(`3953ab8`、コンパイルエラーが
provisioningFailedに誤判定される経路)の続きとして、残り6理由
(accountMissing/teamMissing/certificateMissing/deviceLocked/destinationUnavailable/
provisioningFailed)間の組み合わせを系統的に点検した。

## 調査方法

各チェックの固定フレーズが、**他の理由の本物の失敗ログに無害な情報行として紛れ込みうるか**を、
1ペアずつ現実的なログ構造で再現を試みた(新規実行・実機は使わない、合成ログのみ)。

## 誤分類を再現できた: 2件(修正済み)

### 1. `certificateMissing`の`signing certificate "`フレーズが、本物の`destinationUnavailable`を誤って上書き

**再現ログ**(修正前):
```
Signing certificate "Apple Development: Taro Yamada (ABCDE12345)" selected automatically.
** CHECK DEPENDENCIES SUCCEEDED **
error: Unable to install "App.app" on device -- destination is unavailable.
** BUILD FAILED **
```
修正前の結果: `certificateMissing`(誤り、正しくは`destinationUnavailable`)。

**実害**: `destinationUnavailable`は`retryable`(再接続で直る可能性がある一過性候補として
再試行)、`certificateMissing`は`stopEarly`(証明書作成が必要、再試行では直らない)。**本当は
再試行で直るかもしれない失敗を、再試行せずに打ち切ってしまう**——証明書は実際には正しく選択
できていた(情報行はまさにそれを示している)にもかかわらず。

### 2. `provisioningFailed`の`provisioning profile`フレーズが、無関係なリンカエラーを誤分類

**再現ログ**(修正前):
```
Build settings from command line:
    DEVELOPMENT_TEAM = ABCDE12345
CheckProvisioningProfile /path/to/App.app
    Selected provisioning profile: "iOS Team Provisioning Profile: local.harness.sample" (expires 2027-01-01)
Ld /path/to/.../App normal arm64
    Undefined symbols for architecture arm64:
      "_OBJC_CLASS_$_SomeMissingClass", referenced from:
The following build commands failed:
    Ld /path/to/.../App normal arm64
** BUILD FAILED **
```
修正前の結果: `provisioningFailed`(誤り、正しくは`generic`——未分類の実際のリンカエラー)。

**実害**: `provisioningFailed`は`retryable`、`generic`は`stopEarly`。**本当は再試行では
絶対に直らない(コードを直す必要がある)リンカエラーに、再試行予算(最大3回・バックオフ付き)を
浪費**し、かつユーザーには誤った案内(「Automatic SigningとBundle Identifierを確認して」)が
表示される——前回修正したコンパイルエラーのケースと**同型**で、根本原因は同じ
(「Selected provisioning profile: ...」という、**どのビルドでも必ず先に出力される無害な情報行**
が、bare文字列一致で誤って「失敗」の証拠として扱われていた)。

## 共通の根本原因

どちらも、**ビルドの成否に関わらず必ず先に出力される「情報行」**(署名証明書の選択・
provisioning profileの選択)が、文字列一致チェックでは「失敗の証拠」と区別できなかったことに
起因する。前回(`3953ab8`)のコンパイルエラーの修正と同型の問題。

## 汎用最小修正: 「同じ行にerror:マーカーがあるか」で判定(2つの個別フレーズをまとめて一般化)

個別のフレーズを継ぎ足すのではなく、1つの共通ヘルパー`sameLine(in:contains:and:)`を追加し、
`signing certificate "`・`provisioning profile`の2つのbareフレーズ一致を、**「その同じ行に
`error:`マーカーがあるか」**という条件に変更した(行単位でのチェック、全文に対する`.contains`
ではない)。根拠: xcodebuildは実際の失敗を`error:`という語でその行に明示し、情報行
(「Selected provisioning profile: ...」「Signing certificate "..." selected automatically」)
には`error:`が付かない——これは前回のコンパイルエラー修正で使った判断原理(「本物の失敗には
特有のマーカーがあり、情報行には無い」)の一般化であり、新しいフレーズを追加するのではなく
**既存の2箇所の判定方法そのものを1つの共通原理に差し替えた**。

`no signing certificate`・`failed to register bundle identifier`の無条件一致はそのまま維持
(これら自体がすでに失敗表現であり、情報行との衝突リスクが無いため変更不要と判断)。

## 誤分類を再現できなかった: 3件(証拠・理由を記録)

### accountMissing・teamMissing

これらのフレーズ(`no accounts`・`add an account`・`no account for team`・
`add a new account`・`requires a development team`・`development team is required`)は、
いずれも**本質的に否定的・失敗表現**の言い回しであり、Apple側の成功時の情報行が自然に
これらの文言を含むことは考えにくい(例: 「アカウントが無い」「開発チームが必要」という文は、
成功した署名解決の説明として使われる動機が無い)。実際に、無理に「no accounts」等の語を含む
文を作文すれば誤って一致するが、それはxcodebuildが実際に出力する現実的な情報行ではなく、
**裏付けのない作文**にすぎないため、確認済みの誤分類としては記録しない(推測を確定として
書かない方針どおり)。

### deviceLocked

`device is locked`・`locked device`はいずれも具体的で、`device is not locked`
(否定形)はこれらの部分文字列を含まない(`not`が間に入るため)——情報行が「ロックされていない」
ことを示す自然な言い方をしても、誤って一致しないことを確認した。

### destinationUnavailable(自身が他を誤って上書きする側としての検証)

`destination`という語自体は非常に一般的(コマンドラインの`-destination id=...`等でほぼ全ての
ログに出現しうる)だが、組み合わせ条件の`not found`/`unavailable`が**無関係な文脈**
(例: 「Developer Modeが次回再起動まで利用できません」等のまれな情報メッセージ)と偶然共存する
可能性は理論上否定できない。ただし、これは「どのビルドでも必ず出る無害な情報行」ではなく、
**特定の状況でのみ出る、まれな情報メッセージ**であり、`signing certificate`/
`provisioning profile`の情報行(どんなビルドでも常に先に出力される)ほど現実的な衝突確率が
高いとは言えない。**今回は再現を作文できたが、現実のxcodebuildログで実際に起きると確信できる
根拠が無いため、未確証のまま記録するに留め、コード変更はしない**(単発の作文による再現で
断定しない方針どおり)。

## 行動テスト(新規3件、`Tests/HarnessAppTests/PhysicalDeviceParserTests.swift`)

- `aDestinationFailureIsNotPreemptedByItsOwnSuccessfulCertificateSelectionInfoLine`: 上記1.の
  再現ログが修正後`.destinationUnavailable`になることを固定(修正前は失敗することを確認済み)。
- `anUnrelatedLinkerFailureIsNotMisclassifiedAsProvisioningFailedByItsOwnProfileSelectionInfoLine`:
  上記2.の再現ログが修正後`.generic`になることを固定(修正前は失敗することを確認済み)。
- `aGenuineProvisioningFailureWordedAsADestinationMismatchStillClassifiesAsProvisioningFailed`:
  既存の実在する言い回し(`PhysicalDeviceInstallLaunchRetryTests.swift`で既に使われている
  「error: Unable to find a destination matching the provisioning profile.」)が、同じ行に
  `error:`と`provisioning profile`の両方を含むため、今回の「同じ行」制約を加えた後も引き続き
  `.provisioningFailed`に分類されることを固定(回帰ガード)。

## 回帰確認

```
$ swift test --filter PhysicalDeviceParserTests
Test run with 8 tests in 1 suite passed. (既存5 + 新規3)

$ swift test --filter PhysicalDeviceInstallLaunchRetryTests
Test run with 13 tests in 1 suite passed. (無変更、再試行判定ロジック自体は触れていない)

$ swift test (全件)
Test run with 1116 tests in 256 suites passed. (1113 + 新規3、失敗0件)

$ check_architecture.sh
既知2件のまま変更なし。
```

## 未確証のまま残る範囲(正直な記録)

- `destinationUnavailable`側の「まれな情報メッセージとの偶然の衝突」は、理論上の懸念として
  記録したのみで、実際にこのプロジェクトで発生した証拠は無く、コード変更も行っていない。
- 今回の2件の誤分類も、実際にこのプロジェクトが捕捉した生ログではなく、現実的な構造を模した
  合成テキストでの再現である(生ログ捕捉は5bfb0e7以降にしか無く、該当する実例はまだ無い)。
- 本調査はこの関数(`PhysicalDeviceBuildFailureClassifier.classify`)の範囲に限定しており、
  同じプロジェクト内の他の分類ロジック(`accountLimitLikely`等)は対象外(既に別途検証済み)。

## 既存指標との分離

成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計のいずれにも混ぜない。
`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない。Local Factory
本体は起動していない(ビルド・swift testのみ)。新規App ID・bundle ID・実機install・新規合成
測定(realistic29以降)は一切使用・開始していない。単発観測・作文のみの再現で断定していない
(上記「誤分類を再現できなかった」節を参照)。
