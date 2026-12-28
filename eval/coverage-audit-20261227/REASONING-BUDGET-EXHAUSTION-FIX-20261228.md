# 試行2回目の停止確定・emptyResponse反復の原因切り分け・Factory本体の汎用修正(2026-12-28(月))

監督指示(2026-12-28 17:05 JST)への対応。対象プロジェクトを手で編集してメモ機能を実装する
ことはしていない(実制作の偽装になるため)。稼働中Harness(PID 61774)には触れていない。
新規合成測定・新規bundle ID/App ID・実機installは使用していない。保護ファイル2件・root所有
残滓には触れていない。

## 1. 試行2回目の経過確定(偽成功にしない)

`~/Library/Application Support/Harness/model-calls/2026-12-28.jsonl`(読み取り専用で確認、
UTC表記、JST=UTC+9)から再構成した事実:

```
06:49:34Z(15:49:34 JST) 114.7秒 成功 promptTokensEstimate=7454 maxTokens=4096
06:49:45Z(15:49:45 JST)   9.3秒 emptyResponse promptTokensEstimate=1275 maxTokens=256
06:56:59Z(15:56:59 JST) 121.9秒 emptyResponse promptTokensEstimate=8771 maxTokens=4096
06:58:55Z(15:58:55 JST) 111.5秒 emptyResponse promptTokensEstimate=8771 maxTokens=4096
07:00:50Z(16:00:50 JST) 111.5秒 emptyResponse promptTokensEstimate=8771 maxTokens=4096
(~43分の間隔——この間にGeneratedPlantRoundTripTests.swiftが16:40に更新されたと監督確認済み、
 オーケストレーターのステージ内部で起きたこと、実プロジェクトへの書き込みではない)
07:43:13Z(16:43:13 JST) 125.5秒 emptyResponse promptTokensEstimate=7455 maxTokens=4096
07:45:12Z(16:45:12 JST) 114.4秒 emptyResponse promptTokensEstimate=7455 maxTokens=4096
07:47:07Z(16:47:07 JST) 111.2秒 emptyResponse promptTokensEstimate=7455 maxTokens=4096
```

- 対象プロジェクトのソース(`ShokubutsuMizuyariKanriSuru4`配下の実コード)は2026-12-23以降
  変更なし、メモ機能の実装は無し(監督確認済み、本セッションでも手を加えていない)。
- `records/20261228-01.md`の「試行2回目」欄は13:37から未記入のまま、稼働中PID 61774は
  CPU 0.0%(新しい生成が起きていない)。

**確定: 試行2回目は、GUI側の確認・承認待ちで止まっていたのではなく、`emptyResponse`系の
失敗が繰り返され、依頼を完了できないまま停止した。** `records/20261228-01.md`へこの事実を
そのまま記録する(下記§4)。

## 2. emptyResponse反復の原因切り分け(経路ごと、全て証拠付き)

### 試した経路

| 経路 | 内容 | 結果 |
|---|---|---|
| rem5サーバーの健全性 | `curl http://127.0.0.1:8088/health` | `{"status":"ok"}`——サーバー自体は正常稼働。サーバー障害ではない。 |
| 出力上限 | ログの`maximumOutputTokens`(4096)と`promptTokensEstimate`(7454〜8771) | 上限自体は他の成功例(04:11:12Z・05:09:33Z、promptTokensEstimate 5043〜12969で成功)と同程度——出力上限の値そのものが原因ではない。 |
| **rem5への直接診断リクエスト(実際に送信、生出力で確認)** | Harnessと同じ`chat_template_kwargs:{"reasoning_effort":"low"}`を使い、意図的に小さい`max_tokens`(80)で、コード修正を頼む似た内容のプロンプトを`curl`で送信 | **`delta.reasoning_content`だけが20個以上連続して返り、`delta.content`は一度もnull以外にならず、最終的に`finish_reason:"length"`で終了(`[DONE]`)。つまり「考える」だけで出力上限に達し、本文は一度も生成されなかった。** |
| thinking消費 | 上記の診断結果 | **これが根本原因と確定**(下記§3で詳述)。 |

### 確定した根本原因

`Sources/HarnessCore/InferencePayloadEncoding.swift`のコメント(2026-12-26/27付、既存)に、
「`reasoning_effort: low`は完全に黙らせるのではなく減らすだけ」「短中規模プロンプトで
44〜276文字程度に収まることを確認済み」と記録されていたが、**この測定は小さいプロンプト
でのものであり、実際のXcodeプロジェクトの複雑な複数ファイル編集(今回は7000〜8700トークン
規模)では、`reasoning_effort: low`でも考える処理だけで4096トークンの出力上限を使い切り、
本文が一切生成されないケースがあることを、実際のrem5サーバーへの直接リクエストで確認した**。

`Sources/HarnessCore/InferenceStreamParser.swift`の`openAIContent`は`delta.content`のみを
読み、`delta.reasoning_content`を一切見ていなかったため、この状態は「サーバーが何も返さな
かった(`emptyResponse`)」と**見分けがつかない形で**扱われていた——実際には「本文を生成する
前に出力上限に達した」という別の原因であり、既存の`GenerationRetryPolicy`
(「同じ理由の失敗を繰り返したら止める」)等の仕組みからも、両者を区別する手段が無かった。

