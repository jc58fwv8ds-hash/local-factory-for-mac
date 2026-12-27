# realistic21バッチ: 実機install/launch統合実証(2026-12-27(日))事前登録

目的: `ab8f074`/`316251d`(実機install/launch有界自己修復)・`9d56489`(launch生存確認)を適用した後の
統合経路で、realistic19で発生したdevice層失敗(s-206 launchFailed・s-208 installFailed)が再発するかを、
**未見の5課題**で検証する。同じ課題の焼き直しはしない(メモ帳・家計簿・習慣トラッカーは使わない)。
結果は成功率113/150・realistic16〜20・Stage結果・Glimmerフォールバック集計のいずれにも**混ぜない**。
別集計として本ディレクトリの`RESULTS.md`(未作成、次工程で本番実行後に作成)に記録する。

## 固定HEAD(厳守)

本バッチは`HarnessKernelPilot`を**コミット`d5a4cd9`からビルドしたバイナリ**で実行する。実行途中で
バイナリ・ハーネスのソースを変更した場合は、その事実と影響範囲(どの課題がどのコミット時点の
バイナリで実行されたか)を`RESULTS.md`に明記する。変更後の結果を「d5a4cd9時点の結果」として
主張しない。

## 5課題の設計

realistic19(ノート・家計簿・習慣トラッカー)とは異なる5つのアプリを、全て`--practical-new-app`
(実機install+launch経路を確実に通す、`--practical-repo-task`は使わない)で新規作成する。

| id | シナリオ | 状態/永続化/複数画面/エラー処理 |
|---|---|---|
| s-221 | 買い物リスト(品名+個数、追加) | 永続化・エラー処理(空品名・0以下の個数を拒否) |
| s-222 | カウントダウンタイマー(一時停止・再開) | 状態・永続化(基準時刻からの経過時間計算、時刻注入可能) |
| s-223 | 連絡先メモ(一覧画面+追加画面) | 複数画面・永続化・エラー処理(空白のみの名前を拒否) |
| s-224 | km/マイル単位変換+履歴 | 永続化・エラー処理(数値でない/負の値、を区別した2種のエラー) |
| s-225 | 作業・休憩インターバルタイマー(ポモドーロ) | 状態機械・永続化(中断されたセッションを完了数に数えない、時刻注入可能) |

各課題の指示文(`instructions/s-22N.txt`)・受け入れテスト(`acceptance/s-22N.swift`)は、書式・境界・
判定規則を具体例付きで明記し、曖昧さを避ける(SUITE-SCHEMA.mdの2026-12-15追記の作法を踏襲)。

## 実行方法(本番実行前に固定)

### 共通

- モデル: Qwen4本番構成(`backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf`)。
- 実行前に電源AC給電であることと、rem5の`/slots`で`is_processing:false`であることを確認する。
- 1課題1回のみ実行(再試行なし——リトライはハーネス内部(`PhysicalDeviceInstallLaunchRetrier`)で
  既に行われており、それ自体を検証するのが本バッチの目的のため、バッチ側で重ねて再試行はしない)。
- 各課題終了後、実機にインストールされたアプリを`xcrun devicectl device uninstall app`で削除し、
  `xcrun devicectl device info apps`で削除を確認してから次の課題へ進む(前回判明した、自由アカウントの
  同時インストール数上限による汚染を避けるため)。

### 実行コマンド(課題ごとに置換)

```bash
rm -rf /tmp/realistic21-apps/s-22N /tmp/realistic21-apps/s-22N-evidence
.build/debug/HarnessKernelPilot --practical-new-app \
  /tmp/realistic21-apps/s-22N <ProductName> "<表示名>" \
  eval/realistic21-20261227/instructions/s-22N.txt \
  "backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf" \
  /tmp/realistic21-apps/s-22N-evidence \
  eval/realistic21-20261227/acceptance/s-22N.swift
```

