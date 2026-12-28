# instructions/01の書き込み先はどう決まるか: 実コード根拠と正確な操作手順(2026-12-28(月))

監督からの前提確認への回答。パイロット入力の**前に**必ず確認すること。

## 書き込み先を決める実コード(唯一の判定箇所)

`Sources/HarnessApp/WorkspaceStore+ChatChange.swift:74-80`:

```swift
var chatCodeChangeContext: (service: any OrchestratedEditing, root: String, model: ModelSelection)? {
    guard workspaceMode == .code, let service = chatOrchestratorOverride ?? OrchestratedRunSettings().service,
          let root = library.selectedRecord?.sourceLocation,
          FileManager.default.fileExists(atPath: URL(fileURLWithPath: root).appendingPathComponent("Package.swift").path),
          let model = (project.selectedModel ?? WorkspaceStore.automaticModel), model.runtime == .ollama || model.runtime == .backburner else { return nil }
    return (service, root, model)
}
```

**書き込み先(`root`)は、依頼文の内容とは無関係に、送信した瞬間の`library.selectedRecord?.sourceLocation`
(=サイドバーで現在選択されているプロジェクトのフォルダ)で決まる。** これは計算プロパティで、
送信のたびに**その時点の選択状態**を読み直す(`WorkspaceStore+InstructionSubmission.swift:67-70`
の`submitChatCodeChange`経由で呼ばれる)。

`library.selectedRecord`自体の定義(`Sources/HarnessCore/ProjectLibrary.swift:97-99`):

```swift
public var selectedRecord: ProjectRecord? {
    guard let selectedProjectID else { return nil }
    return records.first { $0.id == selectedProjectID && $0.lifecycle == .active }
}
```

## `/tmp/trial-notes-20261228-01`を対象にする正確な操作手順

1. **「コード」タブであること**(`workspaceMode == .code`、上記guardの最初の条件)。現在「チャット01」
   を表示中なら、画面上部のCHAT/CODE切り替えで「コード」(CODE)側へ切り替える。
2. 「PROJECTS」内の**「既存フォルダを追加」**ボタン(`Sources/HarnessApp/Views/ProjectLibraryView.swift:55`)
   を押し、ファイル選択ダイアログで`/tmp/trial-notes-20261228-01`を選ぶ。
3. これはこれまで一度も登録していない新規パスなので、`store.importProject(at: url)`
   (`WorkspaceStore+Projects.swift:38-66`)内で`library.sourceRecord(at: url)`が`nil`となり、
   **新規プロジェクトとして作成**される(`createProject(sourceLocation: url.path, origin: .imported)`)。
4. `createProject`→`library.add(record)`は**`select: true`が既定**(`ProjectLibrary.swift:101-104`)
   なので、**この新規レコードが即座に`selectedProjectID`になる**——つまりこの操作だけで
   「ShokubutsuMizuyariKanriSuru4」から選択が切り替わり、以後の書き込み先は
   `/tmp/trial-notes-20261228-01`になる。
5. **実画面で確認**: 画面上部のプロジェクト名表示が、インポートしたフォルダ名由来の名前
   (`url.lastPathComponent`、通常`trial-notes-20261228-01`)に変わっていることを目で確認する。
   「ShokubutsuMizuyariKanriSuru4」の表示のままであれば、まだ切り替わっていない。
6. 確認できたら、`instructions/01-natural-primary.txt`の内容をメッセージ欄に入力し、送るボタンを
   押す。この時点で`chatCodeChangeContext`が再計算され、`root`が`/tmp/trial-notes-20261228-01`で
   あることが保証される。

## 既存プロジェクトを誤って変更する経路(明示)

**手順2〜5を省略し、「ShokubutsuMizuyariKanriSuru4」が選択されたままinstructions/01を入力・送信
すると、`chatCodeChangeContext`の`root`はそのまま`ShokubutsuMizuyariKanriSuru4`の実フォルダに
なり、依頼文の内容に応じて実際にそのプロジェクトのソースが変更されてしまう。** これは依頼文の
文面やパイロットの意図とは無関係に、**送信時点でどのプロジェクトが選択されているか**だけで
決まる——これが唯一かつ最大の誤操作経路であり、実コード(上記2箇所)で確認済み。

### 補足: 「チャット」タブのままだと何も起きない(誤変更ではなく、何も進まない)

もし手順1を飛ばし「チャット01」タブのまま送信すると、`workspaceMode == .code`を満たさないため
`chatCodeChangeContext`は`nil`になり、コード変更としては扱われず、通常の会話メッセージとして
現在選択中のチャットに送られるだけになる(どちらのプロジェクトのコードも変更されない)——
これは誤変更ではなく「意図した動作が起きない」という別種の失敗であることを明記しておく。

## 追記(パイロット実施後の事実確認、2026-12-28)

上記手順で例に使った`/tmp/trial-notes-20261228-01`は、実際のパイロットでは「既存フォルダを
追加」のファイル選択ダイアログから選べなかった(macOSの通常のファイル選択UIでは`/tmp`が
隠しディレクトリ扱いになるため)。実際には`~/trial-notes-20261228-01`・`~/trial-notes-20261228-02`
(ホームディレクトリ配下)へ複製したものを使った——書き込み先決定の仕組み自体
(`chatCodeChangeContext`の`root = library.selectedRecord?.sourceLocation`)はパスに依存しない
ため、この違いは上記の手順・リスクの説明には影響しない。結果は`records/20261228-01.md`・
`records/20261228-02.md`参照。

## 既存指標との分離

本文書は新しい測定ではない。成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック
集計のいずれにも混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`・root
所有残滓には触れていない。
