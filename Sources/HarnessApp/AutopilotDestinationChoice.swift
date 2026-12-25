import Foundation
import HarnessCore
import Observation

/// AUTOPILOT asked for in a chat (2026-12-23, the user: CHAT でも使えるように。書き込み先の確認は省かない). A chat has no folder,
/// so where to write is chosen first; what is kept here belongs to this session, the chat's last project to its record.
struct ChatAutopilotState {
    /// The open sheet. Nothing is written, and no project made, while it is here.
    var choice: AutopilotDestinationChoice?
    /// The chat that asked for the run of a project: how it goes is written back to both.
    var asking: [UUID: Asking] = [:]
    /// Projects whose request is being read (pictures, crash reports, splitting) before the run opens.
    var preparing: Set<UUID> = []

    struct Asking: Equatable {
        let chatID: UUID
        let run = UUID()
    }
}

/// What the sheet 「書き込み先を選ぶ」 shows and what the user picks on it.
@MainActor
@Observable
final class AutopilotDestinationChoice: Identifiable {
    enum Destination: Hashable { case project(UUID), new }

    struct Candidate: Identifiable, Equatable {
        let id: UUID
        let name: String
        let summary: String
        let path: String
        /// Its folder is on the disk.
        let isAvailable: Bool
        /// The project this chat wrote to last.
        let isLinked: Bool
        let isSimilar: Bool
    }

    let id = UUID()
    let chatID: UUID
    /// The words as written, for the chat.
    let typed: String
    /// What is planned from: the words, with the request and the answer they point back at.
    let text: String
    /// What it is about, for the name and for looking for the same project.
    let subject: String
    /// 「続けて」 to the project this chat wrote to last.
    let continues: Bool
    /// 「1はA」 to what that project asked.
    let answer: VagueRequestAnswer?
    let pictures: Int
    /// Attachments an AUTOPILOT run does not take; they stay at the composer.
    let leftOut: [String]
    let candidates: [Candidate]
    let defaultParent: URL?
    private let takenFolders: Set<String>

    private(set) var destination: Destination?
    private(set) var name: String
    private(set) var chosenParent: URL?
    /// The folder's name once the user has written one; until then it follows the name.
    private var writtenFolderName: String?
    var confirmsSeparate = false
    /// Why it could not start.
    var problem: String?

    var pointsBack: Bool { text != typed }

    /// Nil when the words only say 「お願い」 and nothing before them says what to make.
    init?(chat: ProjectRecord, typed: String, library: ProjectLibrary, defaultParent: URL?, pictures: Int = 0, leftOut: [String] = []) {
        let projects = library.activeRecords(of: .code).filter { $0.sourceLocation != nil }
        let linked = projects.first { $0.id == chat.autopilotProjectID && Self.exists($0.sourceLocation) }
        let conversation = chat.project.conversation
        // What was talked about since the chat's last run is what 「お願い」 means; that run is meant when there was nothing.
        let talk = Array(conversation[(conversation.lastIndex { $0.content.hasSuffix(ChatAutopilotWords.starts) } ?? 0)...])
        let talked = CodeChatFollowUp.subject(of: talk)
        let answer = linked == nil ? nil : VagueRequestAnswer(typed, conversation: conversation), answered = answer?.request
        let continues = answered == nil && linked != nil && CodeChatIntent.isContinue(typed) && (talked == nil || typed.contains("続"))
        let followUp = continues ? nil : answered
            ?? CodeChatFollowUp.request(typed, conversation: conversation, pointing: CodeChatFollowUp.pointsBackInChat)
        guard continues || followUp != nil || !CodeChatFollowUp.pointsBackInChat(typed) else { return nil }
        let staysThere = continues || answered != nil
        let subject = followUp == nil ? typed : answered ?? talked ?? CodeChatFollowUp.subject(of: conversation) ?? typed

        chatID = chat.id
        self.typed = typed
        text = followUp ?? typed
        self.subject = subject
        self.continues = continues
        self.answer = answer
        self.pictures = pictures
        self.leftOut = leftOut
        self.defaultParent = defaultParent
        let found = projects.map { record in
            let asked = record.project.conversation.filter { $0.role == .user && $0.origin == .user }.suffix(20).map(\.content)
            return (record, ProjectSimilarity.score(subject, name: record.project.name, summary: record.project.summary, requests: asked))
        }
        // The likely ones first; the rest stay in the order they were last opened.
        func rank(_ item: (record: ProjectRecord, score: Double)) -> Double {
            (item.score >= ProjectSimilarity.threshold && !staysThere ? 1 + item.score : 0) + (item.record.id == linked?.id ? 1 : 0)
        }
        candidates = found.enumerated().sorted { (rank($0.element), -$0.offset) > (rank($1.element), -$1.offset) }.map { _, item in
            Candidate(id: item.0.id, name: item.0.project.name, summary: item.0.project.summary, path: item.0.sourceLocation ?? "",
                      isAvailable: Self.exists(item.0.sourceLocation), isLinked: item.0.id == linked?.id,
                      isSimilar: !staysThere && item.1 >= ProjectSimilarity.threshold)
        }
        // Every folder the library knows, put away or not: the same name is the same app to an iPhone, and replaces it there.
        takenFolders = Set(library.records.compactMap { $0.sourceLocation.map { URL(fileURLWithPath: $0).lastPathComponent.lowercased() } })
        name = ProjectNameSuggestion.displayName(
            from: subject, avoiding: library.records.filter { $0.effectiveKind == .code }.map(\.project.name))

        // 2026-12-25: a name that merely resembles another project (`isSimilar`) used to pre-select it here. A test
        // folder named after its own real-use scenario matched a user's unrelated real project this way, and nothing
        // but reading the folder row-by-row caught it before pressing 開始. `linked` is this chat's own stored,
        // exact destination (chat.autopilotProjectID, checked above): only that may be pre-selected now.
        let open = candidates.filter(\.isAvailable)
        if !staysThere, open.isEmpty || Self.asksForNewApp(subject) {
            destination = .new
        } else {
            destination = linked.map { .project($0.id) }
        }
    }

