# 実使用再テスト準備一式(2026-12-27(日))

監督指示に基づく準備。合成評価(realistic16〜28)とは完全に別建てで扱う
(成功率113/150・Stage結果・Glimmerフォールバック集計には混ぜない)。

## 構成

- `trial-project-template/`: 使い捨ての新規お試しプロジェクト雛形(`TrialNotes`、SwiftPMパッケージ)。
  実在の本物のプロジェクトは使わない(復旧手段が不要な形)。実行のたびに`/tmp`等へ複製してから使い、
  本体はコミットされたまま残す。
- `instructions/`: 依頼文セット。`01`・`02`が主系統(普段どおりの自然で曖昧な書式)、`03`が対照
  (realistic16〜28同様の明確な書式)。
- `records/TEMPLATE.md`: 記録テンプレート。実行のたびにコピーして`records/<日付>-<連番>.md`として
  使う。
- `CRITERIA.md`: 合否基準(人による判定、holdoutテストは使わない)。
- `CHECKLIST.md`: 実行手順チェックリスト。

## 前提ドキュメント(重複させていない)

- `../coverage-audit-20261227/REAL-USE-RETEST-PROCEDURE-20261227.md`: 開始前提条件・安全範囲・
  このセッションでできること/できないこと。
- `../coverage-audit-20261227/HARNESS-BUILD-STATUS-AND-RETEST-DECISIONS-20261227.md`: 使うべき
  ビルドの判断(既存outputsは不十分、新規パッケージが必要)。
- `../coverage-audit-20261227/PACKAGE-RELEASE-ALTERNATIVE-INVESTIGATION-20261227.md`:
  package_release.shを使わない代替経路の調査(無い、という結論)。

## 開始に必要な残りの操作(このセッションでは実施しない)

1. ユーザー側で`scripts/package_release.sh`を実行し、新規パッケージ(`origin/main` = `d1d6ad1`
   相当)を作る。
2. そのビルドでHarnessを実際に起動する(このセッションからは行わない)。
3. `CHECKLIST.md`に沿って、`instructions/01`から順に実行する。
