# 実制作1件目の失敗の記録とFactory本体の修正(2026-12-28(月))

`~/factory-task1-fix.md`の指示どおり実行。合成測定は再開していない。新規bundle ID/App ID・
実機installは使用していない。保護ファイル2件・root所有残滓には触れていない。

## 1. 1件目の実行結果(偽成功にしない、事実の記録)

- 対象: 植物の水やりを管理するアプリ 4(ShokubutsuMizuyariKanriSuru4、実物、Xcodeプロジェクト)
- 依頼文: 「メモを植物ごとに書けるようにし、一覧にも出て、アプリを閉じても残るようにする。」
- **結果: 失敗。** 「オーケストレーター実行は Swift Package(Package.swift)のプロジェクトだけに
  対応しています」というエラーで、変更案が作れずに停止した。
- `records/20261228-01.md`にこの失敗を結果として記録する(次節の修正後、同じ依頼文で再実行し、
  その結果も同じ記録に追記する——1回目の失敗を消さずに残す)。

## 2. 原因(実コードで特定)

`Sources/HarnessApp/FileChangeSession+Generation.swift`の`askAI()`が、オーケストレーター
(`OrchestratedRunSettings().service`)が利用可能であれば、**対象プロジェクトがSwift Package
かどうかを一切確認せず**無条件に`askOrchestrator`を呼んでいた:

```swift
// 修正前
if let orchestrator, !createsFile, let doc = existingDocument {
    return askOrchestrator(orchestrator, document: doc, instruction: instruction, model: model)
}
```

呼ばれた`OrchestratedEditService.proposeEdit`は、`Package.swift`が無ければ
`OrchestratedEditError.notSwiftPackage`を投げるだけで(`OrchestratedEditService.swift:124-126`)、
**レガシーの直接推論経路(オーケストレーター導入前から存在し、SwiftPMかどうかを問わず動く
既存の仕組み)へのフォールバックが無かった**。

対照的に、チャット発の同種の機能(`WorkspaceStore+ChatChange.swift`の`chatCodeChangeContext`)は
**既にこの確認をしていた**(`Package.swift`が無ければ`nil`を返し、通常の会話扱いにフォール
バックする)——`FileChangeSession.askAI()`だけがこの確認を欠いていた、という**片方だけ漏れていた
不整合**だった。

## 3. 修正(汎用経路、課題固有の分岐なし)

`Sources/HarnessApp/OrchestratedEditService.swift`に共通ヘルパー
`OrchestratedRunSettings.isSwiftPackage(rootPath:)`を新設し、**両方の呼び出し元**が同じ1つの
判定ロジックを使うようにした(「ShokubutsuMizuyariKanriSuru4だから」という特定課題向けの分岐は
一切無い——「オーケストレーターが対応するプロジェクト種別かどうか」という一般条件のみ):

- `WorkspaceStore+ChatChange.swift`の`chatCodeChangeContext`: 既存のインライン判定を
  `OrchestratedRunSettings.isSwiftPackage(rootPath: root)`の呼び出しに置き換え(動作は不変、
  重複コードの解消のみ)。
- `FileChangeSession+Generation.swift`の`askAI()`: オーケストレーターを使う条件に
  `OrchestratedRunSettings.isSwiftPackage(rootPath: rootPath)`を追加。Swift Packageでない
  場合は、既存の(オーケストレーター導入前から動いている)レガシー直接推論経路へ自動的に
  フォールバックする——**停止しない**。

## 4. 行動テスト(新規、`Tests/HarnessAppTests/OrchestratedEditTests.swift`)

`aNonSwiftPackageProjectFallsBackToTheLegacyPathInsteadOfStoppingWhenAnOrchestratorIsAvailable`:
`Package.swift`を持たないプロジェクト(Xcodeプロジェクトを模した構造)に対し、オーケストレーター
(`FakeOrchestrator`)が利用可能な状態で`askAI()`を呼び、
- オーケストレーターは**一度も呼ばれない**(`fake.calls == []`)。
- レガシーの直接推論(`CountingInference`)が実際に動く(`legacy.count > 0`)。
- 停止せずに提案(`session.proposal != nil`)が実際に作られる。

ことを固定した。既存テスト(`sessionRoutesByFlagAndNeverWritesBeforeApproval`、Package.swiftが
ある場合のオーケストレーター経路)は無変更のまま合格することを確認——Swift Packageの場合の
挙動は一切変えていない。

一時的な単体テスト(実行後`git checkout --`で復元、コミットしていない)で、実際の対象パス
`/Users/yuta/Library/Application Support/Harness/Projects/ShokubutsuMizuyariKanriSuru4`を
`OrchestratedRunSettings.isSwiftPackage(rootPath:)`に渡し、`false`が返ることを直接確認した
(修正の条件が実際の対象に対して正しく働くことの確認)。

## 回帰確認

```
$ swift test --filter OrchestratedEditTests
Test run with 11 tests in 2 suites passed. (既存10 + 新規1)

$ swift test --filter ChatChangeTests
Test run with 13 tests in 1 suite passed. (無変更、chatCodeChangeContextの実装変更が
既存の挙動を壊していないことを確認)

$ swift test(全件)
Test run with 1119 tests in 256 suites passed. (1118 + 新規1、失敗0件)

$ check_architecture.sh
既知2件のまま変更なし。
```

## 5. 新しい候補ビルドの用意(稼働中PID 91191には触れない)

`scripts/build_manual_app.sh`で、修正を含む新しいコミットから、稼働中のアプリとは別の出力先へ
組み立てる(同一bundle IDの二重起動はしない、構造検証まで——実起動スモークは行わない)。
稼働中のPID 91191を再起動・置き換える判断はユーザー/監督に委ねる。

## 6. ヴォコーダーアプリ(タスク4)の対象確認

`~/factory-task1-fix.md`により「4のヴォコーダーはMacアプリ」と確定した。
`eval/real-production-20261228/TASKS.md`のタスク4に明記する(別コミットで反映)。

## 既存指標との分離

本修正・本記録は成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計の
いずれにも混ぜない。合成測定(realistic29以降)は開始していない。`scripts/package_release.sh`・
`harness-remote-phase2-plan.md`・root所有残滓には触れていない。新規App ID・bundle ID・実機
installは一切使用していない。
