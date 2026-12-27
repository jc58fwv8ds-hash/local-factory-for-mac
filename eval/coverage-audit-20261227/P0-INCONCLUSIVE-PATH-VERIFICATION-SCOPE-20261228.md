# P0のINCONCLUSIVE経路: 実地確認の可否判断(2026-12-28(月))

## 結論: 実地確認はできない。構造検証・単体テストの範囲に留める

`NewAppDeviceE2EChecks.run()`は、呼び出しの冒頭で**必ず新規の`FactoryPingDemo`という使い捨て
プロジェクトを新規scaffoldする**設計であり(`AppleAppScaffolder().create(...)`が関数の先頭近くで
無条件に実行される)、既存bundle IDを使う経路そのものが存在しない——**この検査関数自体を呼ぶ限り、
既存プロジェクトへの差し替えでは確認できない**。

## 「実機が無い」分岐を安全に踏める状況かの確認(読み取りのみ)

```
$ xcrun devicectl list devices
...
Local Factory iPhone              shutdown   (simulator, 使用禁止のまま)
Apple Watch                        available (paired)   physical
iPhone                              available (paired)   physical
```

**実機のiPhoneが現在ペアリング済み・到達可能な状態で接続されている。** `NewAppDeviceE2EChecks.run()`
を実際に`HARNESS_NEW_APP_DEVICE_E2E=1`で実行した場合、`deviceService.listDevices()`は空配列を
返さない可能性が高く、「実機なし」のINCONCLUSIVE分岐ではなく、その先の`readiness.canRun`チェック
(「準備不足」のINCONCLUSIVE分岐)、さらにその先の実際の署名付きビルド・install(新規App ID作成を
伴いうる)へ進んでしまうリスクがある。**この状態でこの検査を実行することは、監督指示の禁止事項
(新規bundle ID作成を伴う実機install)に抵触しうるため、実施しない。**

## 代替として行った確認(構造検証・単体テストの範囲)

- `DeviceE2EOutcomeTests.swift`(5件、`f09065f`で実装済み)で、`DeviceE2EOutcome.inconclusive`・
  `.failed`・`.passed`それぞれの`summaryLine`が意図どおりの文言になることを確認済み。
- `NewAppDeviceE2EChecks.swift`のコード自体を読み、「実機なし」「準備不足」のどちらの`guard`も
  `DeviceE2EOutcome.inconclusive(reason:)`を経由して`print`するだけで`throw`しないこと(=プロセス
  としては成功時と同じ`exit 0`だが、出力に`RESULT: INCONCLUSIVE`という、`RESULT: PASS`とは
  文字列として区別できる行が必ず残ること)を確認済み。

## 未検証のまま残る範囲(正直な記録)

- `HARNESS_NEW_APP_DEVICE_E2E=1`を実際に設定してこの検査を起動し、「実機なし」または「準備不足」の
  状態で`RESULT: INCONCLUSIVE`が実際に標準出力へ現れることそのものは、今回も実地確認していない
  (前回・今回とも同じ理由: 実機が接続されているか、または新規bundle ID作成のリスクがあるため)。
- `deviceService.inspect(...)`が実際にどのような`PhysicalDeviceReadiness`を返すか(現在のXcode
  署名設定の状態)も確認していない——これを確認するだけでも`AppleAppScaffolder`でプロジェクトを
  作り`inspect`を呼ぶ必要があり、今回は踏み込まなかった。
- 将来この経路を実地確認する場合、最も安全な方法は、実機を一時的に取り外す(または
  `listDevices()`が空配列を返す状態を作る)ことだが、これはユーザー側の物理操作が必要であり、
  このセッションからは行えない。
