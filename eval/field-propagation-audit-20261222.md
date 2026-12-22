# kpi.json全フィールド伝播監査 (P0、chappy review stage123-full指定)

chappyの指定した3層(①実際の実行状態=`Sources/TaskOrchestrator/*.swift`で生成・更新される
`BatchRunRecord`のフィールド、②中間保存=`result.json`、③最終計測データ=`SuiteTaskRunner.swift`
が出力する`kpi.json`)を、chappyが確認対象として明示した9項目についてフィールド単位で
突き合わせた。

## 前提: `BatchRunRecord`が持つフィールドの全量

`Sources/TaskOrchestrator/*.swift`から`record["..."]`/`record.append("...", ...)`/
`BatchRunRecord(... values: [...])`で書き込まれるキーを機械的に列挙したところ、
約90種類存在する(`grep`での網羅、本文書末尾の「監査対象外とした範囲」参照)。このうち
chappyが依頼文で明示した9項目に対応するものだけを本監査の対象とした——全量を1件ずつ
突き合わせることはしていない(範囲を明言する)。

## 監査テーブル

| 項目(chappy指定) | 生成元(①) | 中間保存(②) | kpi.json出力(③、監査前) | 複数回発生時の扱い | 判定 |
|---|---|---|---|---|---|
| examinerCheck | `BatchExaminerStage.swift`(examine完了時)、`BatchExaminerStage+Repair.swift`(repair完了時、上書き) | `result.json`に保存 | 出力あり(6fe8921) | **上書きされる**(repair()が狭い辞書で上書き)。ただし examinerExaminations/examinerCycles で緩和(下記) | **OK**(緩和策込みで完結。examinerCheck単体だけを見ると上書きの限界があることは明記) |
| examinerCycles | `BatchExaminerStage.swift`(followUpの各サイクル後、repair()呼び出し後にappend) | 保存 | 出力あり(9218c5d) | 配列で全サイクル保存、上書きなし | **OK** |
| examinerRepair | フィールドではなく`recoveryActions`配列への文字列値("examinerRepair"/"examinerRepairPartial"/"examinerAnchorRepair") | 保存 | `recoveryActions`は出力あり(6fe8921以前から) | 配列で全件保持 | **OK**(発火の有無は見える。実行結果の詳細はexaminerCheck/examinerCyclesとの突合が必要、下記「残課題」) |
| repairRounds | `BatchExaminerStage+Repair.swift`のrepair()内、examinerCheck/examinerCyclesのネスト値として保存 | 保存 | examinerCheck/examinerCyclesの一部として出力あり | 配列で全ラウンド保持 | **OK**(今回s-198のライブ実行で実際に`repairRounds`が正しく出力されることを確認済み、Stage 3 RESULTS.md参照) |
| repair結果(成功/失敗/未実行) | examinerCheck.outcome / examinerCycles[].outcome の文字列(例: "applied round 1", "rolledBack round N (...)") | 保存 | 出力あり(上記経由) | 同上 | **OK**(ただし構造化enumではなく自由文字列のパース依存。利便性の課題として別途記録、修正は本監査の範囲外) |
| counterexample | examinerCheck.assumptions内の自由文(ASSUMPTION/COUNTEREXAMPLE形式) | 保存 | 出力あり(examinerCheckの一部) | 配列で全件保持 | **OK**(構造化されていない点は上と同じ利便性の課題) |
| replan(発生と理由) | 発生: `recoveryActions`(`clauseReplan(...)`等)。理由の詳細: `BatchCoverageStage.swift`の`uncoveredClauseIDs`/`finalClauseCoverage`/`clauseReplanCount`/`coveragePlans`/`planSimilarities`/`planContradictions`、`BatchRequirementGate.swift`の`requirementVerification`、`objectiveClauses` | 保存 | **出力なし(監査前)** | 配列/辞書で保持 | **NG → 本監査で修正**(下記) |
| healthGate | 成功時: `TaskOrchestrator.swift`の`preTaskHealth`(record作成時に設定)。失敗時: `result.json`自体が作られず、`environment-invalid-<stamp>.json`という別ファイルにのみ記録(設計上の制約、下記「構造的な限界」) | 成功時は保存。失敗時は保存されない(別ファイル) | **出力なし(監査前)**。加えて`environmentClassification`というフィールド名がkpi.jsonのコピー一覧とkpi.pyの除外ロジック両方で参照されているが、**どこにも書き込まれていない(死んだ参照)** | — | **NG(2件) → 1件は本監査で修正、1件は構造的制約として記録** |
| variant(current/baseline識別) | `eval/provenance.py`が`--candidate`のgit commitとビルド済みバイナリのsha256から算出 | `kpi["provenance"]`として保存 | 出力あり(provenance機構、record経由ではない) | 条件セットごとに1つ | **OK** |

## 本監査で実施した修正(コミット前)

`Sources/HarnessKernelPilot/SuiteTaskRunner.swift`のkpi.jsonフィールドコピー一覧に以下を追加
(6fe8921/9218c5dと同じ、既存のrecordフィールドを可視化するだけの機械的な追加、挙動変更なし):

