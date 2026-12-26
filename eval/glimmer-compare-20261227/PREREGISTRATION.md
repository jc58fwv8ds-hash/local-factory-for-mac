# Qwen4(rem5)→Glimmer 1.5 比較評価: 判定基準・配置(実行前に固定)

目的: 同一の10課題(`eval/realistic16-20261226/tasks/s-176.json`〜`s-185.json`、2026-12-26に設計・静的/動的
検証済み)を、同一ハーネス・同一条件で、現行主力rem5/Qwen4-35B-A3Bと、Meta製Muse Glimmer 1.5(30B dense、
Apache 2.0、2026-12-18公開)とで比較する。結果は成功率113/150にもStageの結果にも混ぜず、本ディレクトリに
別集計として記録する。

## モデル実在・仕様(証拠付き、前回の監査で確認済み)

- Meta公開、30Bパラメータ**密(dense)**モデル、1Mコンテキスト、Apache 2.0ライセンス(+Meta独自Usage Policy、
  18歳未満利用禁止・違法利用禁止) — 出典は前回監査回答に記載([flaviocopes.com](https://flaviocopes.com/muse-glimmer-1-5/)、
  [datastudios.org](https://www.datastudios.org/post/meta-muse-glimmer-1-5-30b-open-weights-apache-2-0-32-gb-ram-1m-context))。
- 現行Qwen4-35B-A3Bは**MoE**(総35B・活性化約3B/トークン)。アーキテクチャが根本的に異なる(dense vs MoE)ため、
  ファイルサイズが近くても1トークンあたりの計算量は異なりうる——速度比較はこの前提を踏まえて読むこと。

## rem5対応可否(実機確認済み)

- rem5の実バイナリ(`~/rem5-serve/bin/llama-server`、`--version`出力: `0.9.0-dev (build 64, commit 93c13463c)`)が
  依拠するllama.cppのコミット`93c13463c`時点で、`src/models/muse-glimmer.cpp`が**既に存在する**ことをGitHub上で
  直接確認した(該当コミットのメッセージは「metal : more rows a simdgroup for k-quant MUL_MAT_ID mat-vec (#34822)」、
  PR番号がMuse Glimmerアーキテクチャ追加PR(#26841)より大きい=時系列で後)。**rem5の再ビルド・更新は不要**、
  既存のバイナリでそのままGlimmerのGGUFを読み込める。

## メモリ配置・同居可否(実機確認済み、「監督指示」で明示的に確認が求められた点)

- このMacは32GB機(`sysctl hw.memsize`で確認)。
- 現行Qwen4-35B-A3B(Q4_K_M)はGPUに約23.4GB常駐(README.md記載の既存測定値)。
- Glimmer 1.5 30B Q4_K_Mは単一GGUFで**19.2GB**(`ggml-org/Muse-Glimmer-1.5-30B-GGUF`の`Muse-Glimmer-1.5-30B-Q4_K_M.gguf`、
  HuggingFace APIのファイル一覧で確認)。
- 23.4GB + 19.2GB = 42.6GB > 32GB(OSその他のオーバーヘッドを除いても超過)。より小さい量子化(IQ2_XS等)を
  選んでも、Qwen4の23.4GBと同居させるだけの余裕(32-23.4=8.6GB)には収まらない見込みが高い。
- **結論: 同居不可。逐次切替(どちらか一方のみをrem5のポート8088で稼働させる)で比較する。**
  実行順序: (1) 現行Qwen4のrem5サーバーを通常終了 (2) Glimmer 1.5のGGUFをrem5のllama-serverで起動
  (3) 10課題を実行 (4) Glimmerのサーバーを終了 (5) 元のQwen4のrem5サーバーを再起動して復元。

## 量子化条件(固定)

- **Q4_K_M**(両モデルとも)。現行計測で使っているQwen4もQ4_K_Mであるため、量子化方式を揃えることで比較の
  前提を一致させる。
- 投機的デコード(speculative decoding): 現行Qwen4のrem5起動設定は`--spec-type draft-mtp,ngram-simple`を
  使っているが、**今回のGlimmer側では投機的デコードを使わない**(ドラフトモデル`dflash-Muse-Glimmer-1.5-30B-*`の
  追加検証・調整が必要になり、今回の比較の範囲を超えるため)。この非対称性は結果の速度比較を読む際の制約として
  明記する(Glimmer側は投機的デコード無しの素の速度のみを計測する)。

## 起動コマンド(固定)

```
~/rem5-serve/bin/llama-server -m ~/Models/muse-glimmer-1.5-30b/Muse-Glimmer-1.5-30B-Q4_K_M.gguf \
  --host 127.0.0.1 --port 8088 --alias glimmer1.5-rem5 -c 49152 -np 1 -fa on
```

(Qwen4起動時の`--cache-ram`/`--cache-disk`/`--checkpoint-every`/`--mmproj`はQwen4固有のキャッシュ・視覚入力設定のため、
Glimmer側では持ち越さない。コンテキスト長`-c 49152`・並列数`-np 1`・Flash Attention`-fa on`は揃える。)

## 実行方法(固定、realistic16production runと同一)

```
.build/debug/HarnessKernelPilot --suite-task "$(pwd)" eval/realistic16-20261226/tasks/s-NNN.json \
  "backburner:rem5:$HOME/Models/muse-glimmer-1.5-30b/Muse-Glimmer-1.5-30B-Q4_K_M.gguf" \
  <出力先>
```

- examiner既定ON(Product条件、Qwen4側と同一)。
- 同一ハーネスコミット(`99e0b29`以降、変更なし)。
- 1課題1回のみ実行(再試行しない)。失敗も含めてそのまま記録する。
- 各課題の実行直前に`/slots`で`is_processing: false`を確認。

## 判定基準(realistic16と同一)

- `testsPassed` かつ `holdout == "PASS"` → **成功**。
- `testsPassed` かつ `holdout == "FAIL"` → **偽成功**。
- `testsPassed == false` → **失敗**。
- `kpi.json`の`proxySuccess`/`falseSuccess`をそのまま判定根拠とする。

## 既存指標との分離(厳守)

Glimmer側の結果もQwen4側の再実行結果も、成功率113/150・Stage結果には混ぜない。本ディレクトリの
`RESULTS.md`にのみ、両モデルの対応する結果を並べて記録する。
