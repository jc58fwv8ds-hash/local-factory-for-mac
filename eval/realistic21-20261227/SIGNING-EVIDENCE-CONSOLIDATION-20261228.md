# 署名層の証拠固め: realistic21生ログ×provisioning preflightの突き合わせ(2026-12-28(月))

監督指示への対応。新規bundle ID/App ID作成・実機installは一切行っていない。

## 1. realistic21の生ログとprovisioning preflightの突き合わせ

### 突き合わせられなかったこと(正直な記録、再確認)

`eval/realistic21-20261227/`配下(`RESULTS.md`・`acceptance/`・`instructions/`)を再確認したが、
s-222〜225の4件の`buildFailed(provisioningFailed)`について、**生のxcodebuild出力は一切残っていない**
(自己申告の`error:"buildFailed(provisioningFailed)"`という分類結果の文字列のみ)。生ログ捕捉
(`5bfb0e7`)はこの4件より後に実装されたため、突き合わせる対象の生ログそのものが存在しない——
これは本日の再確認でも変わらない事実であり、推測で埋めていない。

### 突き合わせられたこと: provisioning preflightを実際のローカル証拠に対して実行した結果

`ProvisioningProfilePreflight.summary(bundleIdentifier:)`を、新規プロファイルを一切作らず
(読み取りのみ)、実際のローカルキャッシュ(`~/Library/Developer/Xcode/UserData/Provisioning
Profiles/`、現在11件、`PROVISIONING-LIMIT-EVIDENCE-20261227.md`作成時から1件も増えていないことを
`ls`で確認済み)に対して実行したところ:

```
REAL-CACHE-PREFLIGHT-PROBE: recentCount=11 windowDays=7 isNew=true
note=過去7日間に新規作成されたbundle IDがローカルの確認範囲で11件あります(Appleアカウント側の
新規App ID週次上限は未確証のため、これは診断情報であり断定ではありません)。
```

(一時的な単体テストから直接呼び出して確認し、確認後は削除・コミットしていない。)

**`recentCount=11`は、`PROVISIONING-LIMIT-EVIDENCE-20261227.md`が手作業で数えた「過去7日以内に
新規作成されたApp ID/プロファイルは11件」と完全に一致した。** これは、今回実装したpreflightの
集計ロジック(「同一bundle IDの更新日時の最も古いものだけを数える」等)が、既存の手作業の集計方法と
同じ結果を再現できることを示す——**生ログとの突き合わせではなく、「既存の手作業の集計」との
突き合わせ**という形で、preflightの実装が正しく機能していることを確認した。

## 2. 週次上限仮説: 証拠・反証・未確認の分離(`PROVISIONING-LIMIT-EVIDENCE-20261227.md`の再整理)

### 支持する証拠

- 11件目の新規App ID作成(`shoppinglist21`、s-221成功)の直後から、12件目以降(`countdown22`等)が
  4件連続で`provisioningFailed`になった、という時系列の一致(既存証拠、変化なし)。
- 「7日間に新規App IDを作れる上限は10件程度」という、一般に知られている自由アカウントの制約と
  整合する(ただしApple公式の一次情報で確認したものではない、既存の限界記述どおり)。

### 反証・整合しない点(今回の再確認で新たに見つかったものは無い)

- 今回の再確認(preflightの実地突き合わせ・生ログの再確認)の範囲では、仮説に反する新しい証拠は
  見つからなかった。

### 未確認のまま(断定しない)

- Apple公式のダッシュボード・サポート文書での一次確認は、本セッションから行う手段が無い。
- 実際にAppleが返すエラー文面そのもの(「週次上限らしいもの」の実物)は、今回も入手できていない
  ——`accountLimitLikely`のパターンマッチは、公開されている報告例に基づく**合成(検証済みでない)
  テストでのみ**検証した(後述)。
- 上限が本当にリセットされるタイミング・正確な件数は未確認のまま。

**結論: 仮説は今回も断定しない。**`PROVISIONING-LIMIT-EVIDENCE-20261227.md`の既存の結論から変更
無し。

## 3. `accountLimitLikely`の文面誤分類を単体テストで固定(最小修正)

### 見つけたギャップ(最小限の修正を実施)

既存の`accountLimitLikely(rawLog:)`は2つの固定フレーズ(「maximum number of」+「app id」の組、
または「app id limit」/「application id limit」単独)だけを見ていた。しかし、Apple側の同じ週次
App ID上限について、**「maximum」も「limit」も一切使わない**別の報告例の文面
(「You have registered too many App IDs in the last 7 days」)が公開情報として知られており、
この文面は旧実装では**マッチしない**(誤って「判定不能」側に分類される)ことが分かった。

**修正**: 固定フレーズを追加するのではなく、「App ID/Application IDへの言及」と「数量超過を表す
語(maximum number of / too many)」という**2つのカテゴリの組み合わせ**に一般化した
(`Sources/HarnessCore/PhysicalDeviceInstallLaunchRetry.swift`)。単独の「limit」という語だけでの
一致は、無関係な「rate limit」等との誤分類を避けるため、あえて外した
(既存の「app id limit」/「application id limit」という具体的な連続フレーズはそのまま残した)。

### 単体テストで固定した内容(`Tests/HarnessAppTests/PhysicalDeviceInstallLaunchRetryTests.swift`)

- 既存2件(変更なし、合格継続): 「maximum number of...App IDs」・「App ID limit」が一致すること、
  無関係な文("No profile found..."・"maximum number of retries")が一致しないこと。
- 新規3件:
  1. 旧実装では見逃していた「registered too many App IDs」系の文面2種が、修正後は正しく一致する
     こと(**公開情報に基づく合成テキストであり、本プロジェクトで実際に捕捉された生ログではない**
     ことを明記)。
  2. 他の7種類の失敗理由(`accountMissing`・`teamMissing`・`certificateMissing`・`deviceLocked`・
     `destinationUnavailable`・通常の`provisioningFailed`(プロファイル無し)・`codeError`)それぞれの
     典型的なエラー文面が、誤って「週次上限らしい」と分類**されない**こと。
  3. 無関係な「API rate limit」という文言と、別の行にある「App ID: ...」という言及が**同じログ内に
     共存しても**、誤って「週次上限らしい」と分類されないこと(bare「limit」を外した判断の裏付け)。

## 結論: 分類は元々ほぼ十分だった。見つかった不足分だけ最小修正した

監督指示の「分類が既に十分なら無理にコードを足さない」方針どおり、`.provisioningFailed`/
`.destinationUnavailable`→`retryable`、それ以外→`stopEarly`という**制御フローに影響する分類**
(`PhysicalDeviceFailureClassifier.classify`)自体には変更を加えていない(既に全8ケースが
テスト済みだったため)。変更したのは**診断専用ラベル**(`accountLimitLikely`、制御フローには
一切影響しない)の文面カバレッジのみであり、これも1箇所の一般化に留めた。

## 回帰確認

```
$ swift test
Test run with 1108 tests in 256 suites passed. (1108 = 1105 + 3新規)

$ check_architecture.sh
既知2件のまま変更なし。
```

## 既存指標との分離

結果は成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計(n=1のまま)のいずれにも
混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない。Local
Factory本体は起動していない(ビルド・swift testのみ)。新規App ID・bundle ID・実機installは一切
使用していない。
