# 古いビルド/テスト残滓の棚卸し削除(2026-12-28(月))

ユーザー指示に基づく。保護ファイル(`scripts/package_release.sh`・`harness-remote-phase2-plan.md`)
には触れていない。進行中のpreflight/P0/Clarify作業は、削除後に該当テスト(23件)を再実行して無傷
であることを確認済み。

## 容量(削除前後)

| 対象 | 削除前 | 削除後 |
|---|---|---|
| `outputs/`(リポジトリ直下、gitignore対象) | 2.2GB | **1.3GB** |
| `.build-release-arm64`・`.build-release-x86_64` | 349MB×2(計698MB) | **0(削除)** |
| `.build`(通常デバッグビルドキャッシュ) | 2.9GB | 2.9GB(**変更なし**、理由は後述) |

## outputs/配下: 削除したもの・残したもの

- **削除**: `Harness-v0.9.248〜273.app`のうち、自分(yuta)が所有していた6件
  (`248,250,251,252,253,254`)と、所有者に関わらずzipが自分所有だった古い版のzip一式
  (削除成功分の`.app.zip`、計24ファイル相当)。
- **削除できなかった**: `Harness-v0.9.255〜266.app`・`Harness-v0.9.268〜273.app`
  (計18件、各59〜63MB)は**root所有**(`stat -f "%Su"`で確認)で、`rm -rf`が`Permission denied`で
  失敗した。`sudo`での強制削除は、権限昇格を伴う不可逆操作であり、本指示だけでは判断できない
  (いつ・どのプロセスがroot権限で書き込んだか不明)ため、**自分の判断では実行していない**。
  削除する場合はユーザー自身に`sudo rm -rf`等をお願いする必要がある。
- **残した(現行候補・証拠文書が参照)**:
  - `Harness-v0.9.274.app`(+`.zip`): `eval/real-use-20261223/EDEN-RESULT-20261226.md`が
    sha256付きで具体的に参照。
  - `Harness-v0.9.276.app`(+`.zip`): `HARNESS-APP-PROVENANCE-20261227.md`等、複数の証拠文書が
    「現行の普段使い版」として参照。
  - `Harness-manual-origin-main-d1d6ad1.app`: 修正前コード(`checkout(containing:)`)のビルドとして
    `HARNESS-BUILD-STATUS-AND-RETEST-DECISIONS-20261227.md`・`PACKAGE-RELEASE-ALTERNATIVE-
    INVESTIGATION-20261227.md`が比較対象として参照。
  - `Harness-manual-harness-remote-phase2-e7a0b9b.app`: 修正後コードのビルドとして同文書群が
    実使用再テストの現行候補として参照。

## `.build`系キャッシュ: 削除したもの・残したもの

- **削除**: `.build-release-arm64`・`.build-release-x86_64`(リリースビルド専用、本セッションの
  通常の`swift build`/`swift test`では一切使わない、`package_release.sh`実行時にのみ再生成される
  キャッシュ)。
- **残した**: `.build`(デバッグビルドキャッシュ、2.9GB)。今回のpreflight/P0/Clarify作業を含め、
  本セッションの全ての`swift build`/`swift test`がこれに依存しており、削除すると次回ビルドが
  フルリビルド(実測で数分規模)になる——「現在のpreflight作業を壊さない範囲で」という指示に
  従い、**意図的に残した**(いつでも再生成可能で、消しても安全ではあるが、直近の作業効率を優先)。

## `/tmp`の課題作業コピー: 削除したもの・触れなかったもの

- **削除**: 今回のセッション(preflight/P0/Clarify検証)で自分が作った一時ログ9件
  (`preflight-full-test.log`・`preflight-full-test2.log`・`p0-full-test.log`・
  `clarify-full-test.log`・`stageA〜D-full-test.log`・`stageA-swift-test.log`)。
- **意図的に触れなかった**: `/tmp`は多数の他プロセス・他セッション(`eden-*`・`gta-build*`・
  `pipboy-*`・`glimmer-*`・`adobegc.log`・`electron-download-*`等、Local Factoryと無関係な大量の
  ファイル)が共用する領域であり、どれが安全に消せるかを自分の判断だけで決めることはできない
  ——**自分が今回の作業で作成したと確認できたファイルだけ**を削除し、それ以外は一切削除していない。

## 結論

容量削減: `outputs/`で約900MB、`.build-release-*`で約698MB、合計**約1.6GB**。root所有の18件
(推定約1.1GB相当)は権限不足のため未削除——ユーザー自身の`sudo`操作が必要であることを明記する。
