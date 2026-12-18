# 構造化診断・再計画重複検出 実装と再測（2026-12-19（土）未明）

チャッピー回答2（eval/review-batch10-20261218/answer2.md）の次優先①②を実装。
第10バッチ凍結結果（6/10、累計68/100）は不変。再測は別実験。

## 実装（620ade0、da1fa5c）
- ① ExaminerRepairDiagnosis: 実測値の構造化ブロック（test/kind/expression/
  expected/observed/verification、invariantはrule/violations）を修理側へ。
  修理前にCAUSE/LOCATION/FIX_PLAN/RECHECKの4行明示（欠落2項目以上は1回だけ
  再要求）。診断には汎用次元点検（包含/除外・順序同点・境界・無効空・
  表現単位）を含む。2巡目以降は前巡診断・修理後観測値を提示。
  同一修正再提出（コメント/空白/行順差のみ、類似度>=0.95かつ数値・演算子差なし）
  は適用せず却下。巡ごとに診断・類似度・観測値をrepairRoundsへ記録。
- ② RuntimeRepair.changeSimilarity/isNearDuplicate（変更行トークン多重集合
  Jaccard、演算子・数値もトークン化）、RequirementCoverage.planSimilarity
  （rationale除外）。再計画の近重複は完全一致と同じ停止条件。
  計画段階内でも類似度記録＋重複時の次元変更要求。
  検証失敗フィードバックは段階的開示（失敗の事実＋抽象次元の再点検要求、
  保護テスト内容は不開示）。
- 計画類似度による遮断は再測で有害と判明し撤回（da1fa5c）: s-117で
  計画0.92/変更0.98のattempt 2を遮断し実行予算切れ。記録のみとした。
- 単体テスト新規7件合格（構造化・パース・近重複・計画類似度・次元提示）。
  関連既存テスト（examiner 14件、RequirementCoverage等）合格。

## 再測（rem5/Qwen4、examiner既定ON、電池52%→35%、AC断続、環境無効なし）
1回目（620ade0）: s-117 実行予算切れ、s-122 failed:compile、s-124 holdout合格
（examinerPassed）。
2回目（da1fa5c）:
- s-117 holdout合格（227秒）。examiner検出・確認→構造化診断1巡目で修理適用。
  検出→修理成功を初めて巡記録付きで確認。
- s-122 偽成功のまま（427秒、holdout不合格）。examinerがCRLF＋invariantを
  検出・確認、修理3巡でexaminerテスト合格。診断は1・2巡目誤認→3巡目で
  CRLF書記素結合の機構を特定。隠し別ケースで依然不合格。
  修理採用条件（ビルド＋既存＋examinerテスト合格）だけでは偽成功を防げない
  ことが残課題。

## チャッピー
レビュー依頼md（request.md）作成済み。ChatGPTアプリ操作の承認カードが
00:36頃タイムアウトし送信できていない。承認が得られ次第、チャットモードで
md添付送信し回答をanswer.mdへ記録して取り込む。

## 未実施
- 未見第11バッチ: 電池35%・放電中のため重い測定は絞り、今回は見送り。
  電源が安定してから、Core/Product分離とexaminer寄与内訳付きで実施する。

## 追記（同日未明、再審査とanchor再試行）
- 修理適用後の再審査（3a43c82）: examinerテスト合格だけでは偽成功を防げない
  s-122結果を受け、修理適用後に新しい独立シナリオテストで再審査し、
  確認されたらもう1巡修理する（最大2巡、examinerCyclesに巡記録）。
- examiner修理のanchor再試行（2e5ef45）: s-122再測で検出・確認後に
  修理提案がambiguousAnchorで却下され全ロールバックしたため、提案段階と
  同じくanchor診断付きで1回再提案する。
- s-122追加再測2件: 1件目は上記anchor却下で偽成功（260秒）。
  2件目は検証失敗→再計画→検証失敗→同一変更再提出（変更類似度0.997）を
  重複検出で停止（244秒、failed:replanRepeated）。再審査・anchor再試行の
  実地発動は未確認で、分散が支配的。電池はAC充電に転じ42%まで回復。
