# 5件の内訳(2026-12-28(月)、ユーザー承認済みの割合: 既存2件+新規3件)

依頼文そのもの(自然な書式)は、実行時にユーザー/監督の本当の必要に合わせて決めること。
ここに書く依頼文例は**ドラフト**であり、固定の正解ではない——実行前に確認・差し替えてよい。

## 既存プロジェクトの実改修(2件)

### 1. ShokubutsuMizuyariKanriSuru4(植物の水やり管理アプリ、実物)

- 場所: `/Users/yuta/Library/Application Support/Harness/Projects/ShokubutsuMizuyariKanriSuru4`
- 対象: iPhone、SwiftData使用。`ContentView.swift`(一覧・追加・削除)・`Plant`モデル
  (`lastWatered`・`daysLeft`等)・`DesignSystem.swift`・`RemoteSession.swift`/`RemoteProtocol.swift`
  (14字幕アプリ等と同様のリモート接続らしき仕組み)で構成。
- 安全確認: `git init`+baseline commit `a6d91bf`実施済み(内容変更なし)。
- 依頼文ドラフト(例、要確認・差し替え可): 「水やりがもうすぐ必要な植物を、リストの中で分かる
  ように色を変えてほしい。」

### 2. PersonalMemory(実物)

- 場所: `/Users/yuta/Tools/PersonalMemory`
- 対象: Apple Watch・iPhone・macOS。
- 安全確認: `git init`+baseline commit `9a0258a`実施済み(内容変更なし)。
- 依頼文ドラフト: (本セッションではコード内容を詳しく読んでいない——実行前に、ユーザー自身の
  本当に直したい点・足したい点を自然な言い回しで決めること。)

### 訂正記録: 当初候補の`mojisu`/`mojisu2`は対象から除外

`workspace.json`記載のソースパス(`/Users/yuta/Projects/mojisu-src`・`mojisu-src2`)が実在せず
(`find`で確認済み、`/Users/yuta/Projects`自体が空)、安全に実改修できる状態ではないため除外した。

## 新規小アプリ制作(3件)

Harnessの「新規プロジェクト」から、一行程度の自然な依頼文で立ち上げる。どんなアプリを作るかは
ユーザーの本当の必要に合わせて実行時に決めること。ここでは**枠(3件分)**のみ確保する——実行前に
以下のプレースホルダーを具体的な依頼文に差し替えること:

### 3. 新規小アプリ(1件目) — (依頼文は実行時に決定)

### 4. 新規小アプリ(2件目) — (依頼文は実行時に決定)

### 5. 新規小アプリ(3件目) — (依頼文は実行時に決定)

新規プロジェクトは作成直後にgitが自動初期化されない(`Sources/HarnessApp/*.swift`・
`Sources/HarnessCore/*.swift`に`git init`の呼び出しが無いことを確認済み)——`CHECKLIST.md`の
手順どおり、作成直後にgit初期化+baseline commitを行ってから依頼を進めること。

## 判定基準・記録

`CRITERIA.md`・`records/`参照。
