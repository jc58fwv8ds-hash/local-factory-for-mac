# realistic21バッチ: 実機install/launch統合実証 結果(2026-12-27(日))

判定基準は`PREREGISTRATION.md`(実行前に固定、変えていない)。結果は成功率113/150・realistic16〜20・
Stage結果・Glimmerフォールバック集計のいずれにも**混ぜない**。

## 固定HEAD

5課題全て、コミット`d5a4cd9`からビルドした`HarnessKernelPilot`バイナリで実行した
(`d5a4cd9`以降`f74dee4`までの差分はeval配下の追加のみで、`Sources/`には一切変更がないため、
バイナリ自体は`d5a4cd9`ビルドのまま変わっていない——再ビルドは行わず、同一バイナリを5課題通して
使用したことを確認済み)。**実行途中でバイナリ・ハーネスのソースを変更していない。**

## 総括(先に)

**5課題中1課題(s-221)が成功し、残り4課題(s-222〜225)は全て同一の`buildFailed(provisioningFailed)`
で失敗した。** これは当初の検証対象(`installFailed`/`launchFailed`、ab8f074/9d56489が対象とする
install+launch層)とは**別の層(署名・プロビジョニング・ビルド層)**の失敗であり、今回のリトライ・
生存確認機構は一度も発火していない(そもそもinstall段階に到達していないため)。実機の自由アカウントが
本日のセッション全体を通じて多数の使い捨てbundle IDを作成し続けたことによる、**Appleアカウント側の
新規App ID発行数の上限(自由アカウントで一般的に知られる制約)に起因する可能性が高い**と判断し、
単発観測で一般化せず、かつ憶測でのリトライ機構を追加することはしなかった。

## 結果一覧

| id | シナリオ | 結果 | 自己申告(`summary.json`) | 独立確認(devicectl) |
|---|---|---|---|---|
| s-221 | 買い物リスト | **成功** | `error:None`・`device.status:"installed-and-launched"` | bundle実在・プロセス実行中(PID 22635)を確認、両方一致 |
| s-222 | カウントダウンタイマー | **失敗(署名/ビルド層)** | `error:"buildFailed(provisioningFailed)"`・`finalVerifyPassed:true` | (install未到達、対象外) |
| s-223 | 連絡先メモ | **失敗(署名/ビルド層)** | 同上 | 同上 |
| s-224 | 単位変換+履歴 | **失敗(署名/ビルド層)** | 同上 | 同上 |
| s-225 | インターバルタイマー | **失敗(署名/ビルド層)** | 同上 | 同上 |

**集計: 1/5成功、4/5失敗(全て同一の署名/ビルド層エラー)、偽成功0件(自己申告と実機状態の食い違いは
一度も発生しなかった——s-221は自己申告・独立確認とも一致、s-222〜225は自己申告自体が`error`を正直に
報告していた)。**

s-221では、モデル自身の作業(`ShoppingListStore.swift`新規追加、`add(name:quantity:)`が空品名・
0以下の個数を拒否、壊れたデータを`try?`で空配列へフォールバック)を確認し、指示文の要求と一致する
ことを確認した。

## 発見した事象: 4課題連続の`buildFailed(provisioningFailed)`

### なぜ汎用経路(リトライ・生存確認)が自己修復できなかったか(切り分け、監督指示どおり)

`PhysicalDeviceBuildFailureClassifier`が検出する`provisioningFailed`は、`LocalPhysicalDeviceService.run()`の
**ビルド・署名段階**(`signedBuildArguments`によるxcodebuildの実行)で発生しており、
`PhysicalDeviceInstallLaunchRetrier`(install+launch専用、`ab8f074`)・`LaunchLivenessChecker`
(launch後の生存確認、`9d56489`)の**どちらの対象範囲にも含まれていない**(コード上も明記済み:
「ビルド・署名・プロジェクト設定系のエラーはこの経路の対象外」)。つまり、**今回検証対象だった
2つの自己修復機構が「自己修復できなかった」のではなく、そもそも発火する層に到達していない**。
これは設計どおりの動作であり、今回の2つの修正(`ab8f074`/`9d56489`)自体の欠陥ではない。

### 根本原因の推定(確証は得られていない、正直な記録)

- `SigningPreparer.prepare()`(`Sources/HarnessCore/SigningRepair.swift`)を読んだところ、
  `LocalPhysicalDeviceService()`はCLIから`signingRepairer: nil`で構築されており(GUIの自動署名修復
  ドライバはHarnessApp側にのみ存在)、プロファイルが無効・期限切れの場合は「古いプロファイルを
  退避するだけで、実際の修復(Xcodeの自動署名操作)は試みない」設計になっている
  (`guard let repairer else { return ...repairAttempted:false... }`)。
