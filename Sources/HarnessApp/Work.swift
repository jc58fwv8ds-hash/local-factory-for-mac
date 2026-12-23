import Foundation
import HarnessCore
import HarnessWire

/// One picture or video the App made (or is making), as the Images and Film screens show it. Nothing new is stored for
/// it: it is read from the conversations, where a finished work is a note with its file's path.
struct Work: Identifiable, Equatable {
    enum State: Equatable { case ready, missing, running(String), failed(String), stopped }

    /// The asking message; the note itself when the question is gone.
    let id: UUID
    let projectID: UUID
    var noteID: UUID?
    var file: URL?
    let isVideo: Bool
    let instruction: String
    var model = ""
    let madeAt: Date
    var state: State
    /// The work it is a change of (same kind), and the picture a video was made from.
    var parentID: UUID?
    var sourceID: UUID?
    /// 01, 01-1: its place on the screen.
    var number = ""
    var parentIsMissing = false

    var title: String { WorkCatalog.title(of: instruction) }
    var isRunning: Bool { if case .running = state { true } else { false } }
}

struct WorkGroup: Identifiable, Equatable {
    let original: Work
    let derived: [Work]
    var id: UUID { original.id }
    var all: [Work] { [original] + derived }
}

/// A job as the catalog needs it, without the class it comes from.
struct WorkJob: Equatable {
    let id: UUID
    let isVideo: Bool
    let state: Work.State
}

enum WorkCatalog {
    /// Every work of those projects, newest original first, each with what was made from it.
    static func groups(in records: [ProjectRecord], jobs: [WorkJob], links: [UUID: UUID], isVideo: Bool,
                       exists: (URL) -> Bool = GeneratedMedia.exists) -> [WorkGroup] {
        let all = works(in: records, jobs: jobs, links: links, exists: exists)
        return grouped(all.filter { $0.isVideo == isVideo })
    }

    static func works(in records: [ProjectRecord], jobs: [WorkJob], links: [UUID: UUID],
                      exists: (URL) -> Bool = GeneratedMedia.exists) -> [Work] {
        // The file's name begins with the asking message's id, whichever conversation the note ended up in.
        var asking: [String: (message: ConversationMessage, project: UUID)] = [:]
        for record in records {
            for message in record.project.conversation where message.role == .user {
                asking[String(message.id.uuidString.prefix(8))] = (message, record.id)
            }
        }
        let waiting = Dictionary(jobs.map { ($0.id, $0) }) { first, _ in first }
        var result: [Work] = []
        for record in records {
            var lastUser: ConversationMessage?
            for message in record.project.conversation {
                if message.role == .user {
                    lastUser = message
                    if let job = waiting[message.id], job.state != .ready {
                        result.append(Work(id: message.id, projectID: record.id, isVideo: job.isVideo,
                                           instruction: message.content, madeAt: message.createdAt, state: job.state))
                    }
                } else if let file = GeneratedMedia.file(inNote: message.content) {
                    let owner = asking[file.lastPathComponent.prefix(8).uppercased()]
                    let question = owner?.message ?? lastUser
                    result.append(Work(id: owner?.message.id ?? message.id, projectID: owner?.project ?? record.id,
                                       noteID: message.id, file: file, isVideo: file.pathExtension == "mp4",
                                       instruction: question?.content ?? file.lastPathComponent, model: model(inNote: message.content),
                                       madeAt: question?.createdAt ?? message.createdAt, state: exists(file) ? .ready : .missing))
                }
            }
        }
        var seen = Set<UUID>()
        result = result.filter { seen.insert($0.id).inserted }
        return linked(result, links: links)
    }

    /// What each work was made from: recorded when the App made it from a work, otherwise read the way the generator
    /// reads a conversation — a request there changes the last picture unless it asks for something new.
    private static func linked(_ works: [Work], links: [UUID: UUID]) -> [Work] {
        let known = Dictionary(works.map { ($0.id, $0) }) { first, _ in first }
        var earlier: [UUID: [Work]] = [:]
        var result: [Work] = []
        for var work in works.sorted(by: { $0.madeAt < $1.madeAt }) {
            let before = earlier[work.projectID] ?? []
            if let id = links[work.id], id != work.id, let from = known[id] {
                if from.isVideo == work.isVideo { work.parentID = id } else { work.sourceID = id }
            } else if links[work.id] == nil, !GeneratedMedia.startsAnew(work.instruction) {
                let pictures = before.filter { !$0.isVideo }
                let picture = GeneratedMedia.pointsAtFirstImage(work.instruction) ? pictures.first : pictures.last
                if work.isVideo, picture == nil { work.parentID = before.last?.id }
                else if work.isVideo { work.sourceID = picture?.id }
                else { work.parentID = picture?.id }
            }
            if work.file != nil { earlier[work.projectID, default: []].append(work) }
            result.append(work)
        }
        return result
    }

    static func grouped(_ works: [Work]) -> [WorkGroup] {
        let known = Dictionary(works.map { ($0.id, $0) }) { first, _ in first }
        func root(of work: Work) -> UUID {
            var current = work
            var steps = 0
            while let id = current.parentID, let parent = known[id], steps < 1_000 { current = parent; steps += 1 }
            return current.id
        }
        let families = Dictionary(grouping: works, by: root(of:))
        let originals = works.filter { root(of: $0) == $0.id }.sorted { $0.madeAt > $1.madeAt }
        return originals.enumerated().map { index, original in
            var first = original
            first.number = String(format: "%02d", index + 1)
            let rest = (families[original.id] ?? []).filter { $0.id != original.id }.sorted { $0.madeAt < $1.madeAt }
            return WorkGroup(original: first, derived: rest.enumerated().map { place, work in
                var work = work
                work.number = "\(first.number)-\(place + 1)"
                work.parentIsMissing = work.parentID.flatMap { known[$0] }?.state == .missing
                return work
            })
        }
    }

    /// 「画像ができました(Z-Image Turbo)。…」
    static func model(inNote text: String) -> String {
        guard let open = text.firstIndex(of: "("), let close = text.range(of: ")。") else { return "" }
        let label = text[text.index(after: open)..<close.lowerBound]
        return shortModel(String(label))
    }

    static func shortModel(_ label: String) -> String {
        let name = label.components(separatedBy: CharacterSet(charactersIn: "(（")).first ?? label
        return name.trimmingCharacters(in: .whitespaces)
    }

    /// The request without its asking words: 「海辺、夕方の風景を描いて」 → 「海辺、夕方の風景」.
    static func title(of instruction: String) -> String {
        var text = instruction.split(whereSeparator: \.isNewline).first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
        let whole = text
        for pattern in [#"^(新しく|新しい|別の)[、,\s]*"#,
                        #"((の)?(画像|写真|絵|イラスト|動画)?(を|に))?(描いて|作って|生成して|出して|して)(ください|下さい|ほしい)?[。.!！\s]*$"#] {
            text = text.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        text = text.isEmpty ? whole : text
        return text.count > 26 ? text.prefix(25) + "…" : text
    }
}
