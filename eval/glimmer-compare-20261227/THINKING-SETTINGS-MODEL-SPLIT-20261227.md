# thinking設定のモデル別分離: 切り分け結果(2026-12-27)

監督指示【1】: 現行`02de650`(`reasoning_effort:"low"`単独、Qwen4・Glimmer共通)がQwen4のクラッシュ回避
としては正しいが、Qwen4には短いreasoningが残るトレードオフがある。モデル別に`chat_template_kwargs`を
分離できるなら分離し、できないなら無理に分岐を入れず証拠と代替案を記録する、という指示に対する切り分け
結果。

## 結論(先に)

**`InferencePayloadEncoder.body(for:)`(`Sources/HarnessCore/InferencePayloadEncoding.swift`)の時点では、
モデル(アーキテクチャ)を確実には識別できない。** したがって、モデル名文字列に依存する脆い分岐は
**実装しない**。以下に根拠と、識別を確実にするための代替案(将来の拡張案)を記録する。

## 根拠(コード調査、ファイル:行で特定)

1. `InferenceRequest`(`Sources/HarnessCore/InferenceTypes.swift:44-46`)は`runtime`と
   `modelIdentifier: String`のみを持つ。モデルファミリー/能力を表すフィールドは存在しない。
   `InferencePayloadEncoder.body(for:)`(`InferencePayloadEncoding.swift:5-50`)が見るのは
   `request.modelIdentifier`という生の文字列だけ(18・38行目)。

2. `modelIdentifier`は**常に実ファイルパスを含むとは限らない**:
   - カタログの固定エントリ(`ModelCatalog.swift:94`)やCLIで`rem5:`/`backburner:rem5:`付きで
     実際のGGUFパスを打った場合は、確かに`qwen4-35b-a3b-uncensored`等の文字列を含む。
   - 既定(フォールバック)モデルは`"qwen3.8-27b-iq4xs"`(`WorkspaceStore+ModelSelection.swift:44`、
     `AgentStore.swift:65`)で、**パスを一切持たない別名**。`BackburnerServer.modelPath(from:)`
     (`BackburnerServer.swift:31-33`)は「`rem5:`/`gguf:`接頭辞が無ければ既定モデルを意味する」と
     明記しており、設計上パスを復元できない。
   - `PurposeModelOption.model`(`PurposeModels.swift:29,59-63`)はユーザーが編集する
     `purpose-models.json`から読む自由文字列で、スキーマによる内容保証が無い
     (テスト用フィクスチャでも`"rem5:/m/q.gguf"`という汎用プレースホルダーが普通に使われている
     ——`Rem5ServerTests.swift:73-74`)。
   - CLI(`--suite-task`)の場合、`arguments[4]`がそのままモデル文字列になる
     (`SuiteTaskRunner.swift:43`)。これはオペレーターが打つ値であり、スキーマ検証も無い。

3. **現状、カタログに`Muse-Glimmer`のエントリは存在しない**(`grep -rin glimmer Sources Tests`は
   `InferencePayloadEncoding.swift`のコメント2行にしかヒットしない)。Glimmerを正式にカタログへ
   追加する際、識別用の文字列規約を誰がどう決めるかは今の時点で未定——今回の比較評価では私が
   手でCLIにフルパスを打っているだけで、恒久的な規約ではない。

4. 既存の類似機構(`VisualModelCapability`・`seesPictures`、`ModelCatalog.swift:16,100-108`、
   `PurposeModels.swift:47`)は、構造化フラグを持ちつつも、フラグが無い場合に
   **識別子文字列の部分一致(`matchingTokens`)にフォールバックする**設計になっている。つまり
   このコードベース自体が「文字列一致は補助的な手段であり、一次情報源にはしない」という前例を
   すでに持っている。
   さらに重要な点: `ModelSelection.capabilities`(この構造化フラグ)は`InferenceRequest`の
   コンストラクタ(`InferenceTypes.swift:56-71`)に渡す経路が無く、**エンコーダーに届く前に
   捨てられている**。つまり今`chatTemplateFamily`のような新フィールドをカタログ側に足しても、
   `InferenceRequest`まで配線しない限りエンコーダーには届かない。

## 代替案(無理な分岐の代わりに記録する、将来の拡張案)

モデル識別を確実にしたい場合の正しい道筋は、文字列推測ではなく**明示設定**:

1. `ModelCatalogEntry`・`PurposeModelOption`に、`seesPictures`/`VisualModelCapability`と同じ前例で
   `chatTemplateFamily: String?`(例: `"qwen-thinking"` / `"glimmer-reasoning-effort"`)のような
   明示フィールドを追加する。
2. `ModelSelection` → `InferenceRequest`の配線に、今`capabilities`が通っていないのと同じ欠落を埋める
   形で、この新フィールドを追加で通す(`InferenceTypes.swift`のコンストラクタ拡張が必要)。
3. `InferencePayloadEncoder.body(for:)`がこの明示フィールドを見て`ChatTemplateKwargs`を分岐する。

これは`InferenceRequest`の型を広げる設計変更であり、今回のGlimmer比較評価のためだけに導入するには
影響範囲が大きい(全呼び出し箇所の見直しが必要)。**今回はこの変更を実装しない**——指示どおり、
「識別できない場合は証拠と代替案を記録して無理に分岐を入れない」を適用する。

## 現状(`02de650`)の扱い

`reasoning_effort:"low"`単独(モデル非依存の共通設定)のままとする。Qwen4側のトレードオフ
(reasoningが完全に0にならず、短中文で約44〜276文字残る)は既知・記録済みであり、クラッシュを
避けつつ両モデルで動作する現実的な共通解として維持する。下記の検証で、この共通解が実際に
「本文が出て、reasoningが実用上無視できる範囲で、所要時間が許容範囲」であることを実測で確認する。