    // MARK: - Picking

    func choose(_ destination: Destination) { self.destination = destination; problem = nil }
    func rename(_ name: String) { self.name = name; problem = nil }
    func renameFolder(_ name: String) { writtenFolderName = name; problem = nil }
    func move(to parent: URL) { chosenParent = parent; problem = nil }

    var chosen: Candidate? {
        guard case .project(let id) = destination else { return nil }
        return candidates.first { $0.id == id }
    }

    /// The folder the button writes to, shown beside it.
    var destinationPath: String? { destination == .new ? folderPath : chosen?.path }

    // MARK: - A new project

    var parent: URL? { chosenParent ?? defaultParent }
    var folderName: String { writtenFolderName ?? ProjectNameSuggestion.folderName(from: name, isTaken: isTaken) }
    var folderPath: String? { parent?.appendingPathComponent(folderName, isDirectory: true).path }

    /// The project that is already there for this: like the request, or of the same name.
    var twin: Candidate? {
        candidates.first { ProjectNameSuggestion.isSame($0.name, name) } ?? candidates.first(where: \.isSimilar)
    }

    /// Why a new project cannot be made as written.
    var newProblem: String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "名前を入れてください。" }
        if parent == nil { return "置き場所を選んでください。" }
        if folderName.range(of: "^[A-Za-z][A-Za-z0-9]{2,39}$", options: .regularExpression) == nil {
            return "フォルダ名は、英字で始まる 3〜40 文字の英数字にしてください。"
        }
        if takenFolders.contains(folderName.lowercased()) {
            return "フォルダ名「\(folderName)」は別のプロジェクトが使っています。iPhone で同じアプリとして上書きされるので、変えてください。"
        }
        return isTaken(folderName) ? "この置き場所には「\(folderName)」がもうあります。フォルダ名を変えてください。" : nil
    }

    private func isTaken(_ folder: String) -> Bool {
        takenFolders.contains(folder.lowercased()) || Self.exists(parent?.appendingPathComponent(folder).path)
    }

    // MARK: - Starting

    var canStart: Bool {
        switch destination {
        case .project: chosen?.isAvailable == true
        case .new: !continues && answer == nil && newProblem == nil && (twin == nil || confirmsSeparate)
        case nil: false
        }
    }

    private static func exists(_ path: String?) -> Bool { path.map { FileManager.default.fileExists(atPath: $0) } ?? false }

    /// 「…のアプリを作って」, not 「…の文字を大きくして」: something to be made, not a change to what this chat made before.
    private static func asksForNewApp(_ text: String) -> Bool {
        text.range(of: #"(アプリ|ツール|ゲーム)(を|が)?\s*(新しく)?(作|つく|開発|欲し|ほし)"#, options: .regularExpression) != nil
    }
}
