# package_release.shを使わない起動確認の代替経路: 訂正版(起動せず、2026-12-27(日))

**前版(初回調査)の結論「代替経路は無い」を撤回する。** 監督の指摘(`purpose-models.json`には
checkout直下・Application Supportという2つのフォールバックがあり、「必須リソースが欠けている」
という根拠は成立しない)は正しかった。本版は、`Bundle.main`/`Bundle.module`への全依存を
洗い出し、必須か任意か・フォールバックの有無を1件ずつコード引用とファイル実在の証拠で再判定する。
**Local Factory本体はこの調査でも一切起動していない**(ビルド・`swift test`・読み取り調査のみ)。

## 1. `Bundle.main`/`Bundle.module`依存の全件表

| # | ファイル:行 | 用途 | 必須/任意 | フォールバック | 裸の実行体での挙動 | 手組み`.app`での挙動 |
|---|---|---|---|---|---|---|
| 1 | `PurposeModelSettings.swift:19-25` `catalogURL()` | 役割別モデルカタログの読み込み元 | **任意** | ①checkout直下`config/purpose-models.json`→②`Bundle.main`→③`~/Library/Application Support/Harness/purpose-models.json`→**どれも無ければ`.empty`**(コメント「No file, no extra options: writing and image generation then use the project's own model, as before」) | ②が効かなくても①か③があれば動く(③は監督確認済み・実在)。全部無くても`.empty`で正常動作継続 | 同左 |
| 2 | `HarnessAppEnvironment.swift:8` `supportFolderName()` | サポートフォルダ名の決定(`dogfood`候補ビルドかどうかの判定) | **任意** | `bundleIdentifier == dogfoodCandidateBundleID`が`nil == "..."`で`false`になるだけ→常定の`"Harness"`を返す(クラッシュしない) | `"Harness"`固定 | `Info.plist`に`CFBundleIdentifier`を書けば本来の判定も可能(今回は`local.harness.creation-studio`をそのまま使用) |
| 3 | `AccessibilityComputerUse.swift:43` `observe()`内`own` | 画面操作(Computer Use)機能で自分自身のウィンドウを除外する判定 | **任意**(Computer Use機能自体が実験的・主系統のコーディング依頼には使わない) | `own`が`nil`でも`front.bundleIdentifier != own`の比較自体は成立(`nil`と非nilの比較は`true`になるだけ)——クラッシュ要因ではない | 判定はやや粗くなるが機能はする | Info.plist次第で本来の判定も可能 |
| 4 | `OrchestratedEditService.swift:17` `Bundle.main.executableURL` | **コーディング依頼の主系統**(TaskOrchestrator経由の編集)が使う、checkoutパス自動検出の起点 | 自動検出のみ必須、**手段としては任意**(後述) | `defaults`の`harness.experimental.orchestratorCandidatePath`が優先、未設定なら`checkout(containing:)`で自動検出、それも失敗すれば「legacy single-call path」(コメントに明記、旧来の一括編集経路)にフォールバック——**クラッシュしない** | 下記「2.」で詳述: 裸の実行体は自動検出が**成立する** | 手組み`.app`は自動検出が**成立しない**(後述)——`defaults`手動設定か、legacyフォールバックに委ねる必要がある |
| 5 | `Qwen3TTSMLXConfiguration.swift:58-59` `managed()` | 音声合成(TTS)ワーカーPythonスクリプトの参照元 | **任意**(音声機能、主系統のコーディング依頼には不要) | ①`Bundle.main`内の`Harness_HarnessApp.bundle`→②`Bundle.module`(SwiftPMが自動生成する同名バンドル)→③存在しないダミーパス(機能停止、クラッシュではない) | `.build/debug/Harness_HarnessApp.bundle/Contents/Resources/`に`qwen3_tts_worker.py`等が**実在することを確認済み**(`Bundle.module`相当の内容が既にある)——②で動く | 手組み`.app`の`Contents/Resources/`に同ファイルを配置済み(下記3.参照)、①で動く |
| 6 | `ModelRuntime.swift:38-39` `ModelRuntimeProbe.detect()` | 「Harness内蔵AI」ランタイム候補(バンドル同梱のllama-server)の検出 | **任意**(本セッションで実際に使っているのは`backburner`で、このパスとは無関係) | `Bundle.main.bundleURL`が`.app`構造でなければ`Contents/Resources/Runtime/llama-server`は存在せず`isInstalled:false`になるだけ——他3つの候補(ollama/LM Studio/backburner)はホームディレクトリ基準のパスで独立に検出される | 「Harness内蔵AI」のみ未検出。`backburner`(今回使用のrem5/Qwen4)は影響なし | 同左(今回のバンドルにもllama-serverは同梱していないため同じ) |
| 7 | `HarnessApplicationDelegate.swift:12` `applicationDidFinishLaunching` | 二重起動防止(同一bundle識別子のプロセスを1つに絞る) | **任意** | `guard let bundleIdentifier = current.bundleIdentifier else { return }`——**nilなら即return、クラッシュしない**(二重起動防止機能だけが働かなくなる) | 二重起動防止が効かないだけ | `Info.plist`があるため通常どおり動作 |
| 8 | `VerifierPhase3-6Command.swift`(`HarnessKernelPilot`側) | CLI検証コマンドの自己パス検出 | 同種(`executableURL`) | 同じく裸の実行体で問題なく動作(本セッション中、`HarnessKernelPilot`は終始この形で問題なく使用済み) | 問題なし | 対象外(CLI側、GUIバンドル無関係) |

**この表のとおり、8件中クラッシュ・機能停止に直結するものは無い**——いずれも「任意機能の軽微な
劣化」または「設定次第で解決可能な自動検出の失敗」であり、前版が主張した「必須リソースが見つからず
正しく動作しない」という結論は裏付けられない(`purpose-models.json`は特にそのとおりで、
監督の指摘が正しかった)。

## 2. 主系統(コーディング依頼)の成立に本当に必要なもの/不要なもの

**コーディング依頼の主系統は`OrchestratedEditService`(表の#4)が担う。** これが機能するかどうかが
再テストの成立に直結する唯一の論点であり、他(#1・3・5・6・7)は画像・音声・Computer Use等の
**任意機能**であり、これらが欠けても(または劣化しても)**再テストの主系統(コーディング依頼)が
成立しないわけではない**——この区別を前版は書いていなかった。

### `#4`の実機構造上の違い(裸の実行体 vs 手組み`.app`)

`checkout(containing:)`は実行体のパスを遡り、`.build`という名前のディレクトリを探す
(`Sources/HarnessApp/OrchestratedEditService.swift:19-28`)。

- **裸の実行体**(`.build/debug/Harness`をそのままターミナルから起動): パスに`.build`が
  含まれるため、**自動検出が成立する**(チェックアウト直下の`Package.swift`と
  `.build/debug/HarnessKernelPilot`の存在も確認——本セッションの主checkout
  (`/Users/yuta/Tools/local-factory-for-mac`)に両方とも実在することを確認済み)。
- **`.app`として手組みした場合**(`Contents/MacOS/Harness`に配置): パスに`.build`が含まれなく
  なるため、**自動検出は成立しない**。ただし前述のとおりクラッシュはせず
  「`harness.experimental.orchestratorCandidatePath`をユーザー設定で指定する」か、「legacy
  single-call path(旧来の一括編集経路)にフォールバックする」のどちらかで動作は継続する
  (後者が実際にコーディング依頼として十分機能するかは、このセッションでは起動して確認できない
  ため未検証のまま明記する)。

## 3. 用意したもの(起動していない、ユーザー/Eden側へ渡す)

- **主checkout(`/Users/yuta/Tools/local-factory-for-mac`、現在`harness-remote-phase2`、
  `Sources/`は`main`=`d1d6ad1`と完全一致)の`.build/debug/Harness`・`.build/debug/
  HarnessKernelPilot`を再ビルドし、最新であることを確認済み**(`swift build --product Harness`・
  `--product HarnessKernelPilot`、どちらも即時完了=再コンパイル不要なほど最新)。
  **これをターミナルから`./.build/debug/Harness`として直接起動すれば、自動検出込みで
  コーディング依頼の主系統が働くはずである**(起動確認はしていない、ユーザー/Eden側で)。
- **手組みの`.app`**: `outputs/Harness-manual-origin-main-d1d6ad1.app`
  (`scripts/package_release.sh`は未実行・未変更。`Contents/MacOS/Harness`は上記ビルド成果物、
  `Contents/Resources/`にはTTS関連ファイル一式、`Contents/Info.plist`はリポジトリ同梱の
  `Packaging/Harness-Info.plist`をテンプレートに、バージョン欄のみ`0.0.0-manual-d1d6ad1`/
  `manual-d1d6ad1-20261227`という明確に区別できる値に書き換えたもの)。署名はしていない
  (ローカルでビルドしたものなのでGatekeeperの隔離属性は付かない想定だが、これも起動して
  確認はしていない)。**自動検出(`#4`)は上記2.の理由で成立しない点を明記した上で手渡す**。

## 結論(訂正)

代替経路は**ある**。起動と実使用の確認自体はLocal Factory本体を起動する行為であり、このセッションの
標準制約により行っていない——ユーザー/Eden側で、まず裸の実行体(`./.build/debug/Harness`、
自動検出込みで主系統が最も素直に働くと考えられる)を試すことを提案する。
