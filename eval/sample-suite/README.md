# 見本の課題集(sample-suite)

Local Factory for Mac の計測の仕組みを試すための、公開用の小さな課題集です(9 件)。
非公開の計測用の課題集とは別に作ったもので、隠しテストも含めて公開しています。

| 番号 | 種類 | 依頼 |
|---|---|---|
| s-01 | 不具合の修正 | 「5,000 円以上は送料無料」のはずが、ちょうど 5,000 円で送料がかかる |
| s-02 | 機能の追加(2 ファイル) | 完了済みを除いた残り件数を、要約に「残り N 件」と表示する |
| s-03 | 振る舞いの変更 | 時間帯ごとのあいさつの区切りを変える(境界に注意) |
| s-04 | 不具合の修正 | 割引後の価格の切り上げ |
| s-05 | 振る舞いの変更 | 音量上限を80へ |
| s-06 | 不具合の修正 | 空配列の平均は0 |
| s-07 | 不具合の修正 | 名前の切り詰めに「…」を付け、上限文字数に収める |
| s-08 | 機能の追加(2 ファイル) | 在庫要約に残り5個以下の要発注品目を並べる |
| s-09 | 振る舞いの変更 | ポイント有効期限を365日から180日へ |

各課題は 1 つの JSON ファイルで、依頼文・変更前のパッケージ・見えるテスト・隠しテスト・正しい変更の例・
もっともらしい誤った変更の例を持ちます。作る役(AI)には依頼文と変更前のコードだけが見え、
テストの中身・正しい変更の例・隠しテストは見えません。

- 課題の検証(変更前は失敗、正しい変更は合格、誤った変更は隠しテストで失敗):
  `python3 eval/sample-suite/validate_suite.py --dynamic --candidate .`
- 計測(既定は Backburner/Qwen3.8-27B。Ollama のモデルなら `--model <名前>`):
  `python3 eval/b5-runner/run_suite.py --candidate . --suite sample-suite --out work/sample-run`
- rem5/Qwen4(現行主力)で計測する場合は、rem5 を起動した上で `--model` に `backburner:rem5:` 接頭辞付きの gguf パスを渡す:
  `python3 eval/b5-runner/run_suite.py --candidate . --suite sample-suite --out work/sample-run --timeout 900 \`
  `--model "backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf"`
  (サンドボックス内の初回ビルドは既定の300秒を超えることがあるため `--timeout` を伸ばしてください)
- 偽成功 = 見えるテストは通ったが、隠しテストで失敗したもの。
