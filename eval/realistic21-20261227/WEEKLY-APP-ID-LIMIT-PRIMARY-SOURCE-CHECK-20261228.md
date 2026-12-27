# 週次App ID上限仮説: 一次情報での裏取り(2026-12-28(月)夜)

監督指示への対応。実機は一切使用していない(新規bundle ID/App ID作成・実機installは引き続き
禁止)。本文書作成時点で`WebFetch`/`WebSearch`ツールが利用可能になったため、これまで
「本セッションから一次確認する手段が無い」としてきた`PROVISIONING-LIMIT-EVIDENCE-20261227.md`・
`SIGNING-EVIDENCE-CONSOLIDATION-20261228.md`の限界を、可能な範囲で埋め直す。

## 確認できた範囲(出典・取得日を明記)

### 1. 上限の数値そのもの: Apple公式ヘルプページで確認できた

- **出典**: Apple Developer公式ヘルプ「Developer account overview」
  (`https://developer.apple.com/help/account/basics/about-your-developer-account/`)、
  「Enable a personal team in Xcode」節。
- **取得日**: 2026-12-28(本日、`WebFetch`経由)。
- **引用**(原文ママ): 「You can register up to 10 App IDs, which expire after 7 days.」
- **適用範囲**(同ページ明記): Personal Teams(無料、有料Apple Developer Programメンバーシップ
  なし)——本プロジェクトの実機install経路(`SigningPreparer`、無料署名)と一致する条件。
- **解釈上の注意(確定として書かない)**: この文言は「最大10個の**保有中**App ID、各々7日で失効」
  という**同時保有数の上限**であり、文字どおり「7日間あたりの新規作成数の上限」と**同義とは
  限らない**。ただし、失効したIDの枠が7日後に1つずつ空く定常状態では、両者は実務上ほぼ同じ
  挙動になる(preflightの「過去7日以内に作成されたbundle ID数」という実装の着眼点は、この
  定常状態での近似として妥当)。この等価性自体はApple公式ページで明言されておらず、**推測を
  含むため確定とはしない**。

### 2. エラー文言そのもの: 公式ページには無く、独立した複数の二次情報源で一致

- Apple公式ヘルプページには、Xcodeが実際に表示するエラー**文言**(エラーメッセージの正確な
  テキスト)は記載されていない(数値の上限のみ)。
- 複数の独立した二次情報源(開発者コミュニティ記事・サイドロードツールのドキュメント)を
  横断して一致した文言: **「Your maximum App ID limit has been reached. You may create up to
  10 App IDs every 7 days.」**
  - 出典1: `https://borel.one/blog/maximum-app-id-limit-reached`(2026-12-28取得、著者自身の
    実機観測の報告として記載)。
  - 出典2: Apple Developer Forumsの複数スレッド(`forums/thread/659147`等、検索結果に複数件、
    同一文言が繰り返し報告されている)。
  - 既存の`accountLimitLikely`の固定フレーズ`"app id limit"`は、この文言にすでに一致する
    (`"maximum app id limit"`は`"app id limit"`を部分文字列として含む)——**この文言について
    既存実装にギャップは無かった**。
- **新たに見つかった、Apple自身のAPIエラーコードに紐づく文言**: 「You may only register 10
  App IDs every 7 days.」
  - 出典: `https://docs.sidestore.io/docs/troubleshooting/error-codes`(2026-12-28取得)。
    同ページは「Apple Developer Error (3013)」としてこの文言を帰属させており、SideStore自身の
    クライアント側ラッパーエラー(1009番、「You cannot register more than 10 App IDs within a
    7 day period」)とは明示的に区別して記載している。サイドロードツールのドキュメントであり
    Apple公式ではないが、**Apple API自体のエラーコードを直接パースして文書化している**という
    点で、フォーラムの伝聞(人間が見たエラーを書き写したもの)より一段階、情報源の性質が異なる
    (「一次情報そのもの」ではなく「一次情報に近い二次情報」として扱う)。
  - この文言は「maximum」「too many」「limit」のいずれも含まず、**既存実装(今朝時点)では
    一致しなかった**(後述の修正で対応)。

## 確認できなかった範囲(正直な記録)

- Apple公式の開発者向けドキュメントで、エラーメッセージの正確な文言(複数バリエーション含む)を
  列挙したページは見つからなかった(Appleは数値の上限は公開しているが、UI/APIの文言そのものを
  リファレンスとしては公開していない)。