```
"uncoveredClauseIDs", "finalClauseCoverage", "clauseReplanCount", "requirementVerification",
"objectiveClauses", "coveragePlans", "planSimilarities", "planContradictions", "preTaskHealth"
```

## 修正しなかった項目とその理由

1. **`environmentClassification`の死んだ参照**: `SuiteTaskRunner.swift`のコピー一覧と
   `eval/b5-runner/kpi.py`の除外ロジック(`r.get("environmentClassification") == "ENVIRONMENT_INVALID"`)
   の両方がこのフィールドを参照しているが、`record`のどこにも書き込まれていない。**実害はない**
   ことをライブ実行で確認した——`environmentInvalid`の分類は実際には`kpi["runError"]`
   (`SuiteTaskRunner.swift`のcatch節が`String(describing: error)`で設定)経由で正しく機能して
   おり、`kpi.py`の除外条件は`or "environmentInvalid" in str(r.get("runError", ""))`という
   フォールバックで実際にカバーされている(本監査中、健康ゲート失敗を一度ライブで踏み、
   `environmentClassification: None`かつ`runError: "environmentInvalid"`であることを直接確認)。
   死んだ参照ではあるが誤動作はしていないため、本監査では**記録のみ**とし、修正は見送った
   (削除するか正しく配線するかはStage 4より後の判断に委ねる)。
2. **pre-task健康ゲート失敗時の`result.json`不在**: `TaskOrchestrator.swift`の
   `runTaskLogged`は、pre-task健康ゲートが失敗すると`record.save()`に到達する前に
   `Failure.environmentInvalid`をthrowする。つまり**健康ゲート失敗時は`result.json`自体が
   最初から存在しない**。この場合の詳細(decodeChunksPerSecond等)は`environment-invalid-<stamp>.json`
   という別ファイルにしか残らず、kpi.jsonへ一切伝播しない。これはフィールドコピー一覧の
   修正では直せない構造的な制約であり、直すには「健康ゲート失敗時も最小限のresult.jsonを
   書く」という制御フローの変更が必要になる。本監査の対象(フィールド伝播)を超える変更であり、
   リスクも一段高いため、**今回は実施せず、構造的な限界として記録する**にとどめた。
3. **`repair結果`/`counterexample`が自由文字列である点**: 情報は伝播しているが、構造化
   されていないため、集計スクリプトを書く際にパースが必要になる。P0(伝播漏れ)の問題ではなく
   利便性の課題であり、本監査の範囲外とした。

## ライブ検証(値の伝播確認)

静的なフィールド一覧の一致だけでなく、実際に値が伝播することをs-199(Stage 3)で確認した。

1回目は`preTaskHealthGate`で失敗(`runError: "environmentInvalid"`)。このとき
`environmentClassification`は`None`のままだった——「修正しなかった項目」1.で記した
死んだ参照を、このライブ失敗自体が実例として裏付けた。

2回目は成功(754秒、proxySuccess: true)。新規追加した9フィールドの値を確認:
- `preTaskHealth`: `{"measurement": {"chunks": 170, "decodeChunksPerSecond": 23.69, ...,
  "healthy": true}, ...}` — 修正前はこの情報が一切見えなかった。decodeChunksPerSecondが
  23.69という、本セッション中に何度も`preTaskHealthGate`を落とした値(23〜37)と同程度の
  水準でも「healthy: true」と判定されている(基準値`reference`が直近の健全な実行から動的に
  決まるため)。これはhealthGateの可視化が実際に意味のある情報を運ぶことの直接証拠である。
- `objectiveClauses`: 指示文を節(C1〜C7等)に分解した構造化データが実際に出力された。
- `coveragePlans`: 実際のプラン試行(`attempt-1`、`requirements`配列)が出力された。
- `requirementVerification`: `{"status": "PENDING", "requiredItems": [...]}` が出力された。
- `finalClauseCoverage`: `"7/7"`、`uncoveredClauseIDs`: `[]`、`clauseReplanCount`: `0`
  (この実行はreplanが起きなかったケース)。
- `planSimilarities`/`planContradictions`: `null`(この実行では発生しなかったため)。
  replanが実際に起きるケースでの非null値は、本監査の範囲では未確認(次のreplan発生時に
  自然に埋まる、安全なnull伝播であることは確認済み)。

`swift build`成功、`HarnessKernelTests`全件(15/15)回帰なし確認済み。

## 監査対象外とした範囲(明言)

`BatchRunRecord`には他にも約80のフィールドが存在する(例: `contextBytes`, `targetCandidates`,
`selectedFiles`, `readOnlyEvidence`等、主にコンテキスト選択・ターゲット発見の内部処理)。
これらはchappyの9項目チェックリストに含まれておらず、examiner/repair/replan/healthGate/
variantという本評価プログラムの中核的関心事とは独立した領域であるため、本監査では
突き合わせていない。全量監査が必要と判断されれば、別途実施する。
