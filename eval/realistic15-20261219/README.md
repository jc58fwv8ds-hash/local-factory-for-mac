# 実作業寄り課題 第15バッチ（2026-12-19（土）未明作成）

未見の型10件（s-166〜s-175）。参照解決・優先順位付き式・経路復元など
中規模寄りの課題。第14バッチ後のProduct条件（examiner既定ON）で測る。

| id | 型 | 内容 |
|---|---|---|
| s-166 | 簡易スプレッドシート | 循環参照、多段参照 |
| s-167 | 注文処理（2ファイル） | 同一品目の合算判定 |
| s-168 | スケジュール | 除外タスクで時刻が進まない |
| s-169 | 到達経路 | 最短・辞書順同点 |
| s-170 | クーポンと税（2ファイル） | 割引上限 |
| s-171 | 段落整形 | 余り空白の左優先配分 |
| s-172 | 集合演算 | 演算子優先順位 |
| s-173 | 空き時間 | 勤務時間での切り取り |
| s-174 | 登録検証（2ファイル） | メール形式の各条件 |
| s-175 | 迷路経路 | 最短・辞書順同点 |

検証: `python3 validate_suite.py --dynamic --candidate ../..`（各課題5変種）。

## 結果（2026-12-19（土）05:57、Product条件）
- 9/10 PASS、累計113/150=75.3%（条件差・難易度未統一、改善の証明ではない）。
- 失敗はs-171（段落整形）の偽成功: 余り空白を右側優先で配分していた。
  examinerの仮説生成はこの不具合を正確に言い当てたが、生成した
  ブラインドテスト2件の期待値自体が誤りで failuresNotConfirmed となり
  修理に進まなかった。検出は正しく、テスト生成が弱い事例。
- s-175はコンパイル修理で回復して合格。
- 対策として、examinerが述べた反例を必ずテストブロックへ変換する
  変換呼び出しを追加（BatchExaminerStage）。s-171再測2回: 1回目は
  replanRepeatedでexaminer未到達、2回目は反例テスト3件が生成され
  余り空白の配分方向を突くテストも含まれたが、ブラインド再計算が
  unclearで未確認のまま偽成功が残った。変換は機能し、確認側が弱い。
- s-171再測3回目もholdout不合格（examiner outcome: failuresNotConfirmed）。
  反例変換後も確認側が弱く、偽成功は未解消。
- 確認側の真因2件を修正: (1) ブラインド値比較 normalized が文字列内空白まで
  消し、空白配分だけ違う期待値/実測値が同一化してunclear固定だった。
  文字列内空白を保持。 (2) examinerテストのクラッシュで全件未完了でも
  examinerPassedになっていた。1件ずつ隔離再実行し単独クラッシュを
  合成失敗としてブラインド再計算へ回す。単体15件合格。
- 修正後s-171再測2回はいずれもholdout不合格（偽成功残存）。1回目は
  クラッシュでexaminerPassed（修正2の発見）、2回目はexaminer期待値自体が
  複数誤りでfailuresNotConfirmed（test_wrong 3件はブラインドが正しく棄却）。
  機構の穴は塞いだが、examiner期待値の正確さは未解消。

## 追記7（2026-12-19（土）夜、examiner期待値の逆算検証）
- 残る穴は確認側ではなくexaminerが書くexpect:の期待値そのものの正確さと
  特定。`reverifyExpectations`を追加：examinerが書いた各`#expect(x == y)`の
  yを、書いた本人とは独立な呼び出しで（既存ブラインド再計算と同じ手法で）
  もう一度導出し、一致しなければ2回目を試し、2回とも不一致ならそのテスト
  関数ごと実行前に削除する。課題固有分岐なし、単一生成で期待値を確定しない
  二段構え。単体テスト追加、`swift test --filter TaskOrchestratorTests`合格。
- 実機再測1回目（`HarnessKernelPilot --suite-task`、Product条件、rem5/Qwen4）：
  examinerが初めて本物の不具合（2件）を確認し修理に進んだ（過去は
  failuresNotConfirmedで修理未発動）。しかしholdoutはFAIL継続
  （falseSuccess: true）。原因を特定：reverifyExpectationsがcompact形式の
  構造化フィールド（`compactTests`の`expect:`）だけをフックしており、
  compactのテストが尽きて自由形式Swiftフォールバックに落ちた際は素通し
  だった。フォールバックが生成した1関数内に2つの`#expect`（1つ正しい・
  1つ誤り）が同居し、誤った方が3巡の修理を空費させ、3巡目で本物の不具合
  （オーバーロング単語でのnegative count trap）を正しく直していたにも
  関わらず、誤expectationのテストだけが残り続けて全体がロールバックされ、
  正しい修正も巻き添えで失われた。
- 汎用能力として再実装：`reverifyExpectations`を`compactTests`の構造化
  フィールドから切り離し、組み立て済みSwiftソースを直接正規表現で走査する
  `expectationLiterals`に変更。compact・反例変換・自由形式Swiftのどの生成
  経路でも、1関数内の複数`#expect`すべてを拾う。この穴の形を再現する単体
  テストを追加。
