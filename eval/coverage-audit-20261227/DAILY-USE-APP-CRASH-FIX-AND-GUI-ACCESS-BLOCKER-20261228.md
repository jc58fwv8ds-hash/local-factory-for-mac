# 普段使い版Harness.app起動時クラッシュの発見・修正と、GUI確認手段の網羅的検証(2026-12-28(月)07:0x JST)

ユーザー承認(「起動確認と実使用パイロットを始めてください」)に基づき実行。
`scripts/package_release.sh`・`harness-remote-phase2-plan.md`・root所有残滓には触れていない。
新規bundle ID/App ID作成・実機installは行っていない。

## 1. 既存インスタンスとの競合確認(開始前、問題なし)

```
$ ps aux | grep -i harness          → (該当なし)
$ osascript -e 'tell application "System Events" to (name of processes)' | grep -i harness → (該当なし)
$ lsappinfo list | grep -i "harness\|creation-studio" → (該当なし)
```
起動前に同bundle ID(`local.harness.creation-studio`)の既存インスタンスが無いことを確認済み。

## 2. 起動したところ、実際にクラッシュした(重大な発見)

`outputs/Harness-manual-main-ba5469d.app`を`open`で起動した**最初の2回**、プロセスは`ps aux`に
一切現れず(即座に終了)、`~/Library/Logs/DiagnosticReports/`に同時刻のクラッシュログが生成された:

```
Harness-2026-12-28-070717.ips
Harness-2026-12-28-070725.ips
```

クラッシュの実体(`.ips`の`threads`から該当スレッドのframes抜粋):

```
_assertionFailure(...)
closure #1 in variable initialization expression of static NSBundle.module  (resource_bundle_accessor.swift:44)
one-time initialization function for module                                 (resource_bundle_accessor.swift:9)
NSBundle.module.unsafeMutableAddressor                                       (resource_bundle_accessor.swift:9)
static Qwen3TTSMLXConfiguration.managed()                                    (Qwen3TTSMLXConfiguration.swift:65)
default argument 0 of Qwen3TTSMLXAdapter.init(...)                           (Qwen3TTSMLXAdapter.swift:64)
default argument 0 of VoiceEngineStore.init(...)                             (VoiceEngineStore.swift)
WorkspaceStore.init(...)                                                     (WorkspaceStore.swift:188)
HarnessApp.init()                                                            (HarnessApp.swift:11)
```

**原因**: SwiftPMが生成する`Bundle.module`アクセサ(`resource_bundle_accessor.swift`)は、実行体と
同じ場所に`Harness_HarnessApp.bundle`が無いと`fatalError`(`_assertionFailure`)で即終了する。
今回の手組み`.app`は`Sources/HarnessApp/Resources/`配下のファイルだけを`Contents/Resources/`へ
コピーしており、**`.build/debug/Harness_HarnessApp.bundle`自体を同梱していなかった**。
`HarnessApp.init()`→`WorkspaceStore.init`→`VoiceEngineStore.init`→`Qwen3TTSMLXAdapter.init`→
`Qwen3TTSMLXConfiguration.managed()`という、**アプリ起動の最初期**(ウィンドウが開く前)の経路で
必ず`Bundle.module`を読むため、欠落は致命的かつ再現性100%(2/2回とも同一クラッシュ)だった。

### 訂正: これまでの手組み.app 2件も同じ欠陥を持つ

```
$ find outputs/Harness-manual-harness-remote-phase2-e7a0b9b.app outputs/Harness-manual-origin-main-d1d6ad1.app -iname "*.bundle"
(該当なし)
```

`outputs/Harness-manual-harness-remote-phase2-e7a0b9b.app`・
`outputs/Harness-manual-origin-main-d1d6ad1.app`も同じ組み立て手順で作られており、
**どちらも`Harness_HarnessApp.bundle`を欠いているため、起動すれば同じ理由でクラッシュする**。
これは`MAIN-AND-DAILY-USE-REFLECTION-20261228.md`等、過去の文書が「起動確認は未実施」と
正直に記録していたこと自体は正しかったが、**実際に起動してみて初めて判明した具体的な欠陥**
であり、今回の記録として追記する(過去の文書本体は書き換えず、本ファイルで訂正を明記する)。

## 3. 修正と再起動(成功)

```
$ cp -R .build/debug/Harness_HarnessApp.bundle outputs/Harness-manual-main-ba5469d.app/Contents/Resources/
$ open outputs/Harness-manual-main-ba5469d.app
$ sleep 4 && ps aux | grep Harness-manual-main-ba5469d
yuta  91191 ... /Users/yuta/Tools/local-factory-for-mac/outputs/Harness-manual-main-ba5469d.app/Contents/MacOS/Harness
```
3回目の起動でプロセスが生存し続けることを確認(新しいクラッシュログも生成されなかった)。
その後の確認時点で**経過時間10分53秒、クラッシュ無し**(`ps -p 91191 -o pid,etime,command`)——
プロセスレベルでの起動成功を確認済み。

