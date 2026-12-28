# 5件の内訳(2026-12-28(月)、ユーザー確定版)

割合: 既存2件+新規3件(ユーザー承認済み)。依頼文の正確な文面(自然な書式)は実行時に決める——
ここに書くのは確定した**対象・題材**であり、一字一句の指示文そのものではない。

## 訂正: PersonalMemoryを対象から除外

PersonalMemory(`/Users/yuta/Tools/PersonalMemory`)は、2026-12-25に不要として閉じた仕事のため
対象から除外した(ユーザー確認)。本準備作業中に行った`git init`+baseline commit(`9a0258a`)は
内容変更を伴わない安全な操作であり、そのまま残している(実害なし、他の用途でも使える状態)。

## 既存プロジェクトの実改修(2件)

### 1. 植物メモ改修 — ShokubutsuMizuyariKanriSuru4(植物の水やり管理アプリ、実物)

- 場所: `/Users/yuta/Library/Application Support/Harness/Projects/ShokubutsuMizuyariKanriSuru4`
- 対象: iPhone、SwiftData使用。`ContentView.swift`(一覧・追加・削除)・`Plant`モデル
  (`lastWatered`・`daysLeft`等)・`DesignSystem.swift`・`RemoteSession.swift`/`RemoteProtocol.swift`
  で構成。
- 安全確認: `git init`+baseline commit `a6d91bf`実施済み(内容変更なし)。
- 題材: 植物メモ(水やり記録・ピン留め等)の改修。正確な依頼文は実行時に決定。

### 2. 実在既存プロジェクト改修 — 14Translate(リアルタイム翻訳アプリ、実物)

- 場所: `/Users/yuta/Library/Application Support/Harness/Projects/FourteenTranslate`
- 対象: iPhone。音声認識(`SpeechListener.swift`)・翻訳(`PlamoTranslator.swift`・
  `TranslationController.swift`)・画面(`TranslationScreen.swift`・`TranscriptListView.swift`)・
  俗語辞書(`SlangGlossary.swift`)等で構成。**既にgit管理されていた**(`.git`あり、他2候補
  (`mojisu`/`mojisu2`は実在せず、`PersonalMemory`は除外)と違い新規の`git init`は不要)。
- **安全確認で判明した重要事項**: 着手前の`git status --short`で**11ファイルに未コミットの
  変更が既にあった**(過去のHarnessとの作業の続き、`git log`の"Factory: ..."という一連の
  コミットメッセージと同じ由来と推測される)。これを**一切内容を変えずに**baseline commit
  `4e7d48b`として保存し、作業開始前の状態を確定させた(discardしていない——既存の未コミット
  作業を失わせないよう、commitという可逆な形で確保した)。
- 題材: 実在既存プロジェクトの改修。正確な依頼文は実行時に決定。

## 新規小アプリ制作(3件)

Harnessの「新規プロジェクト」から立ち上げる。題材はユーザー確定済み、具体的な依頼文の文面
(普段どおりの自然な書式)は実行時に決める。

### 3. 懸賞応募記録アプリ(新規)

応募した懸賞(応募日・応募先・賞品・当落等)を記録・管理する小アプリ。

### 4. ヴォコーダーアプリ(新規、資料参照あり)

GarageBand等のDAWと連携可能なソフトシンセ(ヴォコーダー)。**参照資料**: microKORGの
サービスマニュアル、Korg VC-10関連資料、`synthxl.com/korg-vc-10/`。

**重要な制約(資料の扱い)**: これらの資料の**文章や図版をそのまま複製しない**。UIの見た目・
音の特性・仕様の**参考**として使うにとどめ、著作権のある文章・図をコード内コメントやアセットに
転記しない。実行時の依頼文自体にもこの制約を明記すること(例:「microKORGやKorg VC-10を参考に
UIと音を作り込んでほしいが、資料の文章や画像はそのまま使わないで」)。

### 5. メルカリ出品・発送管理アプリ(新規)

メルカリでの出品(商品名・価格・出品日等)と発送(発送日・配送方法・追跡番号等)を記録・管理する
小アプリ。

### 新規作成時の共通手順

新規プロジェクトは作成直後にgitが自動初期化されない(`Sources/HarnessApp/*.swift`・
`Sources/HarnessCore/*.swift`に`git init`の呼び出しが無いことを確認済み)——`CHECKLIST.md`の
手順どおり、作成直後にgit初期化+baseline commitを行ってから依頼を進めること。

## 判定基準・記録

`CRITERIA.md`・`records/`参照。4(ヴォコーダー)は、上記の資料複製禁止の制約も判定に含める
(`CRITERIA.md`に追記済み)。
