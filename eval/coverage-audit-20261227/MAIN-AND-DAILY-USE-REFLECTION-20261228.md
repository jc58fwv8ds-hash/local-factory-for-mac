# main反映の実行・普段使い版Harness.appの更新(2026-12-28(月)06:4x JST、ユーザー承認済み)

ユーザー承認(本日)に基づき実行。監督が前回「ユーザー承認待ち」としていたmain反映を、ユーザー
本人が直接承認したため実行した。保護ファイル2件(`scripts/package_release.sh`・
`harness-remote-phase2-plan.md`)には触れていない。root所有の残滓18件は引き続き触れていない。
新規bundle ID/App ID作成・実機install・GUI起動・新規合成測定は一切行っていない。

## 1. main反映(origin/main d1d6ad1 → ba5469d、fast-forward)

### 事前確認(生出力)

```
$ git merge-base --is-ancestor main HEAD && echo "fast-forward safe"
fast-forward safe
$ git rev-list --count main..HEAD
33
$ git rev-list --count HEAD..main
0
```

`main`は`HEAD`の純粋な祖先(分岐・競合なし、33コミット遅れ)——fast-forward可能と確認。

### 実行方法(作業ツリーを切り替えない、plumbingのみ)

```
$ git update-ref refs/heads/main ba5469dc9f622a08ce42052212e56d1c2ff71b66 d1d6ad1dbea539d1547406f71689c22885664753
$ git rev-parse main
ba5469dc9f622a08ce42052212e56d1c2ff71b66
$ git status --short
 M scripts/package_release.sh
?? harness-remote-phase2-plan.md
```
(update-refの第3引数に旧値`d1d6ad1`を指定し、想定外の状態からの前進を防いだ。作業ツリーは
`harness-remote-phase2`のまま一度も切り替えておらず、保護ファイルの未コミット差分は前後で
変化なし。)

### push・origin一致確認(生出力)

```
$ git push origin main
   d1d6ad1..ba5469d  main -> main

$ git ls-remote origin main harness-remote-phase2
ba5469dc9f622a08ce42052212e56d1c2ff71b66	refs/heads/harness-remote-phase2
ba5469dc9f622a08ce42052212e56d1c2ff71b66	refs/heads/main
```

**`origin/main` == `origin/harness-remote-phase2` == `ba5469d`に一致確認済み。**

## 2. 普段使い版Harness.appの更新(`scripts/package_release.sh`不使用)

### ビルド(現HEAD ba5469dで)

```
$ swift build --product Harness --product HarnessKernelPilot
Build complete!
$ file .build/debug/Harness
.build/debug/Harness: Mach-O 64-bit executable arm64
```

### 手組み.appの作成(checkout配下、新規・区別できる名前)

既存の`outputs/Harness-manual-harness-remote-phase2-e7a0b9b.app`(前回の検証用、旧ロジック)・
`outputs/Harness-manual-origin-main-d1d6ad1.app`(旧main版)は**上書きしていない**。今回は
`outputs/Harness-manual-main-ba5469d.app`として新規作成した:

```
outputs/Harness-manual-main-ba5469d.app/Contents/Info.plist
outputs/Harness-manual-main-ba5469d.app/Contents/MacOS/Harness        (51,424,368 bytes, 本日ビルド)
outputs/Harness-manual-main-ba5469d.app/Contents/Resources/           (Sources/HarnessApp/Resources/をそのまま複製)
```

`Info.plist`は前回(`e7a0b9b`)の手組み版と同じ構成(必須キーのみ)で、バージョン文字列のみ
`0.0.0-manual-ba5469d`/`manual-main-ba5469d-20261228`に更新した。`CFBundleIconFile`は
指定しているが`AppIcon.icns`自体は同梱していない(前回と同様、アイコンは任意リソースという
既存の調査結果どおり——`eval/coverage-audit-20261227/PACKAGE-RELEASE-ALTERNATIVE-INVESTIGATION-20261227.md`
参照)。

### 由来(コミット)

- ソース: `harness-remote-phase2`ブランチHEAD `ba5469d`(= 今回反映した`main`の新しいHEADと同一)。
- ビルド日時: 2026-12-28 06:3x JST(上記`ls -la`のタイムスタンプ、本セッションで実行)。
- `scripts/package_release.sh`は一切実行していない(読み取りも含め触れていない)。

### 起動確認の範囲(正直な記録)

**Local Factory(Harness.app)自体の起動は、本セッションの標準制約により行っていない。**
起動せずに確認できた範囲のみ:

1. **実行体の形式**: `file`コマンドで`Mach-O 64-bit executable arm64`であることを確認。
2. **checkout自動検出ロジック(e7a0b9b修正)の実地検証**: 一時的な単体テスト(実行後`git
   checkout --`で復元、コミットしていない)で、`OrchestratedRunSettings.checkout(containing:)`に
   この**実ファイルパス**(`outputs/Harness-manual-main-ba5469d.app/Contents/MacOS/Harness`)を
   渡した結果:
   ```
   PROBE detected checkout: /Users/yuta/Tools/local-factory-for-mac
   ```
   正しくこのリポジトリのルートを検出した——`.app`形式でもcheckout自動検出が機能することを、
   起動せずに実ファイルで確認済み。
3. **未確認のまま**: 実際にDockから(または`open`コマンドで)起動し、ウィンドウが表示される
   こと・機能が動作することは、本セッションの標準制約(Harness.app起動禁止)により**検証して
   いない**。これは実使用パイロット(次工程、ユーザー/Eden側での実施が前提)で初めて確認される
   範囲として残る。

## 既存指標との分離

本反映作業自体は測定ではない。成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック
集計のいずれにも混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には
触れていない。root所有の残滓18件(約1.1GB)はユーザー自身のsudo判断に残したまま、削除・権限
変更ともに試みていない。新規App ID・bundle ID・実機install・GUI起動は一切使用していない。
