import Foundation
import HarnessCore
import Observation

/// What the Images and Film screens, the preview and the search in the left column share: the works, which are shown,
/// selected, marked or opened large.
@MainActor
@Observable
final class WorksModel {
    enum AgentFilter: CaseIterable { case all, running, asking, history }
    enum Filter: String, CaseIterable { case all, made, derived, running, done, failed, missing }

    /// What the works are read from; when it changes they are read again.
    struct Key: Equatable {
        let counts: [UUID: Int]
        let jobs: [WorkJob]
        let revision: Int
    }

    private(set) var images: [WorkGroup] = []
    private(set) var films: [WorkGroup] = []
    var filter: [Bool: Filter] = [:]
    var selectedID: UUID?
    var marked = Set<UUID>()
    var openID: UUID?
    /// The Film screen's 元画像: a picture the next video starts from.
    var filmPicture: URL?
    let facts = WorkFacts()
    @ObservationIgnored var links: [UUID: UUID]
    @ObservationIgnored let linksFile: URL
    /// The work a request waiting for the consent question belongs to.
    @ObservationIgnored var waitingLink: (text: String, parent: UUID)?
    @ObservationIgnored var leftMode: WorkspaceMode?
    var agentFilter = AgentFilter.all
    private var revision = 0

    init(linksFile: URL = WorkspaceStore.imageFolder.deletingLastPathComponent().appendingPathComponent("work-links.json")) {
        self.linksFile = linksFile
        let saved = (try? Data(contentsOf: linksFile)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        links = saved.reduce(into: [:]) { result, pair in
            if let child = UUID(uuidString: pair.key), let parent = UUID(uuidString: pair.value) { result[child] = parent }
        }
    }

    func key(for store: WorkspaceStore) -> Key {
        Key(counts: Dictionary(store.library.activeRecords.map { ($0.id, $0.project.conversation.count) }) { first, _ in first },
            jobs: Self.jobs(in: store), revision: revision)
    }

    func refresh(from store: WorkspaceStore) {
        let all = WorkCatalog.works(in: store.library.activeRecords, jobs: Self.jobs(in: store), links: links)
        images = WorkCatalog.grouped(all.filter { !$0.isVideo })
        films = WorkCatalog.grouped(all.filter(\.isVideo))
        let ids = Set(all.map(\.id))
        marked.formIntersection(ids)
        if let selectedID, !ids.contains(selectedID) { self.selectedID = nil }
        if let openID, !ids.contains(openID) { self.openID = nil }
    }

    /// Files may have come or gone outside the App.
    func recheck() { revision += 1 }

    func groups(isVideo: Bool) -> [WorkGroup] { isVideo ? films : images }
    func works(isVideo: Bool) -> [Work] { groups(isVideo: isVideo).flatMap(\.all) }

    /// The groups the chosen index entry leaves; a group stays when any work in it fits.
    func shownGroups(isVideo: Bool) -> [WorkGroup] {
        let filter = filter[isVideo] ?? .all
        return groups(isVideo: isVideo).filter { $0.all.contains { Self.fits($0, filter) } }
    }

    func count(_ filter: Filter, isVideo: Bool) -> Int { works(isVideo: isVideo).count { Self.fits($0, filter) } }

    func work(_ id: UUID?) -> Work? {
        guard let id else { return nil }
        return works(isVideo: false).first { $0.id == id } ?? works(isVideo: true).first { $0.id == id }
    }

    /// Every word of the search in the request, the number or the model.
    func matching(_ search: String) -> [Work] {
        let words = search.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return [] }
        return (works(isVideo: false) + works(isVideo: true)).filter { work in
            words.allSatisfy { word in
                [work.instruction, work.model, work.file?.lastPathComponent ?? ""].contains { $0.localizedCaseInsensitiveContains(word) }
            }
        }
    }

    static func fits(_ work: Work, _ filter: Filter) -> Bool {
        switch filter {
        case .all: true
        case .made: work.parentID == nil
        case .derived: work.parentID != nil
        case .running: work.isRunning
        case .done: work.state == .ready
        case .failed: if case .failed = work.state { true } else { work.state == .stopped }
        case .missing: work.state == .missing
        }
    }

    static func jobs(in store: WorkspaceStore) -> [WorkJob] {
        store.imageChanges.values.map { change in
            let state: Work.State = switch change.status {
            case .running(let step): .running(step)
            case .ready: .ready
            case .failed(let message): .failed(message)
            case .stopped: .stopped
            }
            return WorkJob(id: change.id, isVideo: change.isVideo, state: state)
        }
        .sorted { $0.id.uuidString < $1.id.uuidString }
    }
}
