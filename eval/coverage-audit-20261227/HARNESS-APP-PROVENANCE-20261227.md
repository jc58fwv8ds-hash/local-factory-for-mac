# 普段使いHarness.appのビルド由来の切り分け(起動せず、2026-12-27(日))

監督指示への対応。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`は**読み取りも含め
一切触れていない**(内容を`cat`/`grep`等で読んでいない。存在確認すら`git status`の出力以外では
行っていない)。Local Factory(Harness.app)自体も起動していない。以下はすべて、outputs配下の
各版・/Applications・bundleメタデータ・更新時刻・ファイルシステム上の既存状態の読み取りのみで
得た証拠である。

## 証拠1: /Applicationsにはインストールされていない

`/Applications`に`Harness`・`Local Factory`に一致するアプリは存在しない(`ls /Applications`で
確認)。したがって「普段使い」は`/Applications`へのインストール版ではなく、ローカルのビルド出力
(下記)を直接使っていると考えられる。

## 証拠2: outputs/配下に83件のローカルビルドの連番(v0.9.194〜v0.9.276)があり、最新はこの作業ツリーで作られた

- `outputs/`は`.gitignore`で除外されている(`git check-ignore -v outputs/` → `.gitignore:13:outputs/`)
  ——gitで追跡されないローカルビルド成果物のディレクトリであり、**この作業ツリー
  (`/Users/yuta/Tools/local-factory-for-mac`)内にのみ存在する**(他のworktree・クローンには
  `outputs/`自体が無いことを確認、後述)。
- 最新は`outputs/Harness-v0.9.276.app`(`Contents/Info.plist`の`CFBundleVersion`も"276"と一致)。
  `codesign -dvvv`の署名時刻は**2026-12-26 9:25:21**、署名者は"Local Factory Local Signing"
  (Appleの正式配布証明書ではなくローカル自己署名)。

## 証拠3: その時刻、この作業ツリーのHEADは`harness-remote-phase2`上にあった

`git reflog`(本リポジトリのreflog、改ざん不可能な自動記録)を確認すると、2026-12-26 08:54〜09:50の
間、このリポジトリのHEADは一貫して`harness-remote-phase2`上の以下のコミット間にあった:

```
2928723 2026-12-26 08:54:19 add: P3 — two new detectors and one generation guidance line
3b69042 2026-12-26 09:50:09 refactor: close 4 of the 14 check_architecture.sh findings
736a663 2026-12-26 09:57:53 refactor: split AppleAppLibrarySession.swift along its install/catalog seam
```

v0.9.276の署名時刻(9:25:21)はこの区間にちょうど収まる。**この時点で`main`は関与していない**
(`main`の最終コミットは2026-12-15で、この時刻には何も起きていない)。

## 証拠4: 他のworktree/クローンにはoutputs/が無く、最終更新も半月以上前で止まっている

同じマシン上に存在する他のworktree(`local-factory-agent-loop-core`・`local-factory-remove-helper`)
を確認したところ:
- どちらにも`outputs/`ディレクトリ自体が存在しない(過去に一度もそこでビルドされていない)。
- それぞれのHEADは`e25785b`(2026-12-14)・`67bb4c7`(2026-12-15)で止まっており、
  ディレクトリ自体の最終更新も2026-12-13・12-15——**今回の対象期間(2026-12-26前後)には触れられて
  いない**。
- どちらのHEADも、現在の`harness-remote-phase2`の祖先ではない(放棄された実験枝と見られる)。

## 証拠5: ビルド直後に実際に起動・使用された形跡

`~/Library/Preferences/local.harness.creation-studio.plist`(v0.9.276のCFBundleIdentifierと完全
一致)の更新時刻は**2026-12-26 10:37**——v0.9.276の署名(9:25)から約1時間後。
`~/Library/Application Support/Local Factory/automatic-installs.json`も2026-12-26 10:28に更新
されている。これは、ビルド直後にこの版が実際に起動・使用されたことと整合する。

## 結論

**入手できた証拠の範囲では、普段使いのHarness.app(最新版v0.9.276)は、`harness-remote-phase2`
ブランチの、このリポジトリのこの作業ツリーから、2026-12-26 9:25頃にビルドされたものである**
可能性が最も高い。`main`ブランチが関与した形跡は無い(`main`は2026-12-15以降更新が止まっている)。

## 欠けている証拠(推測せず明記)

- ビルド成果物(Info.plist・バイナリ)に**gitコミットハッシュが埋め込まれていない**ため、
  v0.9.276が正確にどのコミット1件に対応するかは、reflogの時刻による絞り込み(上記3コミットの
  範囲)以上には特定できない。`package_release.sh`の中身を読まない制約下では、ビルド時に
  コミットハッシュを記録する処理が存在するかどうかも確認できない。
- `package_release.sh`がどのディレクトリ(カレントの作業ツリーか、別の隠れた場所か)を対象に
  実行されるかのロジック自体は未確認(中身を読んでいないため)。今回の結論は、**状況証拠
  (このディレクトリにのみoutputs/が存在し、ビルド時刻にこのリポジトリのHEADがそこにあったこと)**
  に基づくものであり、スクリプトの実装を直接確認した結果ではない。
