import HarnessCore
import Testing

/// 2026-11-25 review: a run with old failing tests set aside ended with 「ビルドとテストに合格しました」.
struct RunVerdictTests {
    @Test func aCleanRunSaysItPassed() {
        let verdict = RunVerdict(saved: 2, repairRounds: 1)
        #expect(verdict.isFullPass)
        #expect(verdict.message == "できました。ビルドとテストに合格しました(保存 2 件、修正 1 回)。")
        #expect(RunVerdict(saved: 0, repairRounds: 3, fixedLeftover: true).message.contains("残っていたエラーを直して"))
    }

    @Test func oldFailuresAreToldApartFromThisChange() {
        let verdict = RunVerdict(saved: 1, repairRounds: 0, stillFailingBefore: ["ReadingTests.swift"])
        #expect(!verdict.isFullPass)
        #expect(!verdict.message.contains("ビルドとテストに合格しました"))
        #expect(!verdict.message.hasPrefix("できました"))
        #expect(verdict.message.contains("今回の変更: ビルドは通り、前から通らないテスト以外は通りました"))
        #expect(verdict.message.contains("前からの不合格: ReadingTests.swift"))
        #expect(verdict.message.contains("全部のテストに合格したわけではありません"))
    }

    @Test func environmentUnverifiedIsNotAPass() {
        let verdict = RunVerdict(saved: 3, repairRounds: 0,
                                 environmentUnverified: "検証環境の書き込み制限が原因です（コードの問題ではありません）")
        #expect(!verdict.isFullPass)
        #expect(!verdict.message.contains("合格しました"))
        #expect(verdict.message.contains("未検証: 検証環境の書き込み制限が原因です"))
        #expect(verdict.message.contains("止めずに進めましたが"))
    }

    @Test func uncheckedAndLeftOutStepsAreNamed() {
        let verdict = RunVerdict(saved: 2, repairRounds: 0, leftOut: ["B.swift"], unverified: ["A.swift"])
        #expect(verdict.message.contains("未確認: A.swift"))
        #expect(verdict.message.contains("入れられなかった変更: B.swift"))
        #expect(!verdict.message.contains("合格しました"))
    }

    /// 2026-12-23: an app nobody could use was reported with 「できました」.
    @Test func whatStaysUnusableOnTheIPhoneIsNotDone() {
        let verdict = RunVerdict(saved: 6, repairRounds: 1, unusable: ["List.swift（ボタンが見えません）", "List.swift（ボタンが見えません）"])
        #expect(!verdict.isFullPass)
        #expect(!verdict.message.hasPrefix("できました") && !verdict.message.contains("合格しました"))
        #expect(verdict.message.contains("ビルドとテストは通りました"))
        #expect(verdict.message.contains("直りきらなかった所: List.swift（ボタンが見えません）。"))
    }

    /// 2026-12-24: 「できました」 twelve times for apps in which what was asked for could not be done.
    @Test func whatCannotBeDoneYetIsNotDone() {
        for verdict in [RunVerdict(saved: 4, repairRounds: 2, notWorking: "「メモを一覧に出す」"), RunVerdict(saved: 4, repairRounds: 0, requestUnread: true)] {
            #expect(!verdict.isFullPass)
            #expect(!verdict.message.hasPrefix("できました") && !verdict.message.contains("合格しました"))
            #expect(verdict.message.contains("動かして確かめてください"))
        }
        let left = RunVerdict(saved: 4, repairRounds: 2, notWorking: "「メモを一覧に出す」").message
        #expect(left.contains("まだできない所: コードを読み返すと、「メモを一覧に出す」が、まだできないようです。"))
        #expect(left.contains("「続けて」と書けば"))
    }

    @Test func aRestThatWasDoneAlreadyIsNotSaidToBeRepaired() {
        #expect(RunVerdict(saved: 0, repairRounds: 0, fixedLeftover: true).message == "できました。残っていた所はもうなく、ビルドとテストに合格しました。")
    }
}
