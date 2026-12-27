# 既存bundle IDでのsigned build単体実証(2026-12-27(日))

監督指示に基づく。**新規App ID・bundle IDは一切作らず、installは一度も行っていない。**

## 事前確認(実行前、ローカル証拠のみ)

`local.harness.shoppinglist21`(realistic21 s-221、2026-12-27に実機install成功実績あり)について、
実行直前に`security cms -D -i`でローカルの`.mobileprovision`を直接復号して確認した:

```
PHQAJ7S52L.local.harness.shoppinglist21
ExpirationDate: 2027-01-03T02:42:06Z(未失効)
ProvisionedDevices: 00008120-001469462E58201E(ペアリング済み実機のUDIDと一致)
```

**既存プロビジョニングプロファイルに本bundle IDが含まれることを確認できたため、署名を試みた。**
(確認できなかった場合は試みずに停止する、という事前条件に対する判定結果)

## 実行方法

`Sources/HarnessCore/LocalPhysicalDeviceService.swift`の`prepare(...)`を`private`から`internal`へ
widening(影響範囲: 本ファイル内のみ、他箇所からの呼び出し追加なし)し、一時的な単体テスト
(`Tests/HarnessAppTests/ZZZTempSignedBuildOnlyVerification.swift`、実行後に削除・コミットせず)から、
実機・実際の`LocalAppleDeviceInventoryService`・実際の`XcodeProjectLocator`等を使って直接
`service.prepare(...)` → `SigningPreparer(repairer: nil).prepare(...)` → `service.signedBuild(...)`
(`5bfb0e7`で追加した本番コードそのもの)の順に呼び出した。**`run()`やinstallは一度も呼んでいない**
——`signedBuild(...)`はビルドのみを行い、成功してもinstall/launchには進まない関数である
(`5bfb0e7`でこの境界を保ったまま切り出した設計どおり)。

scaffoldは`productName: "ShoppingList21"`(組織識別子は既定の`local.harness`)で新規に作成した
——ただしbundle ID(`local.harness.shoppinglist21`)は命名規則上、既存プロファイルと完全に一致する
ため、xcodebuildの自動署名は**新規App ID登録ではなく既存プロファイルの再利用**を試みることになる。

## 結果

```
SIGNED_BUILD_RESULT: success, no error thrown -- install was never attempted
```

- 署名済みビルドは**1回目の試行で成功**(`PhysicalDeviceInstallLaunchRetrier`の`attempt`クロージャが
  `nil`を返した=リトライは発火していない)。
- 実行後、実機に新規インストールが発生していないことを`xcrun devicectl device info apps`で確認した
  (`Personal Memory`のみ、変化なし)。
- 実行後、プロビジョニングプロファイルのキャッシュが11件のまま(新規作成なし)であることを
  `~/Library/Developer/Xcode/UserData/Provisioning Profiles/`で確認した(ファイル名の一覧が実行前と
  完全に一致)。

## 新しい生ログ保存・汎用分類について(正直な記録、実証できた範囲とできなかった範囲)

**今回は署名ビルドが成功したため、`5bfb0e7`で追加した失敗系統のコード
(`rawLog`の捕捉・`PhysicalDeviceFailureClassifier`の`buildFailed`分類・
`accountLimitLikely`診断ラベル・有界リトライ)は一度も発火しなかった。** これは「新しいコードに
不具合が無いこと」の確認(退行が起きていないことの確認)としては有効な実証だが、**失敗時の挙動
(生ログの中身・分類結果・リトライの実際の動き)そのものは今回は実証できていない**——これは正直に
「未実証」として記録する。

今回判明した事実としては: 既にプロビジョニング済みの`local.harness.shoppinglist21`は、本日時点で
署名ビルドが問題なく成功する(=このbundle IDに関しては、realistic21で見た`provisioningFailed`は
再発していない)。これはrealistic21の4件連続失敗(`countdown22`等、いずれも**新規**App ID登録が
必要だった課題)とは異なる状況(**既存**App IDの再ビルド)であり、「新規App ID登録は(本当に上限が
原因なら)引き続き失敗しうるが、既存の有効なプロファイルを使った再ビルドは問題ない」という、
`PROVISIONING-LIMIT-EVIDENCE-20261227.md`の仮説と矛盾しない結果ではある(ただし、これも単発観測
であり、一般化はしない)。

## 既存指標との分離・回帰確認

- 本トライアルはコードを1箇所(`prepare`のアクセスレベルのみ、`private`→`internal`、動作変更なし)
  widening した。`swift test`: 1094/1094合格(退行なし)。`check_architecture.sh`: 既知2件のまま。
- 結果は成功率113/150・realistic16〜21・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも
  混ぜていない。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない(`git status`で確認)。
- 新規App ID・bundle IDは一切作成していない。installは一度も行っていない。一時テストファイルは
  実行後に削除し、コミットしていない。
