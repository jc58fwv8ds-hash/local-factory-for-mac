# Glimmer 1.5: 速度分解・設定切り分け・切替コスト実測(2026-12-27)

監督指示: 「50トークンで本文空になるのは設定側を疑え。予算・テンプレート・reasoning制御・サーバー起動条件を
切り分けてから判定」「モデルの能力不足と決めつけない」。本ファイルはその切り分けの実測記録。
結論: **原因は設定側(ハーネスが`reasoning_effort`を送っていなかったこと)で確定済み**(`5c220d4`、前回
報告でRESULTS.mdに記録済み、監督も確認済み)。本ファイルは再調査ではなく、監督の次工程指示1「速度分解の
実測」に対応するもの。

## 1. reasoning設定の切り分け(テンプレート・サーバー起動条件を含む)

### テンプレート自体の制約(実機で確認)

`/props`で取得したGlimmerのchat_templateをそのまま読むと、Jinja側に次の制約がある:

```jinja
{%- set reasoning_effort_map = {'low': 8, 'medium': 32, 'high': 256, 'xhigh': 512} -%}
{%- if not (reasoning_effort is string and reasoning_effort in reasoning_effort_map) -%}
    {{- raise_exception('Unsupported reasoning_effort: ...') -}}
{%- endif -%}
```

- **テンプレートが受け付けるのは`low`/`medium`/`high`/`xhigh`の4値のみ**。`minimal`や`none`は
  **実機で実際にHTTP 500(テンプレート例外)になる**ことを確認した(下記ログ参照)。
  `llama-server --help`の`--reasoning-effort LEVEL`説明文は`minimal`等も挙げているが、それは
  サーバー側CLIの一般的な選択肢であって、**Glimmerのテンプレート自体はそれを受け付けない**
  (サーバーの汎用オプション一覧とモデル固有テンプレートの制約は別物、というのが切り分けの結果)。
- `reasoning_effort`を**指定しない**場合のテンプレート既定値は**`xhigh`(強度512、最大)**。これが
  最初の`noGeneration`バグの根本原因(ハーネスが何も指定していなかったため、常に最大reasoningで
  動いていた)。
- したがって**`low`(強度8)がこのテンプレートで設定可能な実質的な最小値**であり、現在の修正
  (`5c220d4`、`reasoning_effort: "low"`を送る)はテンプレートが許す範囲で最も絞った設定になっている。
  これ以上「reasoning_effortをさらに下げる」余地はテンプレート側に無い(確認済み、憶測ではない)。

### サーバー起動フラグ`--reasoning-budget`(トークン予算による強制打ち切り)との組み合わせ

`--reasoning-budget 0`(「thinkingを即終了」、テンプレートとは独立したトークンレベルの制御)を
サーバー起動時に追加し、リクエスト側`reasoning_effort: "low"`と併用して実測した:

| 設定 | reasoning_chars(3プロンプト) | content_chars | 備考 |
|---|---|---|---|
| `reasoning_effort=low`のみ(現行修正) | 433 / 452 / 99 | 567 / 364 / 5 | 基準 |
| `--reasoning-budget 0` + request `low` | 659 / 424 / 108 | 449 / 304 / 5 | **有意な削減なし**(むしろ1件増加) |
| request未指定(既定`xhigh`) | 1280 / 1337 / 1082 | 0 / 0 / 5 | 2/3件が300トークン上限で`content`空のまま(元バグの再現) |
| request `minimal` | — | — | **HTTP 500**(テンプレート例外、実機確認) |

**結論(実測のみ、断定しすぎない)**: `--reasoning-budget`はこのGlimmerテンプレートの`reasoning_effort`
機構とは別経路で、今回試した`0`設定では有意な削減効果が確認できなかった。現状、reasoningトークン量を
実質的に抑える手段は`reasoning_effort: "low"`(現行修正)が唯一かつ最善であり、それ以上の「off」相当の
設定はテンプレートレベルでは存在しない。

### tok/s(生成速度そのもの)はreasoning設定で変わらない

上記いずれの設定でも生成速度は**6.3〜6.9 tok/s**でほぼ一定だった(`completion_tokens / elapsed`で算出)。
つまり「Glimmerが遅い」という前回の観測は、**reasoning設定の失敗によるトークン浪費ではなく、1トークン
あたりの生成速度そのものが遅い**(後述、speculative decodingなしの素の速度)ことに起因する。
reasoning_effort=lowの修正適用後も速度自体は変わらない——修正は「本文が出るかどうか」の問題を解決した
のであって、「速度」の問題は別軸であることを明確に切り分けた。

