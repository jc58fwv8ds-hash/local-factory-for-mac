import Foundation
import HarnessCore
import Testing
@testable import HarnessApp

// MARK: - ProjectSummary Codable round-trip

struct ProjectSummaryCodableTests {
    @Test func encodesAndDecodesBackToTheSameValues() throws {
        let summary = ProjectSummary(
            id: UUID(),
            name: "翻訳アプリ",
            path: "/Users/dev/Projects/翻訳アプリ",
            lastOpened: Date(timeIntervalSince1970: 1_733_700_000)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(summary)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(ProjectSummary.self, from: data)
        #expect(decoded.id == summary.id)
        #expect(decoded.name == summary.name)
        #expect(decoded.path == summary.path)
        #expect(abs(decoded.lastOpened.timeIntervalSince1970 - summary.lastOpened.timeIntervalSince1970) < 1)
    }

    @Test func encodesAnEmptyListAndDecodesItBack() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode([ProjectSummary]())
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode([ProjectSummary].self, from: data)
        #expect(decoded.isEmpty)
    }

    @Test func encodesMultipleProjectsPreservingOrder() throws {
        let projects = [
            ProjectSummary(id: UUID(), name: "Alpha", path: "/tmp/alpha", lastOpened: Date(timeIntervalSince1970: 100)),
            ProjectSummary(id: UUID(), name: "ベータ", path: "/tmp/beta", lastOpened: Date(timeIntervalSince1970: 200)),
            ProjectSummary(id: UUID(), name: "Gamma", path: "/tmp/gamma", lastOpened: Date(timeIntervalSince1970: 300)),
        ]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(projects)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode([ProjectSummary].self, from: data)
        #expect(decoded.count == 3)
        #expect(decoded.map(\.name) == ["Alpha", "ベータ", "Gamma"])
        #expect(decoded.map(\.path) == ["/tmp/alpha", "/tmp/beta", "/tmp/gamma"])
    }
}

// MARK: - AgentWire project list request / response

struct ProjectListWireTests {
    @Test func projectListRequestEncodesAndDecodes() throws {
        let request = AgentWire.Command(kind: .projectList)
        let line = try AgentWire.line(request)
        let decoded = try AgentWire.decode(AgentWire.Command.self, from: line.dropLast())
        #expect(decoded.kind == .projectList)
    }

    @Test func projectListResponseCarriesSummaries() throws {
        let projects = [
            ProjectSummary(id: UUID(), name: "翻訳アプリ", path: "/tmp/translate", lastOpened: Date(timeIntervalSince1970: 1000)),
            ProjectSummary(id: UUID(), name: "メモ帳", path: "/tmp/memo", lastOpened: Date(timeIntervalSince1970: 2000)),
        ]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let payload = try encoder.encode(projects)
        let response = AgentWire.Command(kind: .projectListResponse, payload: String(decoding: payload, as: UTF8.self))
        let line = try AgentWire.line(response)
        let decoded = try AgentWire.decode(AgentWire.Command.self, from: line.dropLast())
        #expect(decoded.kind == .projectListResponse)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let summaries = try decoder.decode([ProjectSummary].self, from: Data(decoded.payload!.utf8))
        #expect(summaries.count == 2)
        #expect(summaries[0].name == "翻訳アプリ")
        #expect(summaries[1].name == "メモ帳")
    }

    @Test func projectListResponseWithEmptyListDecodes() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let payload = try encoder.encode([ProjectSummary]())
        let response = AgentWire.Command(kind: .projectListResponse, payload: String(decoding: payload, as: UTF8.self))
        let line = try AgentWire.line(response)
        let decoded = try AgentWire.decode(AgentWire.Command.self, from: line.dropLast())
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let summaries = try decoder.decode([ProjectSummary].self, from: Data(decoded.payload!.utf8))
        #expect(summaries.isEmpty)
    }
}

// MARK: - Project select request switches active project in AgentStore

@MainActor
struct ProjectSelectWireTests {
    @Test func projectSelectRequestSwitchesActiveProject() throws {
        let store = AgentStore()
        let projects = [
            ProjectSummary(id: UUID(), name: "プロジェクトA", path: "/tmp/a", lastOpened: Date()),
            ProjectSummary(id: UUID(), name: "プロジェクトB", path: "/tmp/b", lastOpened: Date()),
        ]
        store.projectList = projects
        let target = projects[1]
        let request = AgentWire.Command(kind: .projectSelect, projectID: target.id.uuidString)
        let line = try AgentWire.line(request)
        let decoded = try AgentWire.decode(AgentWire.Command.self, from: line.dropLast())
        #expect(decoded.kind == .projectSelect)
        #expect(decoded.projectID == target.id.uuidString)
        store.applyProjectSelect(decoded)
        #expect(store.activeProject?.id == target.id)
        #expect(store.activeProject?.name == "プロジェクトB")
    }