(`<ProductName>`はs-221→ShoppingList21、s-222→Countdown22、s-223→Contacts23、
s-224→UnitConverter24、s-225→IntervalTimer25、受け入れテストの`@testable import`先と一致させる。)

## 判定基準(行動確認、自己申告だけで判定しない——監督指示どおり)

**成功**の条件は次の**全て**を満たすこと:

1. `summary.json`に`"error"`キーが無く、`finalVerifyPassed`(ビルド・受け入れテスト)が合格、かつ
   `device.status == "installed-and-launched"`(Factory自身の自己申告)。
2. **(1)だけでは判定しない**: 実行直後、`xcrun devicectl device info apps --device <UDID>`で
   bundle IDが実機に実在することを独立確認し、かつ`xcrun devicectl device info processes --device
   <UDID>`で該当プロセスが実際に起動していたことを独立確認する。
3. 条件1は成功を報告しているが条件2で裏取りできない場合(自己申告と実機状態が食い違う)は、
   **単純な失敗ではなく、調査すべき発見("偽成功の疑い")として扱う**——成功として数えない。

**失敗(device層)**: `summary.json`に`installFailed`/`launchFailed`が記録され、ハーネス内部の有界
リトライ・生存確認を経てもなお解消しなかった場合。この場合、`enrichedDescription`による試行履歴
(理由・分類・再検出結果)を証拠としてそのまま記録する。**この時点で課題固有の特殊ケース分岐を
追加することはしない**——まず汎用経路(`LocalPhysicalDeviceService`・`PhysicalDeviceInstallLaunchRetrier`・
`LaunchLivenessChecker`)側に汎用的に直せる欠陥がないかを切り分けてから判断する。

**失敗(モデル層)**: ビルド・受け入れテストが合格しなかった場合(`finalVerifyPassed == false`)。
これはdevice層の検証対象外であり、本バッチの主目的(device層の再発確認)とは別に記録する。

## 除外条件

- シミュレータ「Local Factory iPhone」には一切触れない。
- Edenの作業ツリー、ユーザーの実データ、既存プロジェクトの本物には一切触れない。使い捨ての
  `/tmp`スキャフォールドと、実機上の使い捨てbundle IDのみを対象とする。

## 後片付け

- 各課題の`/tmp/realistic21-apps/s-22N`・`s-22N-evidence`は、`summary.json`の内容を`RESULTS.md`へ
  転記した後に`rm -rf`で削除する。
- 実機にインストールされた使い捨てアプリは、各課題終了後すぐに`xcrun devicectl device uninstall app`で
  削除し、`xcrun devicectl device info apps`で削除を確認する(次の課題への汚染を避けるため、バッチ
  全体の最後ではなく毎回)。
- `eval/realistic21-20261227/`配下(instructions・acceptance・PREREGISTRATION.md)は削除しない。

## 失敗時・成功時の方針(監督指示どおり)

- 失敗が出た場合: まず「なぜ汎用経路(リトライ・生存確認)がこれを自己修復できなかったか」を
  切り分ける。汎用的に直せる欠陥であれば直し、全テスト(`swift test`)・`check_architecture.sh`
  (既知2件のまま)を確認してから再実証する。課題固有の特殊ケース分岐は追加しない。
- 5課題全てが成功した場合: 次に残る最大の未測定失敗様式を1つ挙げて、そこで節目報告する
  (`eval/coverage-audit-20261227/AUDIT.md`の未測定リストを参照し、今回の結果を踏まえて更新する)。

## 既存指標との分離・単発観測の扱い

結果は成功率113/150・realistic16〜20・Stage結果・Glimmerフォールバック集計のいずれにも混ぜない。
本バッチの結果(n=5)から「修正は常に実機で機能する」等の一般化はしない。

`scripts/package_release.sh`・`harness-remote-phase2-plan.md`・GUI関連の未コミットファイルには
触れない。
