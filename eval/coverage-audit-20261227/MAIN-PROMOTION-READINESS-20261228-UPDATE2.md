# main反映判断材料の再集計(origin/main ba5469d → HEAD 33c9095、2026-12-28(月))

監督指示への対応。**main反映自体は実行していない**(ユーザー判断待ち)。前回の
`MAIN-PROMOTION-READINESS-20261228.md`(origin/main d1d6ad1→HEAD 901e99f時点)はユーザー承認を
経て既に実行済み(main反映・普段使い版再ビルド、`MAIN-AND-DAILY-USE-REFLECTION-20261228.md`)。
本文書は**その後に積み上がった33c9095時点までの差分**を対象に、改めて判断材料を再集計する。

## 1. fast-forward可否(生出力)

```
$ git ls-remote origin main harness-remote-phase2
33c90952026403976978715f5cdcbbbf1126b7c3	refs/heads/harness-remote-phase2
ba5469dc9f622a08ce42052212e56d1c2ff71b66	refs/heads/main

$ git rev-parse main
ba5469dc9f622a08ce42052212e56d1c2ff71b66

$ git merge-base main HEAD
ba5469dc9f622a08ce42052212e56d1c2ff71b66

$ git merge-base --is-ancestor main HEAD && echo YES
YES

$ git merge-base --is-ancestor HEAD main && echo YES || echo NO
NO

$ git rev-list --count main..HEAD
4

$ git rev-list --count HEAD..main
0
```

**結論: 純粋なfast-forwardが可能。** `origin/main` == ローカル`main` == `ba5469d`、
`merge-base(main, HEAD) == main`自身、`HEAD..main`は0件(mainだけの独自コミットなし)——
競合・分岐なし。`main..HEAD`の4件がそのままmainへ前進する差分。

## 2. 含まれる4コミットの分類・要点

4件とも`Sources/Tests/Package.swift/Package.resolved`への変更は無い(`git diff --name-only
<親> <子> -- Sources/ Tests/ Package.swift Package.resolved`で確認、全件0差分)——**全件
eval/scripts文書のみ**。

| コミット | 分類 | 変更ファイル | 要点 |
|---|---|---|---|
| `9f65a9e` | eval | `MAIN-AND-DAILY-USE-REFLECTION-20261228.md` | main反映(d1d6ad1→ba5469d)実行結果と、普段使い版`Harness-manual-main-ba5469d.app`再ビルドの記録(当時は起動確認未実施と正直に記載)。 |
| `a9ca156` | eval | `real-use-retest-20261227/{CHECKLIST,README}.md`・`HANDOVER-20261228.md`(新規) | 実使用パイロット引き渡しキットを`ba5469d`ビルド向けに最終確認、ユーザー/Eden側への引き渡し一式を整備。 |
| `d78d2d9` | eval | `DAILY-USE-APP-CRASH-FIX-AND-GUI-ACCESS-BLOCKER-20261228.md`(新規) | **普段使い版Harness.appの起動時クラッシュを発見・修正**(`Bundle.module`用SwiftPM生成リソースバンドルの同梱漏れ、`Harness_HarnessApp.bundle`)。過去の手組み.app2件(`e7a0b9b`・`d1d6ad1`版)も同じ欠陥を持つことを訂正記録。GUI確認手段を網羅的に試行(screencapture・osascript・launchctl asuser等、全経路の生出力を記録)。 |
| `33c9095` | scripts+eval | `scripts/build_manual_app.sh`(新規)・`scripts/test_build_manual_app.sh`(新規)・`DAILY-USE-APP-CRASH-FIX-AND-GUI-ACCESS-BLOCKER-20261228.md`(追記)・`real-use-retest-20261227/records/20261228-0{1,2}.md`(新規) | クラッシュ修正の**恒久化**: 手組み`.app`組み立てをスクリプト化し、SwiftPM生成リソースバンドルの同梱漏れがあれば組み立て自体が`exit 1`で失敗する検証を実装(回帰テスト3件、全PASS)。GUI経路の一般化の誤りを訂正(監督側の別経路での実画面確認成功を反映)。パイロット記録の受け皿(`records/`)を事前整備。 |

## 3. 検証状態(再実行していない、根拠)

```
$ cat REGRESSION-GATE-STATE.json
{"head": "5a84031...", "swiftTestExitCode": 0, "architectureExitCode": 1, "testsPassed": true, ...}

$ git status --short -- Sources/ Tests/ Package.swift Package.resolved
(出力なし)
```

ゲートの記録head(`5a84031`)から現在のHEAD(`33c9095`)までの経路(`ba5469d`→`9f65a9e`→
`a9ca156`→`d78d2d9`→`33c9095`)は、**いずれもSources/Tests/Package.swift/Package.resolvedへの
変更が無い**(§2の分類表、全件確認済み)——`swift test`1118/1118合格・`check_architecture.sh`
既知2件のまま、という前回確認済みの検証結果は依然として有効であり、**今回新たに再実行する
必要は無い**。

## 4. 未検証範囲(正直な記録)

- **普段使い版Harness.appの実際のUI動作**: `d78d2d9`で起動クラッシュを修正し、`33c9095`で
  その修正を恒久化したが、**実際にチャットへ依頼文を入力して完了まで確認する実使用パイロット
  (`instructions/01〜03`)自体は、本セッションからは未実施のまま**(監督側のGUI操作経路で
  別途進行中、`DAILY-USE-APP-CRASH-FIX-AND-GUI-ACCESS-BLOCKER-20261228.md`§6参照)。
- **週次App ID上限仮説**: 依然として未確証のまま(`WEEKLY-APP-ID-LIMIT-PRIMARY-SOURCE-CHECK-20261228.md`
  参照、実機・新規App ID作成を伴う確証手段は引き続き禁止)。
- **root所有残滓18件**: ユーザー自身のsudo判断待ちのまま、未着手。

## 5. 承認判断に必要な材料(まとめ)

- **fast-forward可否**: 可能(§1、生出力で確認済み、競合・分岐なし)。
- **含まれる内容**: 4件全てeval文書+2新規scriptsのみ(アプリ本体のSwiftコードへの変更は
  ゼロ)——mainへの反映はドキュメント・ツールの追加のみであり、アプリの実行時挙動には
  一切影響しない。
- **検証状態**: 現在のHEADで`swift test`1118/1118合格・`check_architecture.sh`既知2件のまま
  (§3、再実行不要と判断、根拠明記済み)。
- **保護ファイル**: 4件いずれにも`scripts/package_release.sh`・`harness-remote-phase2-plan.md`
  は出現しない(§2の変更ファイル一覧で確認済み)。
- **113/150・Stage・realistic集計**: 4件とも既存集計に混ぜないことを明記済み(各自のファイルで
  確認可能)。
- **実行していないこと**: `main`の前進(`git update-ref`等)・マージ・リベースは一切実行して
  いない。ユーザーの承認を待つ。

## 既存指標との分離

本文書は新しい測定・コード変更を行っていない(確認作業のみ)。成功率113/150・realistic16〜28・
Stage結果・Glimmerフォールバック集計のいずれにも混ぜない。
