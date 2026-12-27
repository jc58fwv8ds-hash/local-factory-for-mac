# 実使用テスト再実施の手順確認(実施せず、2026-12-27(日))

監督指示への対応。実際の実使用テストはこのセッションの標準制約(Local Factory=Harness.app自体の
起動禁止)の外側にあるため開始していない。手順の確認のみ行う。

## 現在の前提条件(確認済み)

- モデルサーバー(rem5/backburner、127.0.0.1:8088): `/health` → `{"status":"ok"}`、
  `/slots`の`is_processing` → `false`(アイドル)。
- 電源: AC接続・バッテリー100%(`pmset -g batt`で確認)。
- リポジトリ状態: `git status --short`は保護ファイル2件(`scripts/package_release.sh`・
  `harness-remote-phase2-plan.md`、いずれも未変更のまま)のみ。
- `swift test`・`check_architecture.sh`は直近(realistic28完了時点)で合格・既知2件のみ
  (`eval/realistic28-20261227/RESULTS.md`参照)。
- `Harness.app`はビルドのみ確認済み(`swift build --product Harness` → 成功、起動はしていない)。

## 実使用テストを再開する際の手順(利用者・監督側で実施)

1. **起動**: `outputs/`配下の最新ビルド(現時点で`Harness-v0.9.276.app`)、または
   `scripts/package_release.sh`で新規ビルドしたものを起動する(どちらもこのセッションからは
   行わない)。
2. **対象**: 本物のプロジェクト(合成fixtureではない)に対して、人間が実際に依頼文を書いて
   会話的に進める——`--practical-repo-task`/`--practical-new-app`経由の自動バッチとは別の経路
   (GUIの会話・自動制作ループ)を通す。
3. **安全範囲の再確認**(このセッションの制約を実使用テストでも維持することを推奨):
   - 新規App ID/bundle IDを作る実機installは、週次上限仮説が未確証のまま避ける。
   - `scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れない。
   - 「Local Factory iPhone」シミュレータ(`9DFE9950-49D5-4327-BFA6-4E13502635BA`)は使わない。
4. **記録**: 実使用テストの結果は、本セッションの合成評価(113/150・realistic16〜28・Stage・
   Glimmer集計)とは完全に別建てで記録する(今回のどの集計にも混ぜない)。

## このセッションから準備できること(今回実施済み)

- モデルサーバー・電源・リポジトリ状態・回帰結果がクリーンであることの確認(上記)。
- `Harness.app`のビルド可否確認(起動なし)。
- 保護ファイルの変更有無の確認(無し)。

## このセッションでは実施できないこと(明記)

- `Harness.app`の起動そのもの。
- 実機install・新規bundle ID/App ID作成を伴う検証。
- 「実使用テスト」の開始判断そのもの(利用者・監督側の判断が必要)。
