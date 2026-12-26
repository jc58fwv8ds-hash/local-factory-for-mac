# realistic17バッチ: 判定基準(実行前に固定)

対象: `tasks/s-186.json`〜`s-195.json`(10件、realistic16のs-176〜s-185とテーマ重複なし)。全件、
`validate_suite.py`の静的検査と`--dynamic`(実機サンドボックスでのビルド・テスト)の両方で`OK`を確認済み
(initial: ビルド可・見えるテスト不合格 / reference+holdout: ビルド可・全テスト合格 / plausibleWrong
がある8件: 見えるテストは合格・隠しテストは不合格、をそれぞれ実機確認)。

## 実行方法(固定)

```
.build/debug/HarnessKernelPilot --suite-task "$(pwd)" eval/realistic17-20261227/tasks/s-NNN.json \
  "backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf" \
  <出力先>
```

- モデル: rem5/Qwen4-35B-A3B(現行主力、本物のモデル呼び出し)。
- examiner: 既定ON(「Product条件」、realistic16と同じ条件)。
- 1課題1回のみ実行(再試行しない)。失敗も含めてそのまま記録する。
- 各課題の実行前に、rem5の`/slots`で`is_processing: false`を確認する。空いていなければ待つ(無理に
  並行実行しない)。
- 電源がAC給電でない場合は重い実行(本バッチ)を開始せず、その旨を報告する。

### 環境変数除去(前回の教訓を最初から適用、厳守)

realistic16のRESULTS.mdで、`CLAUDE*`/`AI_AGENT*`等このセッション自身のCLIツール系変数の除去が
s-176の1件にしか適用できておらず、9件では見落としていたことを正直に記録した。今回は次の機構で
**全10件に一貫して適用し、適用した証拠を残す**:

```bash
env -u CLAUDECODE -u CLAUDE_CODE_SSE_PORT -u CLAUDE_CODE_ENTRYPOINT -u AI_AGENT \
    $(env | grep -oE '^(CLAUDE|AI_AGENT)[A-Z_]*' | sed 's/^/-u /') \
    DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
    .build/debug/HarnessKernelPilot --suite-task ...
```

(実際には、実行直前に`env | grep -E '^(CLAUDE|AI_AGENT)'`で除去対象の変数名を列挙し、その一覧を
`env -u`に展開してから起動する。実行ログに「除去前のCLAUDE*/AI_AGENT*変数一覧」と「起動直前の
`env | grep`が空であること」の両方を証拠として残す——10件全てで。)

## 判定基準(realistic16と同一)

- `testsPassed` かつ `holdout == "PASS"` → **成功**。
- `testsPassed` かつ `holdout == "FAIL"` → **偽成功**(成功には数えない、別途明記する)。
- `testsPassed == false` → **失敗**。
- `kpi.json`の`proxySuccess`/`falseSuccess`/`recoveryActions`/`harnessResult`をそのまま判定根拠とする
  (手で再計算しない)。単発の結果だけで一般的な結論を断定しない。

## 課題設計で適用した前回までの教訓

- `maxEdits`/`maxLines`は参照解が実際に必要とする量に対して余裕を持たせた(s-180で`maxEdits:1`に
  余裕が無かった反省——`eval/realistic16-20261226/RESULTS.md`参照)。全10件で`validate_suite.py`の
  静的検査(「限界は参照解の必要量の2倍以内」という上限チェック込み)を通しつつ、実際の必要量ちょうど
  ではなく1〜2段階上の値に設定した。
- 隠しテストは全て、指示文(`objective`)の具体的な一文または明示された規約から期待値が一意に導ける
  ことを逆向きに点検した(`SUITE-SCHEMA.md`2026-12-15追記の作法どおり)。
- 10件中8件(`s-186`〜`s-190`, `s-192`, `s-193`, `s-195`)に`plausibleWrong`(もっともらしい誤答)を
  用意した。`s-191`(シーザー暗号)と`s-194`(行列回転)は、見えるテストを通りつつ隠しテストだけで
  区別できる誤答を複数回試して構築できなかったため、`plausibleWrong`無しで正直に記録する(realistic16
  が4/10件で同じ判断をしたのと同じ基準)。

## 既存指標との分離(厳守)

この10件の結果は、成功率113/150、realistic16の結果、Stageの結果、Glimmerフォールバック集計の
いずれにも**混ぜない**。別集計として本ディレクトリの`RESULTS.md`に記録する。
