# 5件の内訳(2026-12-28(月)、確定版 — `~/factory-real-production-5.md`反映)

割合: 既存プロジェクトの実改修3件(1・2・5)+新規小アプリ制作2件(3・4)。依頼文も含めて
ユーザー確定済み。

## 訂正1: PersonalMemoryを対象から除外

PersonalMemory(`/Users/yuta/Tools/PersonalMemory`)は、2026-12-25に不要として閉じた仕事のため
対象から除外(ユーザー確認)。本準備作業中に行った`git init`+baseline commit(`9a0258a`)は
内容変更を伴わない安全な操作であり、そのまま残している(実害なし)。

## 訂正2: `mojisu`/`mojisu2`は実在せず対象外

`workspace.json`記載のパス(`/Users/yuta/Projects/mojisu-src`・`mojisu-src2`)は、該当フォルダが
現在ディスク上に存在しない(`/Users/yuta/Projects`自体は空)——対象外のまま。

## 訂正3: 5件目は「メルカリ出品・発送管理アプリ」から「14Translateの改修」へ差し替え

`~/factory-real-production-5.md`により、5件目は新規アプリではなく**14Translateの2件目の実改修**
に確定した。これにより、既存プロジェクト実改修が3件(1・2・5)、新規小アプリ制作が2件(3・4)
という内訳になる。

## 既存プロジェクトの実改修(3件)

### 1. 植物の水やり管理アプリ(ShokubutsuMizuyariKanriSuru4)の改修

- 場所: `/Users/yuta/Library/Application Support/Harness/Projects/ShokubutsuMizuyariKanriSuru4`
- 安全確認: `git init`+baseline commit `a6d91bf`実施済み(内容変更なし)。
- **依頼文(確定)**: 「メモを植物ごとに書けるようにし、一覧にも出て、アプリを閉じても残る
  ようにする。」

### 2. 14Translate の実改修(1件目)

- 場所: `/Users/yuta/Library/Application Support/Harness/Projects/FourteenTranslate`
- 安全確認: 既にgit管理下にあったが、着手前に11ファイルの未コミット変更があったため、内容を
  変えずbaseline commit `4e7d48b`として保存(discardしていない)。
- 依頼文: 「14Translate の実改修」——具体的な直したい点は実行時にユーザー自身が自然な書式で
  決める(`~/factory-real-production-5.md`では題材のみ確定、文面は未確定)。

## 新規小アプリ制作(2件)

### 3. 懸賞応募記録アプリの新規制作

- **依頼文の骨子(確定)**: 応募日・締切・当選を記録できる懸賞応募記録アプリ。正確な自然文は
  実行時に決める。

### 4. ヴォコーダーアプリの新規制作

- **対象プラットフォーム(確定、`~/factory-task1-fix.md`)**: **Macアプリ**(GarageBand等のDAWと
  連携できる必要があるため)。
- **依頼文の骨子(確定)**: GarageBand等のDAWと連携可能なソフトシンセ。資料として
  microKORGサービスマニュアル・Korg VC-10資料・`synthxl.com/korg-vc-10/`を参照し、UIと音を
  作り込む。**資料の文章や図版はそのまま複製しない**(`CRITERIA.md`のタスク4専用基準で判定)。

### 新規作成時の共通手順

新規プロジェクトは作成直後にgitが自動初期化されない——`CHECKLIST.md`の手順どおり、作成直後に
git初期化+baseline commitを行ってから依頼を進めること。

## 5. 14Translate の改修(2件目)

- 場所: 同上(`FourteenTranslate`)。
- 安全確認: 1件目(項目2)の実施後、その時点のgit HEADを新たな基準として、2件目開始前にも
  `git status --short`が空であることを確認してから進めること。
- 依頼文: 具体的な内容は実行時にユーザー自身が決める。

## 判定基準・記録

`CRITERIA.md`・`records/`参照。4(ヴォコーダー)は資料複製禁止の制約も判定に含める。
