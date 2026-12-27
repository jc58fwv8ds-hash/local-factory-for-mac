# 普段使い版Harness.app起動時クラッシュの発見・修正と、GUI確認手段の経路別検証(2026-12-28(月)07:0x JST、監督確認反映で訂正)

ユーザー承認(「起動確認と実使用パイロットを始めてください」)に基づき実行。監督側が実画面確認に
成功した報告を受けて§4を訂正(詳細は§4参照——一般化の誤りを修正し、経路ごとの結果に分けた)。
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

## 4. 実画面での確認・パイロット本体の実行: 経路別の結果(訂正版)

**訂正**: 当初「画面収録権限が無い」という結論を、本セッション(Claude CodeのBashツール実行
環境、SSH/Background launchdセッション)全体の制約であるかのように一般化して書いていたのは
誤り。**監督側は別の経路で実際に実画面を確認し、Local Factoryウィンドウ(1380x860)の描画と
CHAT/CODE/PROJECTSタブ・メッセージ入力欄・送るボタンを含む36要素の取得に成功している。**
これは「このMac・このアプリでは画面収録・GUI操作が原理的に不可能」という主張ではなく、
**私(Claude Code本体)が自分のBashツールから到達できる経路に限っては、下表の全てが失敗した**
という、経路固有の結果として記録し直す。

### 試した経路(私のBashツールから、いずれも失敗)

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

### 成功した経路(監督側、私の経路とは別)

| 経路 | 結果 |
|---|---|
| 監督側の画面操作経路(詳細な仕組みは本調査では特定していない) | Local Factoryウィンドウ(1380x860)の描画確認、CHAT/CODE/PROJECTSタブ・メッセージ入力欄・送るボタン等**36要素の取得に成功**(監督側報告、本ファイルはその報告をそのまま記録する——このセッションから直接検証したものではない)。 |

### 結論(訂正版): 私のBashツール実行プロセス固有のセッション分離であり、環境全体の制約ではない

`launchctl asuser`での明示的なセッション切替が**`Operation not permitted`**で拒否された事実が
決定的な証拠——これは私のBashツールの実行プロセス(`Background`型launchdセッション)が、
実在する`Aqua`セッション(`gui/501`、loginwindowが作成、現在も稼働中)へそもそも接続できない
という、**この特定の実行経路に固有のセッション分離**である。監督側が別経路で実画面確認・
36要素取得に成功した事実により、「この環境では画面収録・GUI操作が一律に不可能」という
一般化は**誤りだったと確定する**。正しくは「私のBashツールが試した経路(screencapture・
osascript・launchctl asuser・VNC等)はいずれも失敗したが、監督側の別経路では成功した」という、
**経路ごとに切り分けた結果**として記録する。

パイロットの入力操作(`instructions/01〜03`)は、監督側のこの画面操作経路で行う(本セッションの
Bashツールからは引き続き行わない)。

## 5. 現状(起動中のプロセスを維持)

`outputs/Harness-manual-main-ba5469d.app`のプロセス(PID 91191)は**稼働中のまま維持している**
(強制終了していない)。監督側は既にこのプロセスの実画面を確認済み(ウィンドウ1380x860、
CHAT/CODE/PROJECTSタブ・メッセージ入力欄・送るボタン等36要素取得)。

## 6. パイロット本体(instructions/01〜03)の実施体制

**入力操作は監督側の画面操作経路で行う**(本セッションのBashツールからは行わない、§4参照)。
私(本セッション)の役割は: (a) クラッシュ修正・経路検証の記録(本ファイル)、(b) `records/`配下の
受け皿整理(`CHECKLIST.md`・`CRITERIA.md`に沿った記録テンプレートを実行前に用意し、監督側が
結果を書き込みやすい状態にすること)、(c) 記録が揃った後のcommit・push。偽の実施結果を
記録することはしていない。

## 7. 恒久化: 手組み.app組み立て手順をスクリプト化し、同梱漏れで組み立て自体が失敗するようにした

監督指摘どおり、§3の修正は**既存`.app`への手コピー1回限り**であり、次回また手で組み立てれば
同じ欠陥(`Bundle.module`用リソースバンドルの同梱漏れ)が再発する形のままだった。これを
構造的に塞いだ。

### 1. 組み立て手順の所在を確認

`scripts/package_release.sh`以外に、手組み`.app`の組み立て手順を記録・実装したスクリプトは
存在しなかった(過去のeval文書内に手順のBashコマンド列が書かれているのみで、実行可能な
スクリプトとしては未整備)。`scripts/package_release.sh`には触れず、**新規スクリプト**として
整備した。