- 「過去7日以内に作成されたbundle ID数」という**preflightの数え方**(=同時保有数ではなく
  新規作成数)が、実際のApple側の判定ロジックと厳密に一致するかどうかは、Apple公式情報からは
  依然として確認できない(§1の解釈上の注意のとおり)。
- 既存テスト(`accountLimitLikelyCatchesAPubliclyReportedWordingVariant...`、2026-12-27作成分)の
  「You have registered too many App IDs in the last 7 days」という文言自体は、**今回の検索では
  独立した裏付けが見つからなかった**(前回の「publicly reported」という記載は、今回の再確認では
  裏付けを再現できなかった、ということを正直に記録する——以下の修正でテストのコメントを
  「未確証だが尤もらしい」に訂正した)。
- 実際にこのプロジェクトのビルドが週次上限に当たって出力した生ログは、引き続き1件も存在しない
  (`realistic21-20261227/RESULTS.md`時点の4件は生ログ捕捉より前)。

## preflightの文言・判定への対応: 最小修正(汎用経路)

裏取りの結果、**不足(見逃し)が1件見つかった**ため、根拠に基づき最小修正した:

- `Sources/HarnessCore/PhysicalDeviceInstallLaunchRetry.swift`の`accountLimitLikely(rawLog:)`に、
  3つ目のカテゴリ`mentionsRegistrationWindow`(「register」と「7 day」の両方を含む)を追加し、
  `mentionsAppID`との組み合わせでも一致するようにした。個別の固定フレーズを2つ追加するのでは
  なく、1つの一般カテゴリとして追加した(将来の別の言い回しも、このカテゴリに当てはまれば
  追加のハードコード無しで一致する)。
- 既存の「app id limit」フレーズ一致・「maximum number of」/「too many」カテゴリには変更を
  加えていない(§1・§2で裏付けが確認できたため)。
- `Tests/HarnessAppTests/PhysicalDeviceInstallLaunchRetryTests.swift`:
  - 新規テスト`accountLimitLikelyCatchesTheRegistrationWindowWordingConfirmedViaSideStoresDocumentedAppleErrorCode`:
    今回新たに確認できた2文言(「You may only register 10 App IDs every 7 days.」・
    「You cannot register more than 10 App IDs within a 7 day period.」)が一致することを固定。
  - 新規テスト`accountLimitLikelyDoesNotFirePurelyOnAnUnrelatedRegistrationOrSevenDayMention`:
    「register」「7 day」が無関係な文脈(App ID言及なし)で共存しても誤って一致しないことを固定
    (既存の「rate limit」誤検知防止テストと同じ考え方)。
  - 既存テスト`accountLimitLikelyCatchesAPubliclyReportedWordingVariant...`をリネームし
    (`...AnUnconfirmedButPlausibleWordingVariant...`)、コメントを「publicly reported」から
    「今回の再確認では独立した裏付けを再現できなかった、確証のない文言」に訂正した(単発観測・
    未確証の推測を確定のまま残さないため)。

## 確証に何が要るか(明記)

- **実機での再現**が最も直接的だが、新規bundle ID/App ID作成を伴うため、このセッションの
  標準制約で引き続き禁止。
- 代替として、Apple Developer Programの有料サポート窓口や、Apple公式の開発者フォーラムでの
  Apple社員による確認済み回答(フォーラム上のモデレーター認証済み投稿)があれば、ユーザー操作の
  伝聞に頼らない確認になりうるが、本セッションの範囲(読み取り専用のWeb検索)では到達できない。
- 結論: **週次App ID上限の存在自体はApple公式ヘルプページで確認できたが、エラー文言の正確な
  バリエーション一覧と、preflightの「新規作成数」という数え方の厳密な正しさは、引き続き
  未確証のまま**。今回の修正は「見つかった具体的な見逃し1件」への対応であり、仮説全体を
  確定させるものではない。

## 回帰確認

```
$ swift test --filter PhysicalDeviceInstallLaunchRetryTests
Test run with 13 tests in 1 suite passed. (11 既存 + 2 新規)

$ swift test
Test run with 1111 tests in 256 suites passed. (1109 + 2 新規、失敗(✘)0件)

$ check_architecture.sh
既知2件のまま変更なし。
```

## 既存指標との分離

結果は成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック集計のいずれにも混ぜない。
`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には触れていない。Local Factory本体は
起動していない(ビルド・swift testのみ)。新規App ID・bundle ID・実機install・新規合成測定
(realistic29以降)は一切使用・開始していない。単発観測で断定していない(§「確証に何が要るか」)。
