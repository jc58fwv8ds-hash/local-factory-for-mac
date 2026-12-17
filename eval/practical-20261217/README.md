# 実用性の通し実証 2026-12-17（木）夜

部品の存在確認ではなく、「何か作って」と「リポジトリを渡す」の2件を実際に最後まで
通した記録。成果物コードはすべてモデル（rem5/Qwen4、backburner:rem5）が生成し、
監督はアプリ／リポジトリのコードを手書きしていない。詰まった点は理由を特定し、
汎用能力として実装して再投入した。

条件: Mac実機、rem5 health ok（開始時・各実証前）、AC充電中、モデルは
`backburner:rem5:$HOME/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf`、
temperature 0、2件は直列。証拠（モデル呼び出し全文・観測ログ・編集前後・検証ログ・
summary.json）は `~/FactoryPracticalDemo/evidence-*-20261217/` に残した。

## 実装した汎用経路（この実証のために追加）

- `PracticalTaskRunner`（HarnessKernelPilot）: 依頼文・製品名・保持先・検証コマンドを
  引数で渡せる汎用エージェントループ。モデルは観測道具（ObservationToolbox、読み取り
  専用・jailed）で自分で読み、複数ファイル編集（全文置換／find-replace、編集ポリシーで
  範囲・拡張子・保護対象を制限、バッチ検証後に一括適用）を提出し、ハーネスが編集の
  たびに検証（ビルド／テスト）を実行して診断を返し、モデルが修理する。検証合格後に
  だけ done を受け付ける。
  - `--practical-new-app <保持先> <製品名> <表示名> <依頼文ファイル> <モデル> <証拠dir>`
  - `--practical-repo-task <repo> <依頼文ファイル> <モデル> <証拠dir> <検証コマンドJSON> <編集可能prefix> <保護CSV>`
  - `--practical-install <projectRoot> <証拠dir>`（既存プロジェクトの実機インストール）
- 雛形のプレースホルダアイコン（`PlaceholderAppIcon`）: 雛形が空のアイコンセットを
  出していたため、インストール前ガードに止められて新規アプリが実機へ届かなかった。
  製品名から決定的に生成した1024×1024アイコンを雛形に含めた（後から差し替え可能）。
- 署名writerの単一行ブロック破壊修正（下記）＋回帰テスト。
- 文脈予算の圧縮（下記）: モデル経路の scope guard（promptBytes/2 + 出力 ≤ 32,768）に
  収まるよう、古い観測結果をバイト数基準で省略する。

## 実証1「何か作って」→実アプリ制作→インストール

依頼文: 「買い物メモアプリを作って。品目を追加できて、買ったらチェックできて、
削除もできて、残り件数が分かって、アプリを開き直しても残るようにして」
製品名 ShoppingMemo、表示名 買い物メモ、保持先 `~/FactoryPracticalDemo/ShoppingMemo`
（削除せず残置）。

結果: 成功（実機インストール・起動まで）。

- モデル呼び出し18回、観測14回（雛形ファイル一式を自分で読んだ）、編集3ラウンド、
  所要約113秒（モデル生成約92秒）。
- ラウンド1: 複数ファイル生成（ShoppingItem.swift 新規、ShoppingMemoStore.swift 新規、
  ContentView.swift 全文置換）。ビルド不合格: `navigationSubtitle` が iOS 26 以降専用。
- ラウンド2: 診断を受けてモデルが修正、ビルド合格。ラウンド3: 重複した
  navigationTitle を除去、ビルド合格、done。
- コード確認（監督の目視）: 追加（空文字・空白のみはボタン無効化＋両層でguard）、
  チェック切替（checkmark.circle）、削除（スワイプ＋onDelete）、残り件数
  （remainingCount 表示）、永続化（Codable＋UserDefaults、起動時load）すべて実装あり。
- アイコン: 空白ではない。雛形のプレースホルダ（頭文字S、製品名由来の色、143KB）。
  本人向けの意匠ではない。
- 実機: 佐藤雄太のiPhone（iPhone 14 Pro、iOS 27.3）へインストール・起動。
  bundle id `local.harness.shoppingmemo`、署名プロファイル期限 2026-12-24。
  devicectl でも独立確認: apps一覧に存在、プロセス実行中。

