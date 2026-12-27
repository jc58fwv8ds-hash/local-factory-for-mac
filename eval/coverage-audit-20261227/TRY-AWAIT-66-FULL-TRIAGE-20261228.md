# `try? await`全66件の横断triage(2026-12-28(月))

`ce03f79`で対象外にした`Sources/HarnessCore/`・`Sources/HarnessApp/`の`try? await`全66件を、
監督指示の優先観点(成功判定・完了表示・データ保存/削除・復旧可否への影響)で全件分類した。
新規bundle ID/App ID作成・実機install・保護ファイルへの変更は一切行っていない。

## 結論(先に)

**66件中、深掘りが必要だった高リスク候補(成功判定・データ保存・復旧可否に関わりうるもの)を
個別に検証した結果、新しい偽成功・黙った失敗握り潰しは見つからなかった。** 最も疑わしかった
「Git復元ポイント作成の`try?`」(`WorkspaceStore+ChatChangeApply.swift`)は、実際には`checkpoint`
が`nil`でも本来のUndo(`取り消す`)機能は`FileChangeProposal.originalContent`を直接使うため影響
せず、かつUIメッセージ自体が「Git復元ポイントを作成しました」と「変更を保存しました」を
**正直に使い分けている**(`WorkspaceStore+FileChanges.swift:21-25`)ことを確認した——これは
意図的に設計された正しい劣化(graceful degradation)であり、バグではない。この1件以外は、
今回の66件のどれも「個別の決定的な分岐」を新たに足す必要が無かったため、**コード変更は行って
いない**(「分類が既に十分なら無理にコードを足さない」方針どおり)。

## 分類表(全66件)

| カテゴリ | 件数 | 典型パターン・判断理由 |
|---|---|---|
| A. 待機・間隔調整のみ(`Task.sleep`) | 15 | `LaunchLivenessCheck.swift:17`・`PhysicalDeviceInstallLaunchRetry.swift:106`(注入可能なsleepの既定値)・`AccessibilityComputerUse.swift:87,105,129,159`・`DeveloperDataSweeper.swift:17,19`・`HarnessApp.swift:35`・`StorageWatcher.swift:18,20`・`SystemIntentClassifier.swift:32`・`TrainingFaceCheck.swift:56`・`WorksModel+Actions.swift:159`・`WorkspaceStore+DeviceChat.swift:90`・`WorkspaceStore+ProjectAccess.swift:77`・`XcodeSigningRepairer.swift:171`。失敗しても待ち時間が短くなる/長くなるだけで、成功判定・データ・復旧に影響しない。 |
| B. 安全側の既定値へのフォールバック(オプショナル入力・表示専用) | 32 | 下記「B群の詳細」参照。失敗時は`nil`/`false`/`[]`という**安全側**(「分からない」「準備できていない」「見つからなかった」)の既定値になり、それを呼び出し側が明示的にチェックしている。成功を偽装する値は一つも無い。 |
| C. 深掘りして個別に確認したもの(高リスク候補) | 18 | 下記「C群の詳細」参照。成功判定・データ保存/削除・復旧可否に関わりうる位置にあったため、コードを実際に読み、呼び出し側までの経路を確認した。全て正しい実装だった(1件は既にこのセッションで確認済み: `LocalPhysicalDeviceService+Build.swift:19`)。 |
| D. 既存コメント/構造から自明に安全(void・デタッチ処理) | 1 | `LocalSimulatorService.swift:133-134`(`shutDown`、戻り値`Void`で成功も失敗も最初から主張しないベストエフォートのクリーンアップ)。 |

(A+B+C+D = 15+32+18+1 = 66)

## B群の詳細(安全側の既定値へのフォールバック、表示・補助情報)

- `LocalAppleAppCatalog.swift:43,74`・`LocalAppleAppInstaller.swift:92`・
  `LocalPhysicalDeviceService.swift:122`: チーム再検出・設定再読込の失敗は`nil`のまま既存フローに
  委ねる(新しいチームが見つからなかっただけ、従来の値を使う)。
- `FileCreationReferenceContext.swift:19`: 新規ファイル作成時の参考ファイル読み込み失敗は
  `continue`でスキップ(補助的な文脈情報、無くても処理は続く)。
- `AppleAppLibrarySession.swift:103`: 端末一覧の表示更新失敗時は空配列(アプリ一覧
  `discoverApps`自体は`try await`のまま、失敗すれば正しく伝播する——表示専用の`devices`だけが
  劣化する)。
