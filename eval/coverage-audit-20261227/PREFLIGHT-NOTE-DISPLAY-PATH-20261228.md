# 署名preflightのnote文言: 生成箇所から表示箇所までの実コード追跡(2026-12-28(月))

監督指示への対応。新規bundle ID/App ID作成・実機installは一切行っていない。

## 問い

`ProvisioningProfilePreflight.summary(...).note`(2026-12-27実装)は、`rawLog`に埋め込まれるまでは
確認済みだった(`eval/realistic21-20261227/SIGNING-EVIDENCE-CONSOLIDATION-20261228.md`)。しかし
「`rawLog`止まりでユーザー向けGUIには見えていない」のか、実際に画面まで届いているのかは未確認の
ままだった。今回、生成箇所から表示箇所までを実コードで1行ずつ追い、結論を出した。

## 追跡結果(実コード引用)

1. **生成**: `LocalPhysicalDeviceService.swift:133-136`——`run(rootPath:device:onStage:)`がビルド前に
   `ProvisioningProfilePreflight.summary(...)`を計算し、`signedBuild(...)`へ渡す。
2. **埋め込み**: `LocalPhysicalDeviceService+Build.swift:40-42`——`reason == .provisioningFailed`の
   ときだけ、`rawLog = "[事前診断] " + note + " / " + rawLog`として先頭に付く。
3. **最終エラーへの保持**: 同ファイル56-58行目——リトライが尽きた/打ち切られた時点の`finalError`
   (`.buildFailed(reason, rawLog)`)の`rawLog`に、2.で埋め込んだ文字列がそのまま入っている
   (`enrichedDescription`の履歴trailを追加で連結するのみで、`rawLog`自体は上書きされない)。
4. **`errorDescription`への反映**: `PhysicalDeviceServiceError.swift:112-113`——
   `.buildFailed(reason, rawLog)`の`errorDescription`は`"...\(reason.guidance)" + "(詳細: \(rawLog))"`。
5. **`localizedDescription`が`errorDescription`と一致すること**: 一時テストで実証(後述、確認後に
   元に戻しコミットしていない)——`PhysicalDeviceServiceError`は`LocalizedError`に準拠しており、
   `error.localizedDescription`は`errorDescription`とバイト単位で一致した。
6. **GUI表示経路**: `WorkspaceStore+DeviceChat.swift:58-59`(`runOnDevice`のcatchブロック)——
   `note(DeviceChatWords.failure(error.localizedDescription), to: projectID)`。`DeviceChatWords.failure`
   は「信頼」「ロックされています」の2つの特定文言だけを特別扱いし(どちらもpreflight note文言とは
   無関係で衝突しない)、それ以外は`"iPhone に入れられませんでした。理由: " + message`として**全文を
   そのまま**チャットに書く。
7. **チャットへの反映**: `note(...)`→`say(...)`(`WorkspaceStore+ChatAutopilot.swift:142-144`)→
   `library.updateProject(id) { $0.conversation.append(...) }`——これはGUIがそのまま描画する会話配列
   そのものであり、CLIだけが読む別経路ではない。

## 結論: 既にユーザー向けGUIまで届いていた

`rawLog`から`errorDescription`、`localizedDescription`、チャット会話配列まで、途中で握りつぶされる
箇所も、別の文言に置き換えられる箇所も無い。**「rawLog止まりで見えていない」という懸念は、今回の
追跡では確認されなかった**——6.の`DeviceChatWords.failure`のデフォルト分岐が、既存の表示経路として
preflight noteを含む全文をそのままユーザーのチャットに流していた。**新規UIの大改造はもちろん、
表示経路の修正も不要だった**(見えていないなら直す、という指示の条件に該当しなかった)。

## 確認方法

- 一時的な単体テスト(`PhysicalDeviceInstallLaunchRetryTests.swift`に追記→実行→`git checkout --`で
  復元、コミットしていない)で、`PhysicalDeviceServiceError.buildFailed(.provisioningFailed,
  rawLog:)`の`errorDescription`と`localizedDescription`が完全一致することを直接確認した:
  ```
  PROBE-ERRORDESC:     実機向けビルドを完了できませんでした。...(詳細: [事前診断] テストnote / 元のログ)
  PROBE-LOCALIZEDDESC: 実機向けビルドを完了できませんでした。...(詳細: [事前診断] テストnote / 元のログ)
  ```
- 恒久的な回帰テスト(新規、`Tests/HarnessAppTests/DeviceInstallFailureDisplayTests.swift`)を追加した:
  偽の`PhysicalDeviceProviding`が`provisioningFailed`+preflight note入りの`rawLog`で失敗し、
  `WorkspaceStore.submitDeviceRun()`→`runOnDevice`の実経路を通した結果、プロジェクトのチャット
  会話(`fixture.messages(project.id)`)に実際にnoteの文言が現れることを確認する
  (`aProvisioningFailureCarriesThePreflightNoteAllTheWayIntoTheChatTheUserReads`)。これは「既に
  正しく動いていることを将来も壊さない」ための回帰テストであり、今回新しい表示経路を作ったわけでは
  ない。

## 回帰確認

```
$ swift test
Test run with 1109 tests in 256 suites passed. (1108 + 新規1件)

$ check_architecture.sh
既知2件のまま変更なし(PracticalTaskRunner+AgentLoop.swift, TaskOrchestrator.swift)。
```

## 既存指標との分離

結果は成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計のいずれにも混ぜない。
`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない。Local Factory本体は
起動していない(ビルド・swift testのみ)。新規App ID・bundle ID・実機installは一切使用していない。
