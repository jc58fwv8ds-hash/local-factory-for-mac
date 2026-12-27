# 実機install/launch自己修復(ab8f074)の実機実証: 結果(2026-12-27(日))

事前登録は`PREREGISTRATION.md`(実行前に固定、変えていない)。結果は成功率113/150・realistic16〜20・
Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも**混ぜない**。

## 総括(先に)

**retrier本体(有界リトライ・分類・再検出・試行履歴の記録・偽成功を報告しない)は実機上で実証できた。**
ただし当初想定したケースbの具体的トリガー(`launchFailed`の`stopEarly`分類)は、実機のdevicectl自体の
挙動により**再現できなかった**——起動直後に終了するアプリでも、devicectlの`launch`コマンドは成功
(終了コード0)を返すことを2回(exit(0)版・fatalError版)実機で確認した。代わりに、実際に発生した
**本物のinstall失敗**(自由アカウントのアプリ同時インストール数の上限に起因する可能性が高い)を
通じて、retrierの有界リトライ・分類・再検出・履歴記録を実機上で実証した。この経緯と、ユーザー自身が
目視確認した実画面の情報を、以下に全て記録する。「実証できた」と「できなかった」を分けて明記する。

## ケースa: 正常系 — 実証済み

- 使い捨てbundle ID`local.harness.selfrepaira`を`--practical-new-app`で新規作成・実機へinstall+launch。
- `summary.json`の自己申告: `device.status == "installed-and-launched"`。
- **自己申告だけで判定していない**: 実行後、`xcrun devicectl device info apps`で
  `local.harness.selfrepaira`が実機に実在することを確認。さらに`xcrun devicectl device info processes`で
  プロセス(PID 22267)が実際に起動していることを直接確認した。
- 後片付け: `xcrun devicectl device uninstall app`で削除し、`device info apps`で削除を確認済み。

## ケースb: 起動直後終了系 — 部分的に実証(当初想定の形では未実証、実際に発生した別経路で実証)

### 試みた2通りの「起動直後終了」アプリ、どちらもdevicectlの`launch`は成功と報告

1. `exit(0)`をApp初期化子で呼ぶアプリ(`local.harness.selfrepairb`)。
2. `fatalError(...)`でクラッシュさせるアプリ(3回目の試行で`local.harness.selfrepairb3`として実機へ
   到達、後述)。

どちらも`summary.json`は`device.status == "installed-and-launched"`(launchコマンドの終了コード0)を
報告し、**`launchFailed`は一度も発生しなかった**。実行直後に`xcrun devicectl device info processes`で
確認したところ、該当プロセスは見つからず(自己終了/クラッシュ後と推定される状態と整合)。

**監督経由のユーザー実機確認(2026-12-27 JST)**: 「自己修復のAは開きましたが、Bは開くとすぐ落ちました」。
これは実際に端末を手に取ったユーザー自身の目視確認であり、`exit(0)`版アプリ(当時実機に残っていた
`local.harness.selfrepairb`)が、アイコンをタップして開いた直後に閉じたことを示す**独立した実地証拠**
である。これは本監査が自動で収集したdevicectlログの「launchコマンド自体は成功と報告される」という
観測と矛盾せず、むしろ裏付けている——**devicectlの`launch`コマンドの終了コードは、アプリがその後も
存続することを保証しない**、という実機で確認された事実を示す。

### これが意味すること(正直な記録、範囲を区別する)

- **実証できたこと**: 「起動直後に終了する」という状況自体は実機で本物として発生した(ユーザー
  目視確認済み)。
- **実証できなかったこと**: この状況下で`PhysicalDeviceServiceError.launchFailed`が実際に投げられ、
  `.stopEarly`または`.retryable`として分類される、という当初想定したコードパスは、今回
  **発生しなかった**(devicectl自体がこのケースをエラーとして報告しないため)。これは
  `LocalPhysicalDeviceService.swift`のlaunch判定が`launchResult.exitCode`のみを見ており、
  起動後の存続を確認していないという、**今回のretrier監査の対象とは別の、Factoryの「launch成功」の
  定義そのものに関する課題**であり、本トライアルのスコープ外として扱う(特殊ケース分岐は足さない、
  という指示どおり、今回はこの課題を直接修正しない——retrierの実証という本来の目的に留める)。

### 代わりに実機で実際に発生したinstall失敗で、retrier本体を実証

3回目の試行(`local.harness.selfrepairb2`、fatalError版、実機に3つのアプリ──Personal Memory・
SelfRepairA・SelfRepairB──が既にインストール済みの状態で実行)で、**本物のinstall失敗**が発生した:

```
error => installFailed("試行1/3[一過性候補]: iPhoneへアプリをインストールできませんでした。
  接続、空き容量、署名を確認してください。(再検出: 到達可) /
  試行2/3[一過性候補]: iPhoneへアプリをインストールできませんでした。
  接続、空き容量、署名を確認してください。(再検出: 到達可) /
  試行3/3[一過性候補]: iPhoneへアプリをインストールできませんでした。
  接続、空き容量、署名を確認してください。")
device => None
```

- **有界リトライが実機で実証された**: 3回試行して打ち切り(無限ループにならない)。
- **分類が実機で実証された**: `installFailed`は`.retryable`(一過性候補)に分類され、3回とも
  リトライされた。
