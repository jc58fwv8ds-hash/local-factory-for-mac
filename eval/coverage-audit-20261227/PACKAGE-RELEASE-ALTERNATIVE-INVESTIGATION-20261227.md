# package_release.shを使わない起動確認の代替経路: 調査結果(起動せず、2026-12-27(日))

`scripts/package_release.sh`には一切触れず(実行も内容の変更もしていない)、読み取り専用の調査
(ファイル構造の比較・コード検索)のみで判断した。**Local Factory(Harness.app)自体は、この調査
でも一切起動していない**——セッションの標準制約(GUI本体を起動しない)を本指示でも維持した。

## 調査結果: 代替経路は無い(理由を証拠付きで明記)

1. `Package.swift`で`Harness`は`.executable(name: "Harness", targets: ["HarnessApp"])`と
   宣言されているプレーンな実行体であり、SwiftPMは**macOSの`.app`バンドルを自動生成しない**
   (`swift build --product Harness`の成果物は`.build/debug/Harness`という裸のMach-O実行体のみ、
   `.app`構造は無い——前回の調査で確認済み)。
2. `Sources/HarnessApp/PurposeModelSettings.swift`等のコードは、設定リソースを
   `Bundle.main.url(forResource: "purpose-models", withExtension: "json")`で**`Bundle.main`
   から**取得している(SwiftPMのパッケージリソース用の`Bundle.module`ではなく)。
3. 実際に`purpose-models.json`が存在する場所を確認したところ:
   - 正しくパッケージ化された`outputs/Harness-v0.9.276.app/Contents/Resources/
     purpose-models.json`には**存在する**。
   - `swift build`が生成する`.build/debug/`直下、およびSwiftPMが自動生成する
     `.build/debug/Harness_HarnessApp.bundle/Contents/Resources/`のどちらにも**存在しない**。
4. 裸の実行体(`.build/debug/Harness`)を直接起動した場合、`Bundle.main`はその実行体自身の
   ディレクトリ(`.build/debug/`)を指す(`.app`構造が無いため)。したがって上記3の結果どおり、
   `purpose-models.json`の読み込みは失敗する(`nil`が返る)——**`package_release.sh`相当の
   パッケージング(アイコン・Info.plist・Resources配置・署名)を経ない限り、アプリは必要な
   リソースを見つけられず、正しく動作しない**ことがコードとファイル配置の両面から確認できた。

## 結論

**package_release.shを使わない代替経路は無い。** 裸の実行体を起動すること自体はこのセッションの
標準制約(Local Factory自体を起動しない)に反するため試みていないが、仮に制約が無かったとしても、
上記3・4の証拠から**正常に動作しない(必須リソースが見つからない)ことが起動前から分かっている**。

## 必要な最小のユーザー操作(1点)

`scripts/package_release.sh`を、ユーザー自身の手で、`origin/main`(`d1d6ad1`)をチェックアウトした
状態(または現在の`main`そのもの、既に`d1d6ad1`まで前進済み)に対して実行し、新しい`.app`
(例: `outputs/Harness-v0.9.277.app`のような次の連番)を生成すること。これ以外に、今回反映した
内容(ClarifyStage・holdout機構・実機自己修復の整理等)を実際に動くアプリとして確認する方法は
見つからなかった。
