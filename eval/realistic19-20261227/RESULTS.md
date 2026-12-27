# realistic19バッチ: 実地枠(Factory本番経路) 結果(2026-12-27(日))

判定基準・事前登録は`PREREGISTRATION.md`(実行前に固定、変えていない)。**この結果は成功率113/150にも、
realistic16・17・18・Stage結果にも、Glimmerフォールバック集計にも混ぜない。** 別集計として本ファイルに
のみ記録する。

## 実行条件(実績)

- 実行経路: Factoryの本番CLIエントリポイント(`HarnessKernelPilot --practical-new-app` /
  `--practical-repo-task`、GUIアプリ「Local Factory」自体は起動していない)。
- モデル: Qwen4本番構成(`backburner:rem5:...Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf`)。
- 環境変数除去: `eval/realistic19-20261227/run_task_clean_env.sh`を5件全てに適用(ログに
  「stripped 12 vars」を5件全てで確認)。
- 各課題の実行直前に電源AC・100%と`/slots`の`is_processing:false`を確認(5件全て確認済み、Eden等との
  競合は発生しなかった)。
- 実機インストールは、本バッチに限りユーザー承認済み(ペアリング済み物理iPhone 14 Pro、
  UDID `00008120-001469462E58201E`)。シミュレータ・「Local Factory」アプリ自体には一切触れていない。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`には一切触れていない。

## 結果一覧

| id | 種別 | 判定 | ビルド/受け入れテスト | 実機インストール・起動 | 所要時間 |
|---|---|---|---|---|---|
| s-206 | 新規アプリ(メモ帳) | **失敗**(実機レイヤー) | 合格(`finalVerifyPassed:true`) | `error:"launchFailed(nil)"`(インストール済み・起動失敗) | 61.1秒 |
| s-207 | 新規アプリ(家計簿) | **成功** | 合格 | `installed-and-launched` | — |
| s-208 | 新規アプリ(習慣トラッカー) | **失敗**(実機レイヤー) | 合格 | `error:"installFailed(nil)"`(インストール自体が失敗) | — |
| s-209 | 既存改修(TaskBoard検索機能追加) | **成功** | `swift test` 8/8合格(独立再実行で確認) | 対象外(リポジトリ課題) | — |
| s-210 | 既存改修(SyncCache TTLバグ修正) | **成功** | `swift test` 6/6合格(独立再実行で確認) | 対象外(リポジトリ課題) | 57.6秒 |

**集計: 5件中3件成功(s-207・209・210)、2件失敗(s-206・208、いずれも実機レイヤーでの失敗)、偽成功 0件。**

## 判定の詳細(行動確認、Factoryの自己申告だけで判定していない)

### s-206(失敗、実機レイヤー)

`summary.json`: `finalVerifyPassed:true`(ビルド・受け入れテスト5件全て合格)、`editedPaths`は
`NoteStore.swift`(新規)・`ContentView.swift`のみ。コードを直接確認し、`NoteStore`に`save(_:)`・
`load()`が実装され、JSON化した`Data`を`UserDefaults`の`"note.data"`キーに保存する、指示どおりの実装で
あることを確認した。**実機へのインストール自体は成功していた**(`xcrun devicectl device info apps`で
`local.harness.notepad19`の存在を直接確認)が、起動(`devicectl device process launch`)が
`launchFailed(nil)`で失敗した。`PREREGISTRATION.md`の成功条件3(`device.status ==
"installed-and-launched"`)を満たさないため、**失敗**として記録する。

### s-207(成功)

`summary.json`: `error`なし、`finalVerifyPassed:true`、`device.status == "installed-and-launched"`
(実機名は`device.json`相当のフィールドから個人を特定しうる情報のため本ファイルには転記しない)。
コードを直接確認: `ExpenseStore`が`UserDefaults`の`"expense.records"`キーにJSON配列で永続化し、
`add(amount:memo:)`は`amount <= 0`を無視する実装。`ContentView.swift`は一覧画面+追加用シート
(2画面相当)を実装しており、指示文の要求(複数画面・永続化・合計表示)と矛盾しないことを確認した。

### s-208(失敗、実機レイヤー)

`summary.json`: `finalVerifyPassed:true`(ビルド合格)、`editedPaths`は`HabitStore.swift`(新規)・
`ContentView.swift`のみ。`doneSummary`によれば`dateProvider`注入可能な`HabitStore`で
`markDoneToday()`・`currentStreak`を実装(日付注入可能という要求も満たしている)。**今回はインストール
自体(`devicectl device install app`)が`installFailed(nil)`で失敗**し、`device`フィールドが
記録されないまま終了した。`xcrun devicectl device info apps`でも`local.harness.habit19`相当の
エントリは存在しないことを確認した(=実機には一切入らなかった)。

### s-209(成功、独立再実行で確認)

`eval/glimmer-compare-20261227/...`とは独立に、`/tmp/realistic19-work/s-209`で`swift test`を
本報告作成時に**再実行**し、8件全て合格することを確認した(Factoryの自己申告の再現)。
`git diff --stat`で`Sources/TaskBoard/TaskStore.swift`のみが変更されていることを確認
(`Tests/`・`Package.swift`への変更なし、`allowedPrefixesCSV`の外への変更なし)。

### s-210(成功、独立再実行で確認)

同様に`/tmp/realistic19-work/s-210`で`swift test`を再実行し、6件全て合格を確認した。
`git diff --stat`で`Sources/SyncCache/Cache.swift`・`SyncClient.swift`のみが変更されていることを
確認(`Tests/`への変更なし)。

## 失敗の切り分け: モデル起因かハーネス/実機レイヤー起因か(正直な記録)

s-206・s-208はいずれも**モデル自身の作業(ビルド・受け入れテスト)は合格しており、失敗は実機への
インストール・起動という、Factoryのモデル呼び出しより後段のレイヤーで発生した**。根拠:

- 両課題とも`finalVerifyPassed:true`であり、`editedPaths`はモデルが編集すべき範囲(アプリ本体の
  Swiftファイル)に限られていた。
- 実機の接続状態を`xcrun devicectl list devices`で確認したところ、s-206実行時から s-208実行時までの
  間に`State`が`available (paired)`→`connected`へ変化しており、実機側の接続状態が実行ごとに
  揺らいでいたことを直接確認した(ペアリング済み物理iPhoneの接続安定性に起因する可能性が高い)。
- `installFailed`/`launchFailed`はいずれも`LocalPhysicalDeviceService.swift`内の
  `devicectl device install/launch`コマンドの終了コード非0から来ており、`reason`はどちらも
  `nil`(「ロック中」等の既知パターンにも一致しなかった)——実機側の一時的な状態に起因する可能性が高く、
  ハーネス側のロジック(リトライなし・1課題1回のみの方針どおり)やモデルの実装に欠陥がある証拠は
  見つからなかった。
- したがって、**「決定的な特殊ケース分岐」を今回のために追加することはしない**(監督指示どおり)。
  汎用経路(`LocalPhysicalDeviceService`)自体に、再現性のある欠陥があるという証拠は無い
  (1課題1回の方針のため、同一課題でのリトライによる再現性確認はしていない——単発観測であり、
  「実機レイヤーは不安定だ」という一般化はしない)。

## FALLBACK-CRITERIA.mdとの照合

`eval/glimmer-compare-20261227/FALLBACK-CRITERIA.md`の確定失敗定義(`testsPassed==false`相当かつ
`proposalRepair`相当の修復を試みても収束しない)は、AgentLoopの検証(ビルド・テスト)が失敗した場合を
想定している。s-206・s-208は**どちらもAgentLoopの検証自体は合格しており**、失敗は検証の後段(実機
インストール・起動)で発生した——これはGlimmerへのモデル切り替えで解決する性質の失敗ではない
(モデルの実装自体は正しかった)。したがって**この2件は確定失敗の定義に一致しない**と判断し、
Glimmerフォールバックの対象にはしなかった。フォールバックの累計標本数は変わらずn=1(s-180)のままである。

## 後片付け(証拠を残した上で実施済み)

- 実機にインストールされていた`Notepad19`(`local.harness.notepad19`)・`ExpenseLog19`
  (`local.harness.expenselog19`)は、`xcrun devicectl device uninstall app`で削除し、
  `xcrun devicectl device info apps`で両方とも実機から消えたことを確認した。`Habit19`は
  インストール自体が失敗していたため削除対象ではなかった。
- `/tmp/realistic19-apps/`配下のスキャフォールド・証拠ディレクトリ、`/tmp/realistic19-work/`配下の
  作業用コピーは、各`summary.json`の内容を本ファイルへ転記した後に`rm -rf`で削除した。
- `eval/realistic19-20261227/`配下(fixtures・instructions・acceptance・verify・PREREGISTRATION.md・
  run_task_clean_env.sh)は削除していない。

## 証拠

- 5件全ての`summary.json`を実行直後に直接確認した(本ファイルの記述の出典。削除前に`/tmp/s20N-summary.json`
  へ複製して転記、作業用コピーのためリポジトリにはコミットしない)。
- s-209・s-210は`/tmp/realistic19-work/`で`swift test`を独立に再実行し、Factoryの自己申告を再現確認した。
- s-207は実機インストール後のコード(`ExpenseStore.swift`・`ContentView.swift`)を直接読み、指示文との
  整合を確認した。
- s-206・s-208の実機レイヤー失敗は`xcrun devicectl list devices`・`xcrun devicectl device info apps`で
  実機の状態を直接確認した上で記録した。
- 後片付け(実機アンインストール2件・一時ディレクトリ削除)を実施し、`xcrun devicectl device info apps`で
  削除完了を確認した。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`の変更なし(`git status`で確認)。
