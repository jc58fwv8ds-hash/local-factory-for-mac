import Foundation

/// The end of an おまかせ run whose build and checks went through, told in parts (2026-11-25 review): what this run changed,
/// and what was already failing before it and still fails. A run that set old failing tests aside must not end with
/// 「ビルドとテストに合格しました」 as if every test passed, and a change whose step check could not be read is not
/// reported as checked.
public struct RunVerdict: Equatable, Sendable {
    /// Files saved by this run.
    public var saved: Int
    public var repairRounds: Int
    /// Test files that failed before this run, were set aside, and still fail (file names).
    public var stillFailingBefore: [String]
    /// Files of the plan left unchanged because the change would not do what the step asked.
    public var leftOut: [String]
    /// New files of this run taken out again because the build kept failing on them.
    public var removed: [String]
    /// Files saved although the check of their step gave no answer that could be read.
    public var unverified: [String]
    /// What would not work on the iPhone although it builds and passes, and is still there after its repair: the file and why.
    public var unusable: [String]
    /// What was asked for and, read from the code, still cannot be done in the app (in the words of the request).
    public var notWorking: String?
    /// The code was read against the request and the answer could not be read.
    public var requestUnread: Bool
    /// 「続けて」 after a run that left only errors: the leftover errors were fixed.
    public var fixedLeftover: Bool
    /// Verification could not run because of the environment (its plain-words title); the change is unverified.
    public var environmentUnverified: String?

    public init(saved: Int, repairRounds: Int, stillFailingBefore: [String] = [], leftOut: [String] = [], removed: [String] = [],
                unverified: [String] = [], unusable: [String] = [], notWorking: String? = nil, requestUnread: Bool = false, fixedLeftover: Bool = false,
                environmentUnverified: String? = nil) {
        self.saved = saved
        self.repairRounds = repairRounds
        self.stillFailingBefore = stillFailingBefore.sorted()
        self.leftOut = leftOut.sorted()
        self.removed = removed.sorted()
        self.unverified = unverified.sorted()
        self.unusable = unusable.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        self.notWorking = notWorking
        self.requestUnread = requestUnread
        self.fixedLeftover = fixedLeftover
        self.environmentUnverified = environmentUnverified
    }

    /// Every test passed and every step was checked and went in.
    public var isFullPass: Bool {
        stillFailingBefore.isEmpty && leftOut.isEmpty && removed.isEmpty && unverified.isEmpty && unusable.isEmpty && environmentUnverified == nil
            && notWorking == nil && !requestUnread
    }

    public var message: String {
        let counts = fixedLeftover ? "修正 \(repairRounds) 回" : "保存 \(saved) 件、修正 \(repairRounds) 回"
        if isFullPass {
            if fixedLeftover, repairRounds == 0 { return "できました。残っていた所はもうなく、ビルドとテストに合格しました。" }
            return fixedLeftover
                ? "できました。残っていたエラーを直して、ビルドとテストに合格しました(\(counts))。"
                : "できました。ビルドとテストに合格しました(\(counts))。"
        }
        var lines: [String] = []
        let what = fixedLeftover ? "残っていたエラーの直し" : "今回の変更"
        if let environmentUnverified {
            lines.append("\(what): 保存しました(\(counts))。")
            lines.append("未検証: \(environmentUnverified)\(environmentUnverified.hasSuffix("。") ? "" : "。")検証環境の都合でビルドとテストを確認できませんでした。"
                + "コードの問題とは限らないので止めずに進めましたが、合格したわけではありません。")
        } else if stillFailingBefore.isEmpty {
            lines.append("\(what): ビルドとテストは通りました(\(counts))。")
        } else {
            lines.append("\(what): ビルドは通り、前から通らないテスト以外は通りました(\(counts))。")
            lines.append("前からの不合格: \(stillFailingBefore.joined(separator: "、")) のテストは、今回の前から通らず、今も通らないままです。"
                + "全部のテストに合格したわけではありません。")
        }
        if let notWorking {
            // Read, not tried: the words leave room for the reader being wrong.
            lines.append("まだできない所: コードを読み返すと、\(notWorking)が、まだできないようです。動かして確かめてください。"
                + "できないときは「続けて」と書けば、そこを直します。")
        }
        if !unusable.isEmpty {
            lines.append("直りきらなかった所: \(unusable.joined(separator: "、"))。ビルドとテストには出ませんが、iPhone で使うと困るかもしれません。"
                + "動かして確かめ、困るときは、その所を直すよう書いてください。")
        }
        if !unverified.isEmpty {
            lines.append("未確認: \(unverified.joined(separator: "、")) は、頼まれたとおりの変更かを確かめる返事が読めなかったので、"
                + "確かめられないまま保存しました。")
        }
        if requestUnread {
            lines.append("未確認: 頼まれたことが画面からできるかをコードから確かめる返事が読めませんでした。動かして確かめてください。")
        }
        if !removed.isEmpty {
            lines.append("外したもの: \(removed.joined(separator: "、")) は、直し続けてもビルドが通らなかったので外しました(コピーは .harness-removed にあります)。"
                + "頼まれたことの一部が入っていません。「続けて」と書けば、もう一度作ります。")
        }
        if !leftOut.isEmpty {
            lines.append("入れられなかった変更: \(leftOut.joined(separator: "、")) は、書き直しても頼まれたとおりにならなかったので元のままです。"
                + "「続けて」と書けば、そこをもう一度試します。")
        }
        return lines.joined(separator: "\n")
    }
}