- 新規bundle IDを作成するたび、xcodebuildの`-allowProvisioningUpdates`相当の自動プロビジョニングが
  Apple側のサーバーと通信して新しいApp ID・プロファイルを発行する。本日のセッションを通じて
  (realistic19: s-206〜208、device-self-repair-live: selfrepaira/b/b2/b3、launch-liveness:
  livenessa/b、realistic21: s-221)、**少なくとも10個の新規bundle IDを本日中に作成している**。
  自由Apple Developerアカウントには新規App ID発行数の週次上限(一般に知られる制約)があり、
  s-221の成功直後からs-222以降が全て同一エラーで失敗し始めたタイミードは、この上限に達した
  ことと時系列的に整合する。
- **ただし、これは推定であり確証は得ていない**(Appleの非公開の内部制約であり、本セッションでは
  これ以上の確認手段が無い)。実際のxcodebuildの生出力(署名ビルドの詳細ログ)は一時ディレクトリ
  (`temporaryDerivedDataURL()`、`defer`で削除)で消えてしまい、`evidenceDir`にも保存されていない
  ため、具体的なエラーメッセージ文言を直接確認することができなかった——これ自体も
  (`installFailed`で以前発見したのと同様の)診断情報の欠落だが、今回は時間の制約と、推測に基づく
  パターン追加を避ける方針により、修正は行っていない。

### 対応方針(特殊ケース分岐を足さない、監督指示どおり)

- この失敗が本当にAppleアカウント側の週次上限によるものであれば、**どんなリトライ機構を追加しても
  解決しない**(秒単位・分単位のバックオフでは上限はリセットされない)。憶測に基づいてリトライや
  特殊なパターンマッチングを追加することはしなかった。
- 確証を得るための次の一手は、**時間を置いて(上限がリセットされるまで待って)同じ課題を再実行する**
  ことだが、本バッチの事前登録(「1課題1回のみ実行」)の範囲を超えるため、今回は実施していない。
- 診断情報の欠落(署名ビルドの生ログが保存されない)は、将来`installFailed`と同様に修正する価値が
  ある汎用的な改善候補として記録するが、今回は実装していない(根本原因の確証が無いまま対症療法的な
  ログ追加をすることを避けた)。

## 単発観測の扱い

- s-221の成功(n=1)から「統合経路は実機で機能する」と一般化しない。
- s-222〜225の失敗(n=4、ただし全て同一エラーで独立した観測ではなく、恐らく単一の根本原因
  (アカウント上限)による相関した事象)から「統合経路は実機で機能しない」とも一般化しない——
  これは install/launch層のリトライ・生存確認そのものの欠陥ではなく、別層(署名/ビルド)の、
  恐らくアカウント側の一時的な制約による事象である。

## 次に残る最大の未測定失敗様式(監督指示どおり、節目として明記)

今回の結果により、**「署名・プロビジョニング・ビルド層の失敗に対する自己修復(リトライ・診断)」が、
install/launch層と同じ水準では全く測れていない**ことが明らかになった
(`eval/coverage-audit-20261227/AUDIT.md`の「未測定」リストに今回追加すべき項目)。
`SigningPreparer`はCLI経路では実質的に「一度だけ試して、それ以上は何もしない」設計であり、
署名ビルドの失敗理由も`evidenceDir`に保存されない。これが次に測定・改善すべき最大の未測定領域
だと判断する。ただし今回発生した事象が本当にAppleアカウントの週次上限によるものだとすれば、
**これはFactory側のコードの自己修復可能性を検証する前に、まず実機テスト全体のApple App ID消費
ペースを見直す必要がある**、という運用上の論点も合わせて申し送る。

## 後片付け(実施済み)

- s-221でインストールされた`local.harness.shoppinglist21`は`xcrun devicectl device uninstall app`で
  削除し、`device info apps`で削除を確認した。s-222〜225はビルド段階で失敗しておりインストール
  自体が発生していないため、削除対象は無かった(`device info apps`で確認——`Personal Memory`のみ残存)。
- `/tmp/realistic21-apps/`配下の全作業物は、各`summary.json`を本ファイルへ転記した後に`rm -rf`で
  削除し、削除を確認した。
- `eval/realistic21-20261227/`配下(instructions・acceptance・PREREGISTRATION.md)は削除していない。

## 既存指標との分離・回帰確認

- 本バッチはコードを変更していない(`Sources/`への変更なし)ため、`swift test`/`check_architecture.sh`
  の再実行は不要(直前の`9d56489`時点の状態、1092/1092・既知2件のまま、から変化なし)。
- 結果は成功率113/150・realistic16〜20・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも
  混ぜていない。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない(`git status`で確認)。
- Eden・ユーザーの実データ・既存プロジェクトの本物には一切触れていない。
