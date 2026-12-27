# 検証用データの棚卸し(測定以外の作業、2026-12-27(日))

監督指示(合成課題の追加測定は凍結中。main反映はユーザー承認待ちで保留。実使用テスト再実施の
手順確認・普段使い候補の検証材料整理・不要な検証用データの棚卸しを進める)への対応。

## 削除済み(自分がこのセッションで作った使い捨てスクラッチのみ、リポジトリ外・git管理外)

いずれも`eval/`配下の該当`RESULTS.md`へ転記済みで、削除前に内容の転記完了を確認した
(realistic16〜28は全てコミット済み)。**リポジトリ内のファイルは一切削除していない**(全て`/tmp`・
セッションのscratchpadディレクトリ)。

- `/tmp/r21-s221.json`〜`/tmp/r28-s293.json`(今回のセッションで`summary.json`を一時転記した
  コピー、計32ファイル、各4〜8KB)。
- `/tmp/gen_realistic17*.py`(5ファイル)・`/tmp/realistic1[6-9]-batch.log`・
  `/tmp/realistic19-s2*.log`・`/tmp/realistic20-s211.log`。
- `/tmp/realistic16-out`・`/tmp/realistic17-out`・`/tmp/realistic18-out`(各18〜19MB、計約56MB)・
  `/tmp/realistic19-apps`(空)。
- セッションのscratchpadディレクトリ内: `EvidenceValidationTests.swift`・`candidate2-demo`
  (SwiftData検証用のデモXcodeプロジェクト、224KB)・`gen_realistic18.py`・
  `run_realistic17_batch.sh`・`run_realistic18_batch.sh`・`run_task_clean_env.sh`。

## 見つけたが削除していないもの(私の判断で消してよい範囲を超えるため、報告のみ)

| 対象 | 容量 | 内容 | 判断 |
|---|---|---|---|
| `outputs/`(リポジトリ直下、`.gitignore`対象) | **2.1GB** | v0.9.194〜v0.9.276のローカルビルド83件(`.app`)+zip27件 | `HARNESS-APP-PROVENANCE-20261227.md`の証拠そのもの(最新版の署名時刻等)。古い版も含め、普段使い版の来歴を追う証拠として一部価値があるため、**削除は提案のみに留め、自分では消さない**。古い版(例: v0.9.24x台以前)をどこまで残すかは利用者の判断を仰ぐべき事項として記録する。 |
| `.build/` | 2.9GB | デバッグビルドキャッシュ | 再生成可能(`swift build`で復元)。通常の開発キャッシュであり「検証用データ」ではないため棚卸しの対象外と判断し、触れていない。 |
| `.build-release-arm64/`・`.build-release-x86_64/` | 349MB×2 | リリースビルドキャッシュ | 同上、再生成可能。触れていない。 |

## 棚卸しの結果、消さなかった理由の原則

- リポジトリにコミット済みの`eval/`配下(全体で10MB、過大ではない)は一切削除していない——各バッチの
  `RESULTS.md`・fixture・holdoutは、将来の監査で参照される一次証拠であり、「不要」と断定できる
  根拠が無い。
- `outputs/`はgit管理外だが、普段使い版の来歴調査で現に使った実データであるため、量が大きくても
  自分の判断だけでは削除しない。
