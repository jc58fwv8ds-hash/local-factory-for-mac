# launch成功判定の偽成功経路を塞ぐ: 実機実証結果(2026-12-27(日))

設計・事前登録は`LAUNCH-LIVENESS-DESIGN-20261227.md`(実行前に固定、変えていない)。結果は成功率
113/150・realistic16〜20・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも**混ぜない**。

## 総括(先に)

**692407eで発見した偽成功経路(devicectlのlaunch終了コードのみで起動直後終了を見逃す)を、特殊ケース
分岐を足さずに汎用修正し、実機で2ケースとも実証できた。**

## 実装(コミット`9d56489`)

- `Sources/HarnessCore/LaunchLivenessCheck.swift`(新規): 有界サンプリング(既定3回・1秒間隔)で
  プロセス存続を確認する`LaunchLivenessChecker`。1回でも不在と判定した時点で打ち切り
  (「一瞬見えて消えた」も早期終了として正しく検出する)。フェイクの`isRunning`クロージャで
  単体テスト可能(4件、全てフェイクのみ、実機不使用)。
- `LocalPhysicalDeviceService.run()`への配線: launchコマンドが終了コード0を返した**後に**
  liveness確認を行い、不在と判定されたら`launchFailed("起動してすぐに終了しました(起動後の生存確認で
  検出)。")`を返す。この文字列は既存の分類器が`.stopEarly`と判定する`"起動してすぐに終了"`という
  部分文字列をそのまま含むため、**分類器自体には一切手を加えていない**。
- 単体テスト: `swift test` 1092/1092合格(既存1088+新規4件)、`check_architecture.sh`既知2件のまま、
  `LocalPhysicalDeviceService.swift`342行(上限350行以内)。

## 実機実証

### ケースa: 正常系 — 実証済み

- `LivenessA`を使い捨てbundle ID(`local.harness.livenessa`)で新規作成・実機へinstall+launch。
- `summary.json`: `device.status == "installed-and-launched"`(liveness確認を追加した後も、正常に
  存続するアプリでは成功判定が変わらないことを確認)。
- 自己申告だけで判定していない: `xcrun devicectl device info apps`でbundle実在を確認、
  `xcrun devicectl device info processes`でプロセス(PID 22464)が実際に起動していることを独立確認。

### ケースb: 起動直後終了系 — 実証済み(692407eで未実証だった経路が今回閉じた)

- 前回(692407e)と全く同じ`exit(0)`アプリ(`local.harness.livenessb`)を再作成・実行。
- **修正前(692407e)では`device.status == "installed-and-launched"`という偽成功が報告されていた。
  今回、新しいliveness確認により以下のとおり正しく失敗として検出された:**

```
error => launchFailed("試行1/3[恒常的]: インストールは完了しましたが、iPhoneでアプリを起動できませんでした。
  理由: 起動してすぐに終了しました(起動後の生存確認で検出)。")
finalVerifyPassed => True
device => None
```

- 分類: `[恒常的]`(`.stopEarly`)——`"起動してすぐに終了"`という既存の部分文字列一致により、
  分類器を変更せずに正しく分類された。
- 試行回数: 3回中1回で打ち切り(`.stopEarly`のため、無駄なリトライをしていない)。
- `device`フィールドは`None`(成功と誤報告されていない)。
- アプリ自体は実機にインストールされたまま残っていた(`xcrun devicectl device info apps`で確認)が、
  「起動して使える状態になった」という偽の成功報告はされなかった。

### ケースc: 到達不能系 — 今回は実施せず(692407eの実証をそのまま参照)

今回の変更はlaunch成功判定(liveness確認)のみであり、ケースc(到達不能ターゲットへの有界リトライ)の
経路には影響しない。692407eで既に実機相当の検証(実devicectlコマンド・実在しないUUID)を実施済みの
ため、重複した再実施はせず、前回の実証結果をそのまま有効なものとして参照する。

## 後片付け(証拠を残した上で実施済み)

- `local.harness.livenessa`・`local.harness.livenessb`を`xcrun devicectl device uninstall app`で削除し、
  `xcrun devicectl device info apps`で両方とも実機から消えたことを確認した(既存の`Personal Memory`
  アプリのみが残っている、本トライアル開始前から存在する無関係なアプリ)。
- `/tmp/liveness-live/`配下の作業物は、両ケースの`summary.json`を転記した後に`rm -rf`で削除し、
  削除を確認した。

## 既存指標との分離・回帰確認

- `swift test`: 1092/1092合格(退行なし)。
- `check_architecture.sh`: 既知2件のまま。
- 本トライアルの結果は、成功率113/150・realistic16〜20・Stage結果・Glimmerフォールバック集計
  (n=1のまま)のいずれにも混ぜていない。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない(`git status`で確認)。
- Eden・ユーザーの実データ・既存プロジェクトの本物・実機の接続状態そのものには一切触れていない。

## 範囲の限定(正直な記録、単発観測で一般化しない)

- 各ケースn=1(1回のみ)の実証である。
- liveness確認は既定3サンプル・1秒間隔(合計約3秒)の有界時間のみを確認しており、それより後に
  発生する遅延クラッシュ(例: 起動5秒後にクラッシュする等)は今回の修正では検出対象外である
  (有界時間を超える確認はコスト(通常の正常系launchも毎回3秒余計にかかる)とのトレードオフであり、
  今回は3秒という値を事前登録どおり踏襲したが、この値自体の妥当性の検証は行っていない)。