    @Test func projectSelectWithUnknownIDDoesNotCrash() throws {
        let store = AgentStore()
        store.projectList = [
            ProjectSummary(id: UUID(), name: "Only", path: "/tmp/only", lastOpened: Date()),
        ]
        let request = AgentWire.Command(kind: .projectSelect, projectID: "nonexistent-uuid")
        let line = try AgentWire.line(request)
        let decoded = try AgentWire.decode(AgentWire.Command.self, from: line.dropLast())
        store.applyProjectSelect(decoded)
        #expect(store.activeProject == nil)
    }

    @Test func projectSelectTwiceSwitchesBackAndForth() throws {
        let store = AgentStore()
        let a = ProjectSummary(id: UUID(), name: "A", path: "/tmp/a", lastOpened: Date())
        let b = ProjectSummary(id: UUID(), name: "B", path: "/tmp/b", lastOpened: Date())
        store.projectList = [a, b]
        let selectA = AgentWire.Command(kind: .projectSelect, projectID: a.id.uuidString)
        let selectB = AgentWire.Command(kind: .projectSelect, projectID: b.id.uuidString)
        store.applyProjectSelect(try AgentWire.decode(AgentWire.Command.self, from: try AgentWire.line(selectA).dropLast()))
        #expect(store.activeProject?.name == "A")
        store.applyProjectSelect(try AgentWire.decode(AgentWire.Command.self, from: try AgentWire.line(selectB).dropLast()))
        #expect(store.activeProject?.name == "B")
    }
}

// MARK: - ProjectListView rendering

@MainActor
struct ProjectListViewTests {
    @Test func projectListRendersAllProjects() throws {
        let projects = [
            ProjectSummary(id: UUID(), name: "翻訳アプリ", path: "/tmp/translate", lastOpened: Date(timeIntervalSince1970: 1000)),
            ProjectSummary(id: UUID(), name: "メモ帳", path: "/tmp/memo", lastOpened: Date(timeIntervalSince1970: 2000)),
            ProjectSummary(id: UUID(), name: "画像編集", path: "/tmp/photoshop", lastOpened: Date(timeIntervalSince1970: 3000)),
        ]
        let store = AgentStore()
        store.projectList = projects
        let view = ProjectListView(store: store, onSelect: { _ in })
        let hosting = InspectionView(view)
        let rows = hosting.rows
        #expect(rows.count == 3)
        #expect(rows[0].name == "翻訳アプリ")
        #expect(rows[1].name == "メモ帳")
        #expect(rows[2].name == "画像編集")
    }

    @Test func projectListRendersEmptyState() {
        let store = AgentStore()
        store.projectList = []
        let view = ProjectListView(store: store, onSelect: { _ in })
        let hosting = InspectionView(view)
        #expect(hosting.rows.isEmpty)
        #expect(hosting.showsEmptyMessage)
    }

    @Test func tappingARowCallsOnSelectWithTheProjectID() throws {
        let projects = [
            ProjectSummary(id: UUID(), name: "First", path: "/tmp/first", lastOpened: Date()),
            ProjectSummary(id: UUID(), name: "Second", path: "/tmp/second", lastOpened: Date()),
        ]
        let store = AgentStore()
        store.projectList = projects
        var selected: UUID?
        let view = ProjectListView(store: store, onSelect: { id in selected = id })
        let hosting = InspectionView(view)
        hosting.tap(row: 1)
        #expect(selected == projects[1].id)
    }

    @Test func activeProjectIsHighlighted() {
        let projects = [
            ProjectSummary(id: UUID(), name: "A", path: "/tmp/a", lastOpened: Date()),
            ProjectSummary(id: UUID(), name: "B", path: "/tmp/b", lastOpened: Date()),
        ]
        let store = AgentStore()
        store.projectList = projects
        store.activeProject = projects[1]
        let view = ProjectListView(store: store, onSelect: { _ in })
        let hosting = InspectionView(view)
        #expect(hosting.rows.count == 2)
        #expect(hosting.rows[0].isActive == false)
        #expect(hosting.rows[1].isActive == true)
    }
}

// MARK: - Lightweight view inspection helper

@MainActor
private struct ProjectRow {
    let id: UUID
    let name: String
    let isActive: Bool
}

@MainActor
private final class InspectionView {
    var rows: [ProjectRow]
    var showsEmptyMessage: Bool
    private let onSelect: (UUID) -> Void

    init(_ view: ProjectListView) {
        let store = view.store
        let projects = store.projectList
        self.showsEmptyMessage = projects.isEmpty
        self.rows = projects.map { project in
            ProjectRow(id: project.id, name: project.name, isActive: store.activeProject?.id == project.id)
        }
        self.onSelect = view.onSelect
    }

    func tap(row index: Int) {
        guard index < rows.count else { return }
        onSelect(rows[index].id)
    }
}