## 3. Factory本体の汎用修正(課題固有の分岐なし)

対象プロジェクト(ShokubutsuMizuyariKanriSuru4)や今回の依頼内容を一切参照しない、**「考える
処理だけで出力上限に達したことを検出し、考える処理を完全に止めて1回だけ自動的にやり直す」**
という一般的な仕組みを追加した:

1. `Sources/HarnessCore/InferenceStreamParser.swift`: `openAICarriesReasoning(_:)`を新設
   (SSEの1行に`reasoning_content`が含まれるかだけを見る、既存の`openAIContent`とは独立)。
2. `Sources/HarnessCore/InferenceTypes.swift`: `InferenceError.reasoningExhaustedBudget`を
   新設(既存の`.emptyResponse`とは別の、原因を区別した新しいケース)。
3. `Sources/HarnessCore/LocalInferenceService.swift`: ストリームを読みながら
   `reasoning_content`が来たかを記録し、本文が一度も来ないまま終わった場合、reasoningが
   来ていれば`.reasoningExhaustedBudget`、来ていなければ従来どおり`.emptyResponse`を投げる
   ように分岐。さらに、`.reasoningExhaustedBudget`の場合は**1回だけ自動的に**
   `chat_template_kwargs: {"enable_thinking": false}`(`reasoning_effort`は外す——既存コメント
   どおり両方同時指定はJinjaの例外になるため)で再送し、その結果をそのまま呼び出し元へ渡す。
   この再試行は、1回目で本文が一文字も呼び出し元に渡っていないことが保証されている場合だけ
   発動するため、途中経過を破棄する必要が無い。
4. `Sources/HarnessCore/InferencePayloadEncoding.swift`: `chat_template_kwargs`を
   `reasoning_effort: low`(既定)と`enable_thinking: false`(再試行専用)の2種類に分離。

この修正は`LocalInferenceService`という**共有の最下層**に入れたため、チャット・
オーケストレーター実行(TaskOrchestrator)・CLIのいずれの呼び出し元も、変更無しでこの
自動復帰の恩恵を受ける。

## 行動テスト(新規、`Tests/HarnessAppTests/ReasoningBudgetExhaustionTests.swift`)

- `parserDistinguishesReasoningOnlyLinesFromContentLinesAndFromNeither`: 実際に診断で得た
  SSE行の形を使い、reasoning行・content行・どちらでもない行を正しく区別することを固定。
- `payloadEncoderSendsReasoningEffortByDefaultAndEnableThinkingFalseOnlyWhenAsked`: 既定では
  `reasoning_effort: low`のみ、再試行指定時は`enable_thinking: false`のみが送られ、**両方が
  同時に送られることは無い**(2026-12-27確認済みのJinja例外を再発させない)ことを固定。
- **`aTightBudgetThatWouldExhaustOnReasoningAloneStillProducesAnAnswer`(ライブ、既存の
  `HARNESS_REM5_LIVE_CHAT=1`規約と同じ、既定では実行されない、本日は実際に実行し確認)**:
  意図的に小さい出力上限(80)で、考える処理だけで使い切るはずのプロンプトを実際の稼働中
  rem5サーバーへ送り、`LocalInferenceService.events(for:)`(全呼び出し元が使う公開APIそのもの)
  が**実際に本文を受け取れる**ことを確認した。

```
$ swift test --filter ReasoningBudgetExhaustionTests
(既定) Test run with 3 tests in 1 suite passed. (ライブテストはスキップ)

$ HARNESS_REM5_LIVE_CHAT=1 swift test --filter ReasoningBudgetExhaustionTests
Test run with 3 tests in 1 suite passed. (ライブテストも実行、8.69秒で実際に本文を取得)

$ swift test(全件)
Test run with 1122 tests in 256 suites passed. (1119 + 新規3、失敗0件)

$ check_architecture.sh
既知2件のまま変更なし。
```

## 4. `records/20261228-01.md`への反映・新しい候補ビルド

- 「試行2回目」を「止まった」から「emptyResponse反復で未完了のまま停止(確定)」に更新し、
  本文書を参照させる。
- 修正後のコミットから、**稼働中PID 61774とは別の出力先**へ`scripts/build_manual_app.sh`で
  候補ビルドを組み立てる(構造検証まで、実起動はしない、同一bundle IDの二重起動はしない)。
  GUI再実行(試行3回目)は監督側の画面操作経路として報告し、ここで止まる。

## 既存指標との分離

本記録は新しい測定(113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計)ではない。
合成測定(realistic29以降)は開始していない。`scripts/package_release.sh`・
`harness-remote-phase2-plan.md`・root所有残滓には触れていない。新規App ID・bundle ID・実機
installは一切使用していない。対象プロジェクト(ShokubutsuMizuyariKanriSuru4)は手で編集して
いない。
