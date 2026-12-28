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

1. **(実施済み)** `outputs/Harness-manual-main-ba5469d.app`は2026-12-28に実際に起動し
   (PID 91191、稼働継続中)、`instructions/01〜03`のパイロットを完了・**両方とも合格**した
   (`eval/real-use-retest-20261227/records/20261228-01.md`・`20261228-02.md`、commit
   `2b59301`)。起動直後は`Harness_HarnessApp.bundle`(SwiftPM生成リソース)の同梱漏れで
   2回クラッシュしたが修正済み(`eval/coverage-audit-20261227/DAILY-USE-APP-CRASH-FIX-AND-GUI-ACCESS-BLOCKER-20261228.md`)。
   `OrchestratedRunSettings.checkout(containing:)`の検出ロジックも実ファイルで確認済み
   (`MAIN-AND-DAILY-USE-REFLECTION-20261228.md`)。
2. 主checkoutの`./.build/debug/Harness`を裸の実行体としてそのまま起動する代替も引き続き有効
   (同じくcheckout自動検出が働く構造、こちらは今回未使用)。
3. 過去の検証用ビルド(`outputs/Harness-manual-harness-remote-phase2-e7a0b9b.app`・
   `outputs/Harness-manual-origin-main-d1d6ad1.app`)は上書きせず残っているが、**いずれも
   `ba5469d`より古く、その後の一連の修正(preflight・P0・偽成功/誤分類修正3件等、および
   起動クラッシュ修正)を含まない**ため、使わないこと。
4. ユーザー側で`scripts/package_release.sh`を実行し、正式な新規パッケージを作る経路も
   引き続き有効(署名済みの配布可能な版が要る場合)。

パイロットの正確な書き込み先の決まり方は`WRITE-TARGET-PROCEDURE-20261228.md`参照
(`/tmp`はファイル選択ダイアログで選べず、実際には`~/trial-notes-20261228-01`・`02`を使った)。
