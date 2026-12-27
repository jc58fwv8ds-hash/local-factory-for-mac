# 実機インストール/起動の汎用自己修復: 設計(実装前に記録、2026-12-27)

監督指示【1】(`/tmp/factory-next-20261227.txt`)への対応。実装前に、現行コードを全文読んだ上で設計を
ここに固定してから実装する。モデル・エフォートはこのセッションのまま維持(Sonnet 5、medium)。

## 現行コードの実態(読んだ箇所、根拠)

- `PracticalTaskRunner.installOnDevice`(`Sources/HarnessKernelPilot/PracticalTaskRunner.swift:222-254`):
  `LocalPhysicalDeviceService().run(rootPath:device:onStage:)`を**1回だけ**呼び、投げられたエラーは
  呼び出し元の`runNewApp`の`catch`(`PracticalTaskRunner.swift:196`)にそのまま落ちて`summary.json`の
  `"error"`に文字列化されるだけ。リトライ・再検出・readiness再確認の経路は**存在しない**。
- `LocalPhysicalDeviceService.run(rootPath:device:onStage:)`
  (`Sources/HarnessCore/LocalPhysicalDeviceService.swift:50-202`): prepare→icon→signing→build→install
  (162-172行)→launch(174-188行)を一直線に実行する大きな関数。installの`devicectl device install app`・
  launchの`devicectl device process launch`は、どちらも終了コード非0なら即座に
  `PhysicalDeviceServiceError.installFailed`/`.launchFailed`を投げて終わる(リトライなし)。
- `PhysicalDeviceServiceError`(`Sources/HarnessCore/PhysicalDeviceServiceError.swift`): `launchFailed`の
  `reason`は、出力に`"10004"`(起動直後に終了=アプリ自体の不具合)または`"locked"`(ロック中)を含む場合
  のみ具体的な文字列になり、それ以外は`nil`(未知理由)。`installFailed`の`reason`も、`run()`冒頭の
  到達性チェック(50-60行)で明示セットされる場合以外は`nil`。
- 既存の類似機構(先例として踏襲): `InstallFailureBudget`(`Sources/HarnessCore/AppInstallGuard.swift:164-`)
  は、**アイコン欠落**という別の失敗種別に対して「同じ失敗が3回続いたら以後は黙って止める」という
  **セッションをまたぐ**カウンタを既に持っている(`AutomaticInstallLimiter`等、GUIの自動インストール
  フローから使われる)。今回作るのは、これとは別軸の**1回の`run()`呼び出し内で完結する、有界リトライ**
  (回数・間隔に上限、無限ループ禁止)であり、既存の`InstallFailureBudget`を置き換えない
  (アイコン欠落はコード/プロジェクト側の問題でリトライしても直らないため、今回の対象(install/launchの
  実機レイヤー)には含めない)。
- 既存テスト: `Tests/HarnessAppTests/AutomaticInstallAutopilotTests.swift`・`ChatAutopilotTests.swift`は
  `PhysicalDeviceProviding`プロトコル(`PhysicalDeviceTypes.swift:284-292`、`listDevices`/`inspect`/`run`)
  へのフェイク実装を既に使っている(先例として踏襲)。`LocalPhysicalDeviceService`自体の単体テストは
  実機を使わないため存在しない(実機通信部分は`devicectl`コマンド呼び出しそのもので、今回のリトライ層は
  これより上の、エラー分類とループ制御だけを切り出して単体テストする)。

## 設計(今回実装するもの)

### 1. 失敗分類(`PhysicalDeviceFailureClassifier`、新規)

`PhysicalDeviceServiceError.launchFailed`/`.installFailed`の`reason`文字列を見て、2値に分類する:

- `.stopEarly`: 「ロック中」(ユーザー操作待ちの恒常的理由、リトライしても自動では直らない)、
  「起動直後に終了」(10004、アプリ自体の不具合でリトライしても再現するだけ)。
- `.retryable`: 上記以外の全て(`reason == nil`の未知理由を含む、既知の一過性候補)。

