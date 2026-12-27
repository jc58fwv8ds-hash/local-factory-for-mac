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
- `../coverage-audit-20261227/PACKAGE-RELEASE-ALTERNATIVE-INVESTIGATION-20261227.md`(訂正版):
  package_release.shを使わない代替経路の調査——初回の「無い」という結論は撤回済み。裸の実行体
  (`.build/debug/Harness`)なら主系統が成立することを確認し、`.app`形態での自動検出欠落
  (`OrchestratedRunSettings.checkout(containing:)`)は`Sources/HarnessApp/OrchestratedEditService.swift`
  側で汎用修正済み(2026-12-27)。

## 使うビルド(2026-12-28更新: mainへの反映・普段使い版の再ビルド完了後)

**ユーザー承認済みでmainが`ba5469d`まで前進し(`MAIN-AND-DAILY-USE-REFLECTION-20261228.md`参照)、
同じコミットで普段使い版`outputs/Harness-manual-main-ba5469d.app`を再ビルド済み。** 以後はこれを
主候補として使う(`scripts/package_release.sh`は使っていない)。

1. **(推奨)** `outputs/Harness-manual-main-ba5469d.app`を起動する。由来は`main`/
   `harness-remote-phase2`の共通HEAD `ba5469d`(2026-12-28ビルド)。`OrchestratedRunSettings.
   checkout(containing:)`に実際にこの`.app`の実行体パスを渡し、checkoutルート
   (`/Users/yuta/Tools/local-factory-for-mac`)が正しく返ることを確認済み(一時テストで直接
   呼び出し、復元・未コミット——`MAIN-AND-DAILY-USE-REFLECTION-20261228.md`参照)。**これは
   検出ロジックの確認であり、実際に起動してUIが動作することの確認ではない**(本セッションの
   標準制約によりHarness.app自体は起動していない)——起動確認はユーザー/Eden側で初めて行う
   ことになる。
2. 主checkoutの`./.build/debug/Harness`を裸の実行体としてそのまま起動する代替も引き続き有効
   (同じくcheckout自動検出が働く構造)。
3. 過去の検証用ビルド(`outputs/Harness-manual-harness-remote-phase2-e7a0b9b.app`・
   `outputs/Harness-manual-origin-main-d1d6ad1.app`)は上書きせず残っているが、**いずれも
   `ba5469d`より古く、その後の一連の修正(preflight・P0・偽成功/誤分類修正3件等)を含まない**
   ため、今回のパイロットでは使わないこと。
4. ユーザー側で`scripts/package_release.sh`を実行し、正式な新規パッケージを作る経路も
   引き続き有効(署名済みの配布可能な版が要る場合)。

いずれかで起動した後、`CHECKLIST.md`に沿って`instructions/01`から順に実行する。