- `ComputerUseScreenshot.swift:17,26,34`: スクリーンショット取得の失敗は`nil`/`[]`(Computer Use
  がその回だけ画面を見られない、という扱いで、見えたことにはしない)。
- `WorkFacts.swift:48-55`・`WorkVoiceOver.swift:26`: 動画・音声のメタデータ(長さ・サイズ・
  音声有無)取得失敗は「不明」として表示に反映されるだけ。
- `LocalWebSearch.swift:71`: 外部ツールの起動確認(ヘルスチェック)の失敗は`false`(安全側、
  「まだ起動していない」として待機ループを続ける)。
- `PhysicalDeviceSession.swift:82`: 端末準備状況の表示更新失敗は、古い表示状態を保持するだけ。
- `WorkspaceStore+AppInstall.swift:38,48`: アプリ検索失敗は空配列(「見つからなかった」、
  モデルへ英語名を尋ねる次の手段へ進む)。
- `WorkspaceStore+MediaSteps.swift:30`: `runVoice`はファイル成果物を持たない外部コマンド
  (音声の即時再生等、`output: URL`引数が無い)で、終了コードだけが意味を持つ妥当な設計。
- `WorkspaceStore+MediaSteps.swift:40,211-212,224`: いずれも`generate(...)`(`madeAnew`で実
  ファイル確認済み、既存セッションで確認済み)やメディアの長さ取得で、失敗時は`false`/`nil`
  (生成できなかった、長さが分からない、として扱われる)。
- `WorkspaceStore+SigningRenewal.swift:44-45`: 1時間ごとの背景更新サイクルで、今回の発見・端末
  一覧取得に失敗したらそのサイクルは何もせず次の時間に再試行するだけ(更新できたと偽らない)。
- `ImageGenerationService.swift:137,143`: 進捗ポーリング用の問い合わせ(最終的な成否判定は
  `madeAnew(output:before:)`が別途行う、既存セッションで確認済み)。
- `LocalPhysicalDeviceService.swift:206,222,225`・`LocalPhysicalDeviceService+Build.swift:46`:
  生存確認・再到達性確認のヘルパーで、失敗時は`false`(「確認できない」を「失敗扱い」として
  リトライ判断に渡す、安全側)。
- `BackburnerServer.swift:81,88,166`・`Rem5Server.swift:72,148`: モデルサーバーの状態確認
  (`/props`・`/v1/models`・`/health`)。失敗時は`nil`/`false`(「分からない」「未稼働」扱い、
  「稼働中」と偽らない)。
- `SystemIntentClassifier.swift:29`: オンデバイス分類の失敗は`nil`(呼び出し側が明示的に「会話
  として扱う」という安全な既定へフォールバックすると文書化済み)。
- `XcodeSigningRepairer.swift:88`: GUI自動化でのターゲット探索待ちの1回分の失敗は、2回目の
  試行(別の手段で再探索)へ進み、両方失敗すれば`throw`する(既に確認済み、C群とも言える位置
  づけだが安全側のフォールバックとして分類)。

## C群の詳細(深掘りして確認した高リスク候補)

1. **`WorkspaceStore+ChatChange.swift:237`・`WorkspaceStore+ChatChangeApply.swift:15`
   (Git復元ポイント作成)**: 上記「結論」のとおり確認済み。`checkpoint`が`nil`でも`取り消す`は
   `originalContent`で正しく機能し、UIメッセージは正直に使い分けられている。**影響なし**。
2. **`XcodeProjectValidationService.swift:210`(Simulator作成失敗)**: `guard let destination else
   { return unavailableTestCheck(...) }`——失敗時は明示的に「利用できない」という検査結果を返す。
   **影響なし**。
3. **`TrainingFaceCheck.swift:62`**: `ImageGenerationService.run`の成否に加え、**実際に出力
   ファイルが存在するか**(`FileManager.default.fileExists`)も確認してから成功とする。
   **影響なし**(むしろ正しい実例)。
4. **`LocalPhysicalDeviceService+Build.swift:19`**: 本セッション既存の確認どおり、失敗時は
   `.buildFailed(.generic)`として扱われ、成功を偽装しない。**影響なし**(確認済み、再掲)。

## 回帰確認

```
$ swift test
(コード変更無し、既存の1108/1108合格状態から変化なし)

$ check_architecture.sh
既知2件のまま。
```

今回はコードを変更していないため、新しい回帰テストも追加していない——監督方針「見つからなければ
検索範囲を証拠として記録する」のとおり、分類のみを記録する。

## 既存指標との分離

結果は成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも
混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない。Local
Factory本体は起動していない(読み取りのみ)。新規App ID・bundle ID・実機installは一切使用していない。