ビルド・署名・プロジェクト設定系のエラー(`buildFailed`・`signingSetupFailed`等)はこの分類の対象外
(呼び出し元で先に弾かれ、今回のリトライ層には到達しない——決定的な特殊ケース分岐を増やさないため、
「install/launchという実機レイヤーの失敗全般」をこの1つの分類器で扱う)。

### 2. 有界リトライ(`PhysicalDeviceInstallLaunchRetrier`、新規)

- 最大試行回数(既定3、上限あり)。各失敗の間に指数的でない線形バックオフ(既定 3秒・6秒、上限15秒)を
  挟む——無限ループは構造上不可能(`for`ループは`maxAttempts`回で必ず終わる)。
- `.stopEarly`に分類された失敗は、残り試行回数があっても**即座に**打ち切る(ロック中の実機に対して
  無駄なリトライを繰り返さない、という監督指示に対応)。
- リトライの直前に、デバイスの再検出(`listDevices()`の再実行)とreadiness再確認
  (`DevicePreparationProviding.inspect`の再実行、`isReady(for:)`)を行い、その結果を試行履歴に記録する
  (リトライするかどうかの可否には使わない——再検出結果自体が「一時的に不通だった」ことの証拠になる
  ため、記録することが目的。unreachableだからといって即座に諦めると、再接続までのわずかな時間を
  使い切れずに終わってしまうため)。
- 最終的に全試行が失敗した場合、試行ごとの失敗理由・分類・リトライ直前の再検出結果を全て保持した
  履歴を返す。**黙って成功扱いにすることは無い**(成功は、実際のinstall+launch試行そのものが
  例外を投げなかった場合のみ)。

### 3. 呼び出し元への配線

`LocalPhysicalDeviceService.run()`のinstall(162-172行)・launch(174-188行)の直書き2ブロックを、
「1回のinstall+launch試行」を表すクロージャにまとめ、`PhysicalDeviceInstallLaunchRetrier.run(attempt:
reDetectReachable:)`へ渡す。既存の`PhysicalDeviceRunReport`の返り値・`failureBudget.recordSuccess`
呼び出し・`DeviceConsoleLog.attach`は、最終的に成功した試行の後でのみ実行する(変更しない)。

最終的に全試行が失敗した場合は、従来どおり`PhysicalDeviceServiceError`を投げるが、**試行履歴を含む
新しいケース**(`installLaunchExhausted(finalError:attempts:history:)`、仮称)を追加し、
`errorDescription`に試行回数・各回の理由を含める(呼び出し元の`summary.json`には今までどおり
文字列化されたエラーが入るため、ここに証拠を埋め込むことで、`PracticalTaskRunner`側を変更せずとも
証拠が残る)。

### 4. ファイル構成(アーキテクチャ制約の遵守)

新規ファイル`Sources/HarnessCore/PhysicalDeviceInstallLaunchRetry.swift`に分類器・リトライヤーを置く
(`LocalPhysicalDeviceService.swift`(277行)に追記すると行数が増えすぎるため、既存の
`LocalPhysicalDeviceService+Build.swift`という分割の前例を踏襲)。`check_architecture.sh`の既知2件
(`PracticalTaskRunner+AgentLoop.swift`・`TaskOrchestrator.swift`)から増やさないことを実装後に確認する。

### 5. 検証方針

- フェイクの`attempt`/`reDetectReachable`クロージャで`PhysicalDeviceInstallLaunchRetrier`単体を
  テストする(実機不要): (a)一過性失敗→2回目で成功、(b)恒常的理由(ロック中)→即座に打ち切り
  (試行回数を無駄遣いしない)、(c)未知理由(reason nil)→汎用のリトライ経路に乗って上限まで試行し
  正直に失敗、の3系統。
- 実機での検証は、意図的に失敗を誘発できる範囲(例: 既にインストール済みのアプリに対する2回目の
  install呼び出しがどう振る舞うか、等、安全に再現できるもの)に限定し、安全に再現できない範囲
  (例: 実際に画面をロックした状態で実行する)は「未実証」と正直に明記する(単発観測で断定しない)。

## 申し送り

本設計はこのセッション内で実装まで完了させる想定(セッションを長引かせない)。実装後、全テスト・
`check_architecture.sh`(既知2件のまま)を通し、結果を`eval/coverage-audit-20261227/`配下に別途
記録する。