- **再検出が実機で実証された**: 1回目・2回目のリトライ前に実機の再検出を行い、両方とも
  「再検出: 到達可」と記録されている(実機は実際には到達可能だったが、インストール自体が失敗する
  状況だったことを示す——この区別自体が、再検出機構が実際の実機状態を見て記録していることの証拠)。
- **偽成功を報告していない**: `device`フィールドは`None`(インストールが実際に失敗したまま、
  成功と偽って報告されていない)。

**原因の切り分け(「なぜFactoryが自分で見つけて直せなかったか」)**: SelfRepairAを削除して実機の
アプリ数を減らした上で同じ指示・同じモデルで再試行したところ(`local.harness.selfrepairb3`)、
install自体は成功した(launchの挙動は前述のとおり別問題として残る)。これは、**自由アカウントでの
同時インストールアプリ数の上限に起因する一過性寄りの制約だった可能性が高い**ことを示す実測証拠である
(確定的な原因特定ではない——Appleの非公開の内部制約であり、本セッションではこれ以上の確証は
得られなかった)。

### 発見した本物の欠陥(汎用的に修正、実機実証に基づく)

`installFailed`のメッセージが常に同じ定型文(「接続、空き容量、署名を確認してください」)だったのは、
`LocalPhysicalDeviceService.swift`の該当箇所が`PhysicalDeviceServiceError.installFailed()`を
**理由なし(`reason: nil`)で常に投げていた**ためだった(`launchFailed`は`launchResult.output`を
見て理由文字列を作るのに対し、`installFailed`は`installResult.output`を一切見ていなかった)。
これはfixture固有・ケース固有の欠陥ではなく、install失敗全般に影響する汎用的な欠落だったため、
修正した(コミット`316251d`): `installResult.output`の末尾300文字を理由として捕捉するよう変更。
既知のパターン(自由アカウントのアプリ数上限など)への分類は、今回確証を得られた具体的な文言が
無かったため、推測でのパターンマッチは追加していない(憶測で特殊ケースを作らない、という方針を
ここでも適用)。`swift test`1088/1088・`check_architecture.sh`既知2件のまま・
`LocalPhysicalDeviceService.swift`319行(上限350行以内)を確認済み。

## ケースc: 到達不能系 — 実証済み

実在しないUUID(`952BE808-6484-40B2-9175-BCAB98E85428`、`uuidgen`で新規生成、`xcrun devicectl list
devices`でどの実機にも一致しないことを事前・事後に確認)に対して、実機の`PhysicalDeviceInstallLaunchRetrier`
本体を、実際の`xcrun devicectl device install app`/`xcrun devicectl list devices`コマンド呼び出しを
通して直接検証した(一時テスト、監査後に削除・コミットせず)。

- 試行回数3回(上限どおり、無限ループにならない)。
- 再検出は2回(リトライ前のみ、最終試行の後には実行されない)。
- 全ての再検出結果が「到達不可」(偽のUUIDが実際には一度も実在と報告されなかったことの確認)。
- 最終的に`.gaveUp`(偽成功を一切報告しない)。
- 検証後、`xcrun devicectl list devices`で**実機(ペアリング済み物理iPhone)の状態が変化していない**
  ことを確認した(ロック・切断等、ユーザーの実機状態には一切触れていない)。

## 後片付け(証拠を残した上で実施済み)

- 実機にインストールされた使い捨てアプリ(`local.harness.selfrepaira`・`selfrepairb`・`selfrepairb3`)は
  全て`xcrun devicectl device uninstall app`で削除し、`xcrun devicectl device info apps`で
  実機に残っていないことを確認した(最終確認時点で`Personal Memory`のみが残っている——これは
  本トライアル以前から存在する既存アプリであり、本トライアルでは一切変更していない)。
- `/tmp/selfrepair-live/`配下の全ての作業物(スキャフォールド・evidenceディレクトリ)は、各
  `summary.json`の内容を本ファイルへ転記した後に`rm -rf`で削除し、削除を確認した。
- ケースcの一時テストファイルは実行後に削除し、コミットしていない。

## 既存指標との分離・回帰確認

- `swift test`: 1088/1088合格(`316251d`適用後、既存1082+前回の6件、退行なし)。
- `check_architecture.sh`: 既知2件のまま。
- 本トライアルの結果は、成功率113/150・realistic16〜20・Stage結果・Glimmerフォールバック集計
  (n=1のまま)のいずれにも混ぜていない。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない(`git status`で確認)。
- Eden・ユーザーの実データ・既存プロジェクトの本物には一切触れていない。

## 未実証の範囲(正直な記録、単発観測で一般化しない)

- `launchFailed`の`.stopEarly`分類(ロック中・起動直後終了の既知パターン)は、実機のdevicectlが
  このケースをエラーとして報告しないため、**今回の方法では実証できなかった**。これは`.stopEarly`
  分類ロジック自体に欠陥があることを意味しない——発火する機会が無かったという意味での未実証である。
- 今回発生した実際のinstall失敗(自由アカウントのアプリ数上限、推定)は、確定的な原因特定には
  至っていない。
- 全てのケースはn=1(各1回のみ)の実証であり、「実機でも常に正しく動く」という一般化はしない。