## 4. 実画面での確認・パイロット本体の実行: 試した経路・証拠・結論(未達成)

ユーザー指示により、「権限が無い」という主張を推測で済ませず、試した経路を全て証拠付きで
列挙する。

| 経路 | コマンド | 結果(生出力) |
|---|---|---|
| `screencapture`(素の全画面) | `screencapture /tmp/sc-test1.png` | `could not create image from display`、exit=1、ファイル生成なし |
| `screencapture -x -D1`(音無し・ディスプレイ指定) | `screencapture -x -D1 /tmp/sc-test2.png` | 同上 |
| `screencapture -l<windowid>`(ウィンドウ指定) | `screencapture -l1 /tmp/sc-test3.png` | `could not create image from window`、exit=1 |
| `screencapture -T 0` | `screencapture -x -T 0 /tmp/sc-test-final.png` | `could not create image from display`、exit=1 |
| `osascript`+System Events(プロセス一覧) | `tell application "System Events" to get name of every process` | `補助装置へのアクセスが無効になっています。(-1728)` |
| `osascript`+System Events(PID指定ウィンドウ取得) | `tell application "System Events" to get name of every window of (first process whose unix id is 91191)` | 同種のエラー(`-25211`) |
| `launchctl asuser 501 <cmd>`(GUIセッションへの切替) | `launchctl asuser 501 /usr/sbin/screencapture ...`・`launchctl asuser 501 osascript ...` | **`Could not switch to audit session 0x1bda6: 1: Operation not permitted`** |
| TCC.db直接確認(読み取りのみ、診断目的) | `sqlite3 ~/Library/.../TCC.db "SELECT ..."` | `unable to open database file`(保護されており開けない) |
| セッション種別確認 | `launchctl managername` | `Background`(GUIのAquaセッションではない) |
| 実在するGUIセッションの確認 | `launchctl print gui/501` | `session = Aqua`・`creator = loginwindow[28897]`——**実在する正常なGUIセッションがこのMac上で稼働中**であることは確認できた。問題は私の実行プロセス側がそこへ接続できないこと。 |
| 代替自動化CLI(`cliclick`・`hammerspoon`・`yabai`・`skhd`) | `which <各コマンド>` | いずれも未インストール |
| リモート画面共有(VNC)経由 | `launchctl list \| grep screensharing`・`nc -z 127.0.0.1 5900` | Screen Sharing関連サービスはリストに載るがPID無し(非稼働)、5900番ポートは閉じている。`vncviewer`等のクライアントも未インストール。 |

### 結論: TCCのチェックボックス不足ではなく、セッション分離が根本原因

`launchctl asuser`での明示的なセッション切替が**`Operation not permitted`**で拒否された事実が
決定的な証拠——これはmacOSの監査セッション(audit session)レベルの分離であり、「システム設定で
画面収録・アクセシビリティを許可する」という通常のTCC権限付与では解決しない種類の制約である
可能性が高い(このBashツールの実行プロセスは`Background`型launchdセッションで動作しており、
実在する`Aqua`セッション(`gui/501`、loginwindowが作成、現在も稼働中)へそもそも接続できない)。
したがって、「画面収録権限が無い」という最初の主張は、**今回の網羅的な再試行によって、より具体的で
検証可能な形(audit session切替がOS拒否された)に置き換わった**——元の主張を事実として確定済み
のまま残さず、本節の生出力で裏付けた。

**ユーザーが「Eden経由のGUI操作が成立した前例がある」と述べた経路**については、今回の調査では
その具体的な仕組み(別のmacOSユーザーセッション、画面共有、専用のアクセシビリティ権限を持つ
別プロセス等)を特定できていない——このセッション(Claude Code本体のBashツール実行環境)から
到達できる経路としては、上表に挙げた全てを試し、いずれも同じ壁(セッション分離)に当たった。

## 5. 現状(起動中のプロセスを維持)

`outputs/Harness-manual-main-ba5469d.app`のプロセス(PID 91191)は**稼働中のまま維持している**
(強制終了していない)。ユーザー/Eden側が実機の画面を直接確認・操作できる状態にある。

## 6. パイロット本体(instructions/01〜03)の実施状況: 未実施

上記の理由により、`CHECKLIST.md`に沿った依頼文の入力・完了報告の確認・`CRITERIA.md`での判定は、
**本セッションからは実施できていない**。偽の実施結果を記録することはしていない。

## 既存指標との分離

本記録は新しい測定(113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計)ではない。
`scripts/package_release.sh`・`harness-remote-phase2-plan.md`・root所有残滓には触れていない。
新規bundle ID・App ID・実機installは使用していない。単発の試行結果を過度に一般化せず、
GUI操作の可否についての結論は「このセッションの実行環境からは」という範囲に限定している。
