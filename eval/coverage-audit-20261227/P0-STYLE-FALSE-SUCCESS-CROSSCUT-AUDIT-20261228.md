# P0と同型の偽成功経路の横断監査(2026-12-28(月))

`b1c9562`(NewAppDeviceE2EChecks.swiftのP0修正)と同じ4つの観点で、関連するコードパスを横断的に
確認した。**新規App ID作成・実機installは一切行わず、読み取りと静的な検索のみ**で行った。

## 観点

1. 準備不足・対象なしをPASS/成功扱いする経路(`guard ... else { print(...); return }`、throwなし)。
2. 失敗を`try?`や空`catch`で握りつぶす経路。
3. 終了コードだけで成功判定し、実体(生存・成果物)を確認しない経路。
4. 失敗証拠を消してからパスだけ報告する経路。

## 検索範囲

- `Sources/HarnessCoreChecks/*.swift`(全46ファイル、実機・実Simulator・実App Libraryなど実環境と
  やり取りする統合検査が集まる場所——今回のP0もここにあった): 全7件の`catch {`ブロックを1つずつ
  確認。
- `Sources/HarnessCoreChecks/`の中で、デバイス・Simulator・App Library発見など「対象が無いかも
  しれない」入口を持つ4ファイル(`PhysicalDeviceIntegrationChecks.swift`・
  `SimulatorIntegrationChecks.swift`・`AppleAppLibraryIntegrationChecks.swift`・
  `ComputerOperationChecks.swift`)を個別に確認。
- `Sources/HarnessApp/`配下で、外部プロセス・外部リソースと直接やり取りする実運用コード
  (`ImageGenerationService.swift`・`Qwen3TTSMLXInstaller+Validation.swift`・
  `ModelAcquisitionChecks.swift`・`ModelHostResourceChecks.swift`・`VoiceArchitectureChecks.swift`)
  を確認。
- `grep -rn "kept at\|project kept\|保存され\|残され"`(観点4の直接検索)を`Sources/`全体に実行。
- `grep -rn "try? await"`を`Sources/HarnessCore/`・`Sources/HarnessApp/`に実行(66件)——このうち
  削除・ログ等の「失敗しても本質的に問題ない後始末」用途ではないものが無いかを、上記の個別ファイル
  確認の中で判定した。

## 見つかったもの: 今回は無し(証拠として記録)

- `Sources/HarnessCoreChecks/`の7件の`catch`のうち、2件(`ConversationEvaluationChecks.swift`・
  `ReplySuggestionEvaluationChecks.swift`)は「個別の失敗を記録してから次のシナリオへ進み、最後に
  `try expect(failureCount == 0, ...)`で全体を失敗させる」という、正しく設計された集計パターン
  だった(`grep`で両ファイルの`failureCount`/`failures`の使われ方を確認済み)。2件
  (`ProductionE2EChecks.swift`・`ProductionMultiItemFixture.swift`)は`catch { try? 後始末; throw
  error }`——後始末の失敗だけを無視し、本体のエラーは再送出している、問題のないパターン。残り3件は
  `CheckSupport.swift`(ヘルパー定義自体)・`NewAppDeviceE2EChecks.swift`(修正済みのP0そのもの)・
  `TermExplanationChecks.swift`(フェイクのテストダブル内)。
- `PhysicalDeviceIntegrationChecks.swift`・`SimulatorIntegrationChecks.swift`・
  `AppleAppLibraryIntegrationChecks.swift`はいずれも、対象が見つからない場合`require`/`expect`で
  **throwする**(P0のように黙って`return`しない)。
- `ImageGenerationService.swift`は、ツールの終了コードだけでなく**実際に出力ファイルが更新された
  か(`madeAnew(output:before:)`)を確認してから成功とする**設計で、2026-11-25の既存レビューで
  まさにこの観点(「終了コードだけ見ていなかった」)が一度直されている形跡がコメントに残っている
  (観点3の正例)。部分成功(`.partial`)はファイルを残したまま**明示的にエラーとして投げる**
  (観点4的な「証拠を残して正直に失敗を報告する」の正例)。
- `Qwen3TTSMLXInstaller+Validation.swift`の`modelLooksComplete()`も、終了コードではなく実際の
  ファイルサイズを期待値と突き合わせている。
- `grep`での「kept at」直接検索に該当したのは、修正済みのP0自身(`DeviceE2EOutcome.swift`の
  コメント・`NewAppDeviceE2EChecks.swift`の修正後コード)のみだった。

## 検索しなかった範囲(正直な記録)

- `TaskOrchestrator`・`HarnessExecution`(examiner・偽成功判定の中核)は、本セッション以前から
  `eval/detector-audit-20261227/`(7クラス敵対的監査)・`eval/false-completion-check-audit-20261225.md`
  等で既に専用の監査履歴があるため、今回は**重複監査として対象外**にした(別の既存の監査体系が
  継続的にカバーしている領域という判断)。
- `Sources/HarnessApp/`配下の`try? await`66件全てを1件ずつ遡及したわけではなく、上記の個別
  ファイル確認で代表例を確認したに留まる——全件の機械的な再分類は今回の時間内では行っていない。

## 結論

今回の検索範囲では、P0と同型の新しい偽成功経路は見つからなかった。見つからなかったこと自体を
「無い」と断定する根拠にはせず、上記の検索範囲の外側(特に`try? await`66件の残り、
`Sources/HarnessExecution/`配下の個々のファイル)は未確認のまま記録する。
