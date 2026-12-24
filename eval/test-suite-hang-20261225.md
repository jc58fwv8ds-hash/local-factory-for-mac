# 全テストが止まる箇所の切り分けと修理(2026-12-25)

## 止まっていたテスト

`Tests/HarnessAppTests/BackburnerServerTests.swift` の `aPortNobodyListensOnIsFree()`。

## 再現条件

- `BackburnerServer.portInUse(1)` → `BackburnerServer.run("/usr/sbin/lsof", ["-nP", "-iTCP:1", "-sTCP:LISTEN", "-t"])`
- `sample` で実際に止まっているプロセスのスタックを採ったところ、`BackburnerServerTests.aPortNobodyListensOnIsFree()` →
  `BackburnerServer.run(_:_:)` → `-[NSConcreteTask waitUntilExit]` で止まっていた(`mach_msg` 待ち、CPU 0%)
- `lsof -nP -iTCP:1 -sTCP:LISTEN -t` を単体で実行しても `timeout 10` ごと応答せず、`ps` でその `lsof` プロセスを見ると
  状態が **`U`(カーネルの割り込み不能待ち)**。この状態の `lsof` は `SIGTERM` は届いても抜けられず、`SIGKILL` も
  即座には効かない(観測時点で `U` 状態の `lsof` が同時に17〜20個、古いもので4時間以上前のものも残っていた)
- このマシンで `lsof` の `-i` 系フィルタが割り込み不能待ちに入る状態そのものは、このセッションの変更より前から
  存在していた(今夜の作業開始前のプロセスも `U` 状態で残っていたため)。負荷との関係は「`lsof -i` が引っかかると
  手が出せなくなる」ことそのものであり、CPU負荷の高さそのものが原因ではなく、ネットワーク/カーネル側の何らかの
  状態に `lsof -i` が噛んで戻ってこないことが原因と見られる(原因の深部はこのセッションの範囲外、Mac 側のカーネル
  /ネットワークスタックの話で、アプリのコードでは直せない)

## テスト側かコード側か

**コード側。** `Sources/HarnessApp/BackburnerServer.swift` の `run(_:_:)` に、独立した2つの欠陥があった:

1. `process.standardOutput` に `Pipe` を渡した後、`waitUntilExit()` を呼んでからその `Pipe` を読んでいた。子プロセスの
   出力がパイプのバッファを超えると、誰も読んでいない間は子プロセス自身がブロックし、親は `waitUntilExit()` で
   子を待ち続ける、典型的なパイプデッドロック。
2. `lsof` のような外部コマンドの終了を無条件に待つ設計で、今回のように `lsof` 自体がカーネルの割り込み不能待ちに
   入った場合、**何分待っても絶対に終わらない**。

テスト(`aPortNobodyListensOnIsFree`)自体は正しく、本番コードの `run(_:_:)` の設計欠陥を素直に踏んだだけ。

## 直した内容(汎用経路、特殊ケース分岐なし)

`BackburnerServer.run(_:_:timeout:)`:
- `Pipe` を `waitUntilExit()` の後ではなく `readabilityHandler` で溜まった分だけ随時読むようにした(パイプデッド
  ロックの解消)
- `timeout`(秒)を追加。既定は長め(300秒、`osascript … with administrator privileges` のパスワード待ちを壊さない
  ため)。`lsof`・`pkill`・`sysctl -n` の呼び出し側だけ明示的に短い値(5秒)を渡す
- タイムアウトを過ぎたら `terminate()` を送るだけで、その後の `waitUntilExit()` は呼ばない(割り込み不能待ちの
  プロセスを待つと、今度はこちらが新しい無期限待ちになるため)

この変更は `BackburnerServer.run` という共通ルートの直しであり、`aPortNobodyListensOnIsFree` 専用の分岐は足していない。
同じ `run` を使う `pkill`・`sysctl -n` の呼び出しも同じ恩恵を受ける(将来同じ状況になっても全体を止めない)。

## 実測

- 修理前: `aPortNobodyListensOnIsFree()` 単体で30秒のタイムアウトいっぱいまで応答なし
- 修理後: 同テストが **5.0秒**(設定したタイムアウトどおり)で合格
- 全テスト: **954 tests, 241 suites, 0 failures, 128.193秒**(`swift test --no-parallel`)
- `HarnessCoreChecks`: 全項目✓
- アーキテクチャ検査: 既知の22件のまま(`BackburnerServer.swift` は350行ちょうどで上限内に収めた)

## 今後の運用(監督指示により記録)

全テストが動かない・遅い時は、まず `sample <pid> 3` で実際に止まっている関数を直接見る。`ps` で対象プロセスの
状態(`U`=割り込み不能待ち、`R`=実行中、`S`=普通の待ち)を見れば「止まっている」のか「遅いだけ」かが分かる。
`.build/.lock` を握ったまま残った前回の `swift test`/`swift build` プロセスが新しい実行を待たせているだけ、という
見かけ上の「同じ所で止まる」も今回あったため、新しい実行の前に `ps aux | grep swift-test` 等で前回のプロセスが
本当に終わっているかを先に確認する。
