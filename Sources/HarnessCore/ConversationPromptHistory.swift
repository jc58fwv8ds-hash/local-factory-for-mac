import Foundation

/// Reserve room for the user's changing intent independently of verbose model/external responses.
///
/// The window moves in steps (2026-12-07). Each message is cut to a fixed size of its own, and the oldest user message and
/// the oldest answer kept start on a turn that is a multiple of its step. A new turn then only adds to the end of the
/// previous prompt, and the model server reuses what it already read. Every few turns the window moves on by a whole
/// step at once. Before, each new turn dropped one old answer and re-cut the older messages to the room left, so after
/// six answers the prompt changed right after the system message and was read again in full every turn.
public struct ConversationPromptHistory: Sendable {
    public static let maximumCharacters = 24_000
    public static let maximumUserMessages = 12
    public static let maximumReferences = 8
    /// Turns the window moves at once. Between moves 7–12 user messages stay in it, and 6–8 short answers (fewer long ones,
    /// which fill the room). A simulated 60-turn chat (2026-12-07) re-read 6.8K characters a turn instead of 13.7K with
    /// short answers (7 kept on average instead of 6), and 11.0K instead of 17.6K with long ones (about 3 kept either way;
    /// whole now, cut short before).
    public static let userStep = 6
    public static let referenceStep = 3
    public let messages: [InferenceMessage]
    public let wasTruncated: Bool
    /// The latest user message's place in `messages`, its text and its reminder's quoted user context: what
    /// `messages(withLatestContext:)` needs to put this turn's context between the text and the reminder.
    private let latestIndex: Int?
    private let latestText: String
    private let latestClarification: String?

    private struct Entry {
        let turn: Int
        let isUser: Bool
        let message: InferenceMessage
        let wasTruncated: Bool
        var latestParts: (text: String, clarification: String?)? = nil
    }

    public init(project: HarnessProject) {
        let continuation = ContinuationResponsePolicy(project: project)
        let latestUserID = ProjectInstructionContext.userMessages(in: project).last?.id
        var entries: [Entry] = []
        var usersSeen = 0

        for message in project.conversation {
            // The app's own notes are not the model's words: it copied them and claimed files it never made.
            if GeneratedMedia.isNote(message.content) { continue }
            let isUser = message.role == .user && (message.origin == .user || message.origin == .remoteUser)
            if isUser {
                let raw = message.id == continuation?.instruction.id
                    ? continuation?.instructionMessage.content ?? message.content : message.content
                // Only the latest carries the reminder, after its own text: the text itself stays the same next turn.
                let shouldGuard = message.id == latestUserID
                let clarification = shouldGuard
                    ? ConversationClarifyingContext.text(for: project, excluding: message.id) : nil
                let guardLength = shouldGuard
                    ? ConversationResponseGuard.appending(to: "", clarifyingContext: clarification).count : 0
                let excerpt = PromptReferenceText.excerpt(raw, maximumCharacters: max(1, 4_000 - guardLength))
                let content = shouldGuard
                    ? ConversationResponseGuard.appending(to: excerpt, clarifyingContext: clarification) : excerpt
                entries.append(Entry(turn: usersSeen, isUser: true, message: InferenceMessage(role: .user, content: content),
                                     wasTruncated: excerpt != raw,
                                     latestParts: shouldGuard ? (excerpt, clarification) : nil))
                usersSeen += 1
            } else {
                let reference: PromptReferenceText.FormattedReference
                if message.origin == .externalReview {
                    reference = ExternalReviewPromptBoundary.reference(from: message.content, maximumCharacters: 8_100)
                } else {
                    reference = PromptReferenceText.localAnswer(
                        message.content, previous: message.id == continuation?.previousResponse.id,
                        maximumCharacters: 8_100
                    )
                }
                // An answer belongs to the turn of the user message before it.
                entries.append(Entry(turn: max(0, usersSeen - 1), isUser: false, message: reference.message,
                                     wasTruncated: reference.wasTruncated))
            }
        }

        let room = Self.maximumCharacters / 2
        let users = entries.filter(\.isUser)
        let references = entries.filter { !$0.isUser }
        let userStart = Self.start(of: users, count: Self.maximumUserMessages, characters: room, step: Self.userStep)
        // User messages keep half the room for themselves; answers also get what the kept user messages leave unused.
        let userCharacters = users.filter { $0.turn >= userStart }.reduce(0) { $0 + $1.message.content.count }
        let referenceStart = Self.start(of: references, count: Self.maximumReferences,
                                        characters: Self.maximumCharacters - userCharacters, step: Self.referenceStep)
        let kept = entries.filter { $0.turn >= ($0.isUser ? userStart : referenceStart) }
        messages = kept.map(\.message)
        wasTruncated = kept.count < entries.count || kept.contains(where: \.wasTruncated)
        latestIndex = kept.firstIndex { $0.latestParts != nil }
        latestText = latestIndex.flatMap { kept[$0].latestParts?.text } ?? ""
        latestClarification = latestIndex.flatMap { kept[$0].latestParts?.clarification }
    }

    /// The messages with this turn's context (2026-12-07: the 制作 side's reading of the latest instruction, the current
    /// activity, the plan...) after the latest user message's own text and before its reminder. In the system message it
    /// changed the prompt near its start every turn, and the model server read everything again (0 of 35,963 tokens
    /// reused in a live 12-turn 制作 conversation). Here it goes away next turn with the reminder, and what comes before
    /// stays as it was. Not counted against the window's room: it was not when it sat in the system message either.
    public func messages(withLatestContext context: String) -> [InferenceMessage] {
        guard let latestIndex, !context.isEmpty else { return messages }
        var result = messages
        result[latestIndex] = InferenceMessage(role: .user, content: ConversationResponseGuard.appending(
            to: latestText + "\n\n" + context, clarifyingContext: latestClarification))
        return result
    }

    /// The first turn kept: the earliest multiple of `step` from which the entries fit, else the earliest turn that fits
    /// (a few very long answers), else none of them.
    private static func start(of entries: [Entry], count: Int, characters: Int, step: Int) -> Int {
        guard let last = entries.last?.turn else { return 0 }
        func fits(_ start: Int) -> Bool {
            let from = entries.filter { $0.turn >= start }
            return from.count <= count && from.reduce(0) { $0 + $1.message.content.count } <= characters
        }
        if let stepped = stride(from: 0, through: last, by: step).first(where: fits) { return stepped }
        return (0...last).first(where: fits) ?? last + 1
    }
}
