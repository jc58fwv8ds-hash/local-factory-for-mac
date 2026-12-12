import Foundation

/// A rough token estimate for observing and budgeting prompt size (2026-12-10本人決定, item 7). This never changes what
/// is built or sent — it only reads an already-assembled request, so the model server's prompt cache is unaffected.
/// Reuses the ≈2 bytes/token estimate already measured for mixed Japanese/code text elsewhere in this codebase
/// (`DogfoodLocalProposalRunner.contextWindow`), rather than inventing a second, inconsistent approximation.
public enum PromptTokenEstimate {
    public enum Category: String, Sendable, CaseIterable {
        case system, sourceCitation, toolResult, history
    }

    public struct Breakdown: Sendable, Equatable {
        public var system = 0
        public var sourceCitation = 0
        public var toolResult = 0
        public var history = 0
        public var total: Int { system + sourceCitation + toolResult + history }

        public init() {}

        public var asDictionary: [String: Int] {
            ["system": system, "sourceCitation": sourceCitation, "toolResult": toolResult, "history": history]
        }

        fileprivate mutating func add(_ tokens: Int, to category: Category) {
            switch category {
            case .system: system += tokens
            case .sourceCitation: sourceCitation += tokens
            case .toolResult: toolResult += tokens
            case .history: history += tokens
            }
        }
    }

    public static func tokens(forUTF8Bytes bytes: Int) -> Int { bytes / 2 }
    public static func tokens(for text: String) -> Int { tokens(forUTF8Bytes: text.utf8.count) }

    /// The quoted-reference markers already wrap a source/document/visual/external-review excerpt as its own
    /// message (`PromptReferenceText`); anything else non-system is counted as history unless it looks like the
    /// tail of a command's own output quoted inline — there is no dedicated marker for that case, so it is a
    /// heuristic, not an exact classification.
    public static func category(for message: InferenceMessage) -> Category {
        if message.role == .system { return .system }
        let referenceMarkers = [
            PromptReferenceText.sourceMarker, PromptReferenceText.externalReviewMarker,
            PromptReferenceText.visualTextMarker, PromptReferenceText.documentTextMarker,
        ]
        if referenceMarkers.contains(where: { PromptReferenceText.isQuotedReference(message.content, marker: $0) }) {
            return .sourceCitation
        }
        if looksLikeToolOutput(message.content) { return .toolResult }
        return .history
    }

    public static func breakdown(for messages: [InferenceMessage]) -> Breakdown {
        var breakdown = Breakdown()
        for message in messages { breakdown.add(tokens(for: message.content), to: category(for: message)) }
        return breakdown
    }

    private static let toolOutputSignals = [
        "(前の部分のエラー)", "(ここから最後の部分)", "BUILD FAILED", "** BUILD FAILED **",
        "xcodebuild", "Test Suite '", "Compiling ", "swift-tools-version",
    ]

    private static func looksLikeToolOutput(_ content: String) -> Bool {
        toolOutputSignals.contains { content.contains($0) }
    }
}