詰まった点と対処（2件ともハーネス側、アプリコードではない）:

1. 署名writerがプロジェクトを壊した。`SigningTeamProjectWriter` が単一行
   buildSettings（雛形の形）で、anchor前のテキスト全体（`buildSettings = {` を含む）
   を「インデント」として複写し、pbxprojが読めなくなった（実機ビルド generic 失敗）。
   アイコン修理側にあった非空白ガードを署名writerにも入れ、単一行形状の回帰テストを
   追加（SigningRepairTests 15件合格）。壊れたpbxprojは雛形状態へ復旧して再投入。
2. codesign の実行文脈。SSHセッションでは Apple Development 鍵で
   errSecInternalComponent（キーACL）。`sudo launchctl asuser` は root で動くため
   端末一覧も署名もずれる。正しくは GUI bootstrap 内でユーザーとして実行
   （`sudo launchctl asuser $(id -u) sudo -u yuta ...`）で、そこで初めて
   ビルド→インストール→起動が通った。Factory GUIアプリ本体は元々GUI文脈なので
   この問題はCLI経路固有。CLIから実機インストールする場合はこの文脈が要る。

未確認範囲: 実機での手触り・画面の見た目（スクリーンショット経路を使っていない。
本人の目視待ち）。開き直して残ることはコード確認のみで、実機で追加→再起動の
実演はしていない。GUIアプリ経由の「何か作って」は未実証（今回の経路はCLI）。

## 実証2「リポジトリを渡す」→読んで実装・改良

対象: `~/FreeCapture`（HEAD 574b342）の clone を
`~/FactoryPracticalDemo/FreeCapture-scratch` に置き、原本は無変更（status 0件を
前後で確認）。辞書・用語集は対象外。

課題（リポジトリを読んで選定）: SubtitleChangeDetector で、同じ字幕が4秒を超えて
途切れた後に再び現れても再emitされない問題（空フレームが来ないまま時間だけ空く
ケース）。確認規則・重複抑制・既存振る舞いの維持を条件とし、呼び出し側
（main.swift）の追随要否もモデルに判断させた。

受け入れテストはモデル実行前に監督が書き、scratch の Tests に置いて保護対象にした
（SubtitleReappearanceTests 4件）。未改修コードでは2/4失敗（再emit系2件）で、
判別力があることを先に確認した。

結果: 成功（1回目の実行は文脈上限で失敗、汎用修正後に再投入して合格）。

- 1回目: モデル呼び出し19回目で scope guard（promptBytes/2 + 出力 > 32,768）に
  当たり停止。観測18回で文脈が膨らんだ。編集は未適用、scratch無傷。
  対処は上記の文脈圧縮＋出力予算削減＋観測の経済性指示（いずれも汎用）。
- 2回目: モデル呼び出し15回、観測13回（検出器本体、受け入れテスト、既存テスト、
  main.swift の呼び出し箇所を search＋read で自分で辿った）、編集1ラウンド、
  所要約156秒（うち swift test 約84秒）。
- diff: SubtitleChangeDetector.swift のみ、+11/-2。matchesCurrent 分岐で
  間隔>4.0秒なら current/currentKey をクリアして通常の確認ロジックへ合流。
  呼び出し側は「observeの戻り値のみ使用、追随不要」とモデルが判断し、実際に
  main.swift は無変更。監督の目視でもこの判断は妥当（current の空判定は
  空フレーム経路のまま）。
- テスト: swift test 全体 94件実行、17件skip（live系）、失敗0。受け入れ4/4合格。
- 成果物は scratch の diff として残置。原本・上流へは push していない。

未確認範囲: 編集は単一ファイルに収まった（読み取りは複数ファイル）。複数ファイル
編集が要る課題、GUI経由のリポジトリ受け渡し、skipされたliveテストの範囲は未実証。
短い話者行が長時間後に再出現した場合の即時emitは、既存の新規字幕規則と同扱いで
受け入れテストでは固定していない。

## 作業ツリーについて

開始時点の未コミットは65件だったが、実行中に外部コミット e9550dd
（install repair）が入り、既存未コミットは31件になった。今回のコミットは
自分の変更ファイルだけを明示指定し、既存31件（GUI等）には触れていない。