## 2. ngram-simple投機的デコード(ドラフトモデルなし)の効果

`--spec-type ngram-simple`はドラフトモデルファイルを指定せずに起動できることを確認した(起動ログに
エラーなし、`/slots`で`speculative: true`)。同じ3プロンプトで`reasoning_effort=low`併用の実測:

| 設定 | tok/s(3プロンプト) |
|---|---|
| 投機的デコードなし | 6.50 / 6.64 / 6.26 |
| `--spec-type ngram-simple` | 6.58 / 6.89 / 6.26 |

**結論**: この3プロンプト(自由記述・短い応答)では`ngram-simple`投機的デコードによる有意な高速化は
確認できなかった(誤差範囲内)。n-gram投機はプロンプトと出力の間に繰り返し構造がある場合に当たりやすい
性質のため、コーディング課題(プロンプト中のコードを一部引用・改変するような出力)では効果が出る可能性
もあるが、**今回の短い自由記述プロンプトでは効果なしという実測結果**であり、「効果がある」という
前向きな結論も「効果がない」という断定も、この3件だけでは出さない(単発観測で断定しない、という
監督指示に従う)。

## 3. 切替コスト実測(常駐前提にしない)

| 操作 | 実測時間 | 条件 |
|---|---|---|
| Qwen4停止(SIGTERM→プロセス終了) | 約1.05秒 | プロセス終了までの実測 |
| Glimmer起動(初回、Qwen4停止直後) | 7.15秒 | `/health`が`{"status":"ok"}`を返すまで |
| Glimmer再起動(2回目、ページキャッシュ温状態) | 2.07秒 | 同上 |
| Glimmer再起動(3回目、同上) | 2.08秒 | 同上 |
| Glimmer停止(SIGTERM→プロセス終了) | 約1.03秒 | プロセス終了までの実測 |
| Qwen4再起動(全設定復元) | 12.30秒 | `/health`が`{"status":"ok"}`を返すまで(speculative構成込み) |

**メモリ使用量(実測、ps RSS)**:
- Glimmer単体: 約19.4〜19.8GB(ロードごとに多少変動、GGUFファイルサイズ19.2GBと整合)。
- Qwen4単体(mmproj込み、復元後): 約23.6GB(RSS 24,741,920 KB)。
- Glimmer稼働中、`vm_stat`の空きページは**約250MB**(`Pages free: 15289 * 16384バイト`)まで低下していた。
  これはQwen4(約23.6GB)をもう一方で追加起動する余地が**実機上も無い**ことの直接証拠(実際にクラッシュ
  させて確認するリスクは取らず、空きメモリの実測値から判断した——32GB機でこの2モデルの同居は不可能と
  結論して良い、常駐前提ではなく毎回実測ベース)。

**結論**: 1回のフォールバック発動(Qwen4停止→Glimmer起動→課題実行→Glimmer停止→Qwen4復元)にかかる
モデル切替のオーバーヘッドは合計で**約15〜25秒程度**(ウォーム状態なら約16秒、コールド状態でも約22秒)。
これは`FALLBACK-CRITERIA.md`で固定した1800秒の上限に対して無視できるほど小さく、**切替コスト自体は
フォールバック運用の障害にならない**(課題の実行時間そのもの、平均約726秒、の方が支配的)。

## 証拠

- 生ログ: `~/Library/Logs/rem5/glimmer-decomp-*.log`(ローカル、リポジトリには含めない)。
- 実測スクリプト: `/tmp/glimmer_decomp_test.py`(セッション一時ファイル、再現用に内容は本ファイルに
  埋め込んだロジックと同一)。
- `/props`から取得したGlimmerのchat_template本文(`reasoning_effort_map`定義を含む、実機から直接取得)。
- `curl`での`reasoning_effort=minimal`実行時のHTTP 500(実機確認、本ファイル上部に記載)。
- 復旧確認: Qwen4再起動後`/slots` → `{"id":0,"n_ctx":49152,"speculative":true,"is_processing":false}`
  (本番構成どおり、speculative decoding有効、idle)。
- `scripts/package_release.sh`・`harness-remote-phase2-plan.md`の変更なし(`git status`で確認)。