- 実機再測2回目：examinerが2サイクルで合計6件の誤expectationを検出・削除
  （書いた値と独立導出値の両方を記録）しつつ、サイクル1で本物の不具合を
  確認・修理・適用（examinerRepair、ロールバックされず）、サイクル2の
  再examinationはexaminerPassed（新たな不具合なし）。
  結果：**holdout PASS、falseSuccess: false、proxySuccess: true**。
  s-171について、Product条件での再測v2において偽成功状態の解消を確認した
  （一般的な解決宣言はしない。チャッピーレビュー2026-12-19(b)の表現に訂正）。

## 追記8（2026-12-19（土）夜〜12-20（日）未明、batch15残り9件の回帰再測＋チャッピーレビュー対応）
- チャッピー（ChatGPT Classic）のレビュー全文を監督経由で取り込み。詳細な
  取り込み・見送りの判断理由は `~/factory-claude-resume-report-20261219.md`
  の3c節参照。ここでは結果のみ記す。
- **実データで2件の実バグを発見・修正**（いずれも batch15 回帰再測の実行結果
  を監査して判明。仮説ではなく実測）:
  1. `expectationLiterals`の行アンカー正規表現が、invariant形式の
     `#expect(cond ? result == a : result <= b, "message")`のternary内の
     `==`を誤認識し、無関係なinvariantテストを誤ってdropしていた
     （s-167で確認）。balanced paren/bracket/brace/string-literal走査の
     パーサへ置換。
  2. reverifyExpectationsの「2回の独立derivation」が両方とも
     `recheckTemperature`（0.0、貪欲復号）で実行されており、事実上
     決定論的な再生で独立した検証になっていなかった。s-167の実データで、
     書かれた期待値（`observed == 700`）がreference実装と一致していた
     にも関わらず両方のderivationが誤って棄却する様子を直接観測
     （チャッピーレビュー(a)①の指摘が実測で確認された）。2回目の
     derivationのみ`reverificationSecondOpinionTemperature`(0.5)に変更。
- **batch15残り9件（s-166〜s-170、s-172〜s-175）の回帰再測完了**:
  holdout 9/9 PASS、falseSuccess 9/9 false。退行は確認範囲内ではゼロ。
- **reverified削除22件の事後監査**（課題のreference実装と照合する専用
  オフラインツール`eval/examiner-audit-20261219/audit_false_positives.py`
  を実装・s-171データで検証後に使用）: s-166の7件は証拠ファイルなく監査
  不可能（旧バイナリにevidence書き出し機能が無かった）。s-167（上記2バグ
  修正前のバイナリ）の2件は**両方とも問題あり**（1件誤認識、1件false
  positive）。修正後バイナリで実行されたs-168・s-172・s-173・s-175の
  13件は**false_positiveゼロ**（全てcorrect_drop）。サンプル数が少なく
  「修正で偽陽性率ゼロになった」と断定はしない。
- 低リスク群サンプリング（`LowRiskSampling`）・偽陽性率/修理退行率の
  オフライン監査ツール3本・修理毎巡の証跡保存を実装（いずれも
  production判断ロジックには影響しない計測基盤、または正規表現/温度の
  2バグ修正）。
- **未解決として残したもの（チャッピー「譲れない3点」のうち）**:
  ①独立derivationの相関誤り測定（真に異なる計算手法での検証、温度分離は
  部分対策に留まる）、②修理の部分採用（per-bug独立隔離、設計のみ記載・
  未実装）。次回セッション最優先候補。
- 実機・GUIの動作確認は一切していない。テストデータ
  （work/配下の該当9件＋holdout、/tmp出力）は実行後に削除済み。
  このバッチの再測結果は累計150件には混ぜない。

## 追記9（2026-12-20（日）未明、チャッピー2回目レビューによる集計訂正）
- 追記8の集計値（22件・15件・13件）は**手集計の誤り**。正しくは
  19件・11件・9件（`eval/examiner-audit-20261219/batch15-regression-log/
  aggregate.py`で自動生成、手集計はしない運用に変更）。s-168は進捗表通り
  pre-fixバイナリで実行されており、post-fixグループに含めていたのは
  記述矛盾だった。post-fix（parser修正・温度分離とも適用後）の監査対象は
  9件でfalse_positiveゼロ、95%信頼区間上限28.3%（13件に基づく誤った
  20.6%ではない）。詳細は`~/factory-claude-resume-report-20261219.md`
  3c節末尾参照。
- 「退行ゼロ」は限定表現に訂正: 今回の9件では最終結果の退行は確認されな
  かったが、実行中にバイナリを5回更新しており、最終HEAD固定での統一条件
  回帰試験は未実施。
- 次のチャッピー「開始条件3点」順で進行中: ①集計整合性確定（完了、本追記）
  ②独立derivationの相関誤り測定（実施中、ReverificationCorrelationLiveTests）
  ③最終HEAD固定での回帰再測（相関誤り対策・修理部分採用の後に実施予定）。