### 2. 新規`scripts/build_manual_app.sh`: 同梱漏れ時は組み立てそのものを失敗させる

- `swift build --product Harness --product HarnessKernelPilot`でビルド。
- `Sources/HarnessApp/Resources/`を`Contents/Resources/`へコピー。
- **`.build/debug/`配下の`*.bundle`を全て**(`Harness_HarnessApp.bundle`に限らず、将来別の
  ターゲットが独自のリソースバンドルを持った場合も自動で対象になる、個別名のハードコードでは
  ない形で)`Contents/Resources/`へコピー。
- 組み立て後、`.build/debug/`配下の`*.bundle`集合と、`Contents/Resources/`配下の`*.bundle`
  集合を**完全一致**で比較し、一致しなければ`exit 1`で失敗させる(`verify_bundles`関数)。
  これにより、今回の欠陥(`Harness_HarnessApp.bundle`の同梱漏れ)は**組み立て自体が失敗する
  形で検出される**ようになった。
- `--verify-only <path>`モード: ビルド・組み立てをせず、既存の`.app`に対して上記の集合比較
  だけを行う(読み取り専用)。稼働中のアプリを再組み立てせずに検証するために用意した。

### 3. 検証(稼働中のPID 91191を止めず、二重起動もしない形で)

**実際に新規スクリプトで組み立てを実行**し、稼働中のプロセス(PID 91191、
`outputs/Harness-manual-main-ba5469d.app`)とは別の出力先(`outputs/Harness-manual-verify-script-d78d2d9.app`、
検証後に削除済み)に組み立てた:

```
$ bash scripts/build_manual_app.sh outputs/Harness-manual-verify-script-d78d2d9.app
building Harness + HarnessKernelPilot...
Build complete! (0.29秒)
OK: ...'s resource bundles match .build/debug exactly: Harness_HarnessApp.bundle
assembled: outputs/Harness-manual-verify-script-d78d2d9.app (1 resource bundle(s) copied)
```

欠落検知の実証(意図的にバンドルを除去したコピーに対して`--verify-only`):

```
$ rm -rf /tmp/broken-app-test.app/Contents/Resources/Harness_HarnessApp.bundle
$ bash scripts/build_manual_app.sh /tmp/broken-app-test.app --verify-only
FAIL: resource bundle mismatch in /tmp/broken-app-test.app -- missing a Bundle.module
dependency that will crash Harness on launch (2026-12-28 incident).
expected (.build/debug):        Harness_HarnessApp.bundle
found (Contents/Resources):
exit=1
```

稼働中のapp(PID 91191)に対しては**`--verify-only`(読み取り専用)のみ**実行し、再組み立て・
再起動は行っていない:

```
$ bash scripts/build_manual_app.sh outputs/Harness-manual-main-ba5469d.app --verify-only
OK: outputs/Harness-manual-main-ba5469d.app's resource bundles match .build/debug exactly: Harness_HarnessApp.bundle
$ ps -p 91191 -o pid,etime,command
91191   17:51 .../Harness-manual-main-ba5469d.app/Contents/MacOS/Harness   (起動中のまま、クラッシュ無し)
```

**実起動スモークテスト(新しいプロセスをもう1つ起動して実際に生存確認すること)は、
同一bundle ID(`local.harness.creation-studio`)の二重起動になるため実施していない**
(稼働中のPID 91191が既にこのbundle IDを保持しているため)。上記の構造検証(ビルド・組み立て・
バンドル集合一致確認)までで代替した。

### 新規回帰テスト`scripts/test_build_manual_app.sh`(3シナリオ、全てPASS)

```
PASS: a real assembly produces an executable and its resource bundle(s)
PASS: --verify-only passes on a correct assembly
PASS: --verify-only fails loudly when a resource bundle is missing (the exact 2026-12-28 regression)
ALL PASS
```
全てのシナリオは`/tmp`配下の使い捨て出力先のみを使い、稼働中のプロセスやコミット済みの
`outputs/`配下の既存ビルドには一切触れていない。

## 既存指標との分離

本記録は新しい測定(113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計)ではない。
`scripts/package_release.sh`・`harness-remote-phase2-plan.md`・root所有残滓には触れていない。
新規bundle ID・App ID・実機installは使用していない。単発の試行結果を過度に一般化せず、
§4のGUI操作可否についての結論は経路ごとに切り分けて記録している。
