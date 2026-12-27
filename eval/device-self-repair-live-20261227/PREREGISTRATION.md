# 実機install/launch自己修復(ab8f074)の実機実証: 事前登録(2026-12-27)

監督指示に基づく。`ab8f074`で実装した`PhysicalDeviceInstallLaunchRetrier`(単体テスト6件、フェイクのみ)の
「実機未実証」を閉じる。**ユーザーの実機の状態を人為的に壊す操作(画面ロックを誘発する、接続を切る、
既存アプリ・実データに触れる)は一切行わない。** 安全に隔離できる範囲だけで実証する。

## 対象実機

ペアリング済み物理iPhone(UDID `00008120-001469462E58201E`)。開始前に`xcrun devicectl list devices`で
到達可能性を確認する。`available`または`connected`以外の状態(ロック中・到達不能)であれば、その事実を
記録してケースを開始せず、状態を変えようとしない。

## 3ケース(事前固定、実行後に基準を変えない)

### ケースa: 正常系(新しいretrier経路での実機install+launch)

- 使い捨てbundle ID(`local.harness.selfrepaira`)のアプリを`--practical-new-app`で新規作成し、
  退行していないretrier経路(`ab8f074`)を通して実機へinstall+launchする。
- 指示文は最小限(画面に固定文字列を表示するだけ、永続化・ボタン不要)——モデルの創造性リスクを
  最小化し、retrier経路そのものの検証に集中する。
- **成功の判定基準**: `summary.json`の自己申告(`device.status`)だけでなく、**実行後に
  `xcrun devicectl device info apps --device <UDID>`で実際にbundle IDが一覧に存在すること**、
  かつ`xcrun devicectl device info processes`で起動直後に当該プロセスが見えた記録(ログ)を
  実機から直接取得して裏取りする。どちらか一方でも確認できなければ「未実証」と記録する。

### ケースb: 起動直後終了系(launchFailed→stopEarly分類の実証)

- 使い捨てbundle ID(`local.harness.selfrepairb`)のアプリを、起動直後に`exit(0)`で終了するよう
  明示的に指示して作成する(テスト専用の意図的な自己終了であり、実際のアプリの不具合を装うものではない
  ことをコード内コメントで明記させる)。
- **成功の判定基準**: 実行後、`summary.json`の`"error"`文字列(`enrichedDescription`経由)に
  試行履歴が含まれ、分類が`stopEarly`相当(1回の試行で打ち切り、`maxAttempts`の3回を使い切っていない)
  であることを確認する。無限ループにならないこと(プロセスが有限時間で終了すること)を実測する。
- 「起動直後終了」をdevicectlが`10004`として報告するかはOS側の実装詳細に依存するため、
  `reason`が`nil`(未知理由として`.retryable`扱いになり3回使い切る)になった場合も、**無限ループに
  ならず有限回で正直に失敗を報告すること**を主眼に判定する(`.stopEarly`に分類されなかったこと自体は
  失敗条件にしない——`10004`パターンに一致するかはOS依存の観測事実であり、一致しなくても「上限付きで
  正直に終わる」という本質的な安全性は満たされていればよい)。

### ケースc: 到達不能系(存在しないdevicectlターゲットへの上限付きリトライ)

- **ユーザーの実機の接続状態そのものは変更しない。** 代わりに、実在しないUUID
  (`xcrun uuidgen`で新規生成、どの実機にも一致しない)を`--device`引数に使い、実機のretrier経路
  (`PhysicalDeviceInstallLaunchRetrier`)を、実際の`devicectl device install app`コマンド呼び出しを
  通して直接検証する(一時的な単体テストとして、本番コードを再実装せず直接呼ぶ——実行後に削除し
  コミットしない)。
- **成功の判定基準**: (1)上限(3回)以内で試行が終わること(無限ループにならない)、(2)
  `summary`相当の最終結果が決して成功と誤報告しないこと、(3)試行ごとの再検出結果
  (`xcrun devicectl list devices`に該当UUIDが存在しないこと)が履歴に記録されること。

## 実行規律

- 開始前に電源AC給電であることを確認する。
- 各ケース開始前に実機の到達可能性(`xcrun devicectl list devices`)を確認する。ロック中・到達不能で
  あればそのケースを中止し、事実を記録する(状態を変えようとしない)。
- Eden・ユーザーの実データ・既存プロジェクトの本物には一切触れない。使い捨てのbundle IDのみを実機へ
  install/uninstallする。

## 後片付け

- 各ケース終了後、インストールされた使い捨てアプリ(`local.harness.selfrepaira`等)を
  `xcrun devicectl device uninstall app`で削除し、`xcrun devicectl device info apps`で削除を確認する。
- `/tmp`配下の作業物(スキャフォールド・evidenceディレクトリ)は、証拠(summary.json等)を本ディレクトリの
  RESULTS.mdへ転記した後に`rm -rf`で削除し、削除を確認する。
- ケースcで使った一時テストファイルは実行後に削除し、コミットしない。

## 既存指標との分離

結果は成功率113/150・realistic16〜20・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも
混ぜない。本ディレクトリの`RESULTS.md`にのみ記録する。実証できなかった部分は「未実証」と明記し、
できたことと分けて記録する。単発観測(各ケースn=1)で一般化しない。

## 失敗時の方針

いずれかのケースで汎用経路(`PhysicalDeviceInstallLaunchRetrier`・`LocalPhysicalDeviceService`)自体の
欠陥が見つかった場合、「なぜFactoryが自分で見つけて直せなかったか」を先に特定し、汎用的に直せるものは
直して全テスト(`swift test`)・`check_architecture.sh`(既知2件のまま)を通してから再実証する。
今回のケース固有の決定的な特殊ケース分岐(bundle ID名やUUID値に依存する分岐)は追加しない。

`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れない。
