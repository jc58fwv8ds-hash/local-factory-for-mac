import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-24: after 「できました」 the plants the user had saved were not shown any more. What each change does was measured with a
/// store that the old class had written (eval/real-use-20261223).
@Suite struct StoredDataCheckTests {
    private static let id = "var id: UUID", name = "var name: String", interval = "var interval: Int", watered = "var lastWatered: Date"

    private func model(_ properties: [String], class name: String = "Plant") -> (path: String, text: String) {
        ("App/Plant.swift", """
        import SwiftData

        @Model
        final class \(name) {
            \(properties.joined(separator: "\n    "))
            @Transient var isOpen: Bool = false
            var title: String { name }

            init(name: String, note: String = "") {
                var trimmed: String = name
                self.name = trimmed
            }
        }

        enum Place: String, Codable { case indoor, outdoor }
        struct Spot: Codable { var room: String }
        """)
    }
    private func app(_ scene: String, _ more: String = "") -> (path: String, text: String) {
        ("App/PlantApp.swift", "@main struct PlantApp: App {\n    var body: some Scene {\n        WindowGroup { ContentView() }\n            \(scene)\n    }\n}\n\(more)")
    }
    private static let store = (path: "App/Store.swift", text: """
    final class Store {
        let container: ModelContainer
        init() {
            container = (try? ModelContainer(for: Plant.self, configurations: ModelConfiguration("PlantStore")))
                ?? (try! ModelContainer(for: Plant.self, configurations: ModelConfiguration("PlantStore", isStoredInMemoryOnly: true)))
        }
    }
    """)
    private var old: (path: String, text: String) { model([Self.id, Self.name, Self.interval, Self.watered]) }
    private func messages(_ now: [String], since before: [String]? = nil, mayRemove: Bool = false) -> [String] {
        StoredDataCheck.findings(before: [before.map { model($0) } ?? old], after: [model(now)], mayRemove: mayRemove).map(\.message)
    }
    private func adding(_ declaration: String) -> [String] { [Self.id, Self.name, Self.interval, Self.watered, declaration] }

    /// Not opened, or the app ends while it reads.
    @Test(arguments: [("var note: String", "= 初期値"), ("var notes: [String]", "= 初期値"), ("var place: Place", "`Place?`"), ("var place: Place = Place.indoor", "`Place?`"),
                      ("var spot: Spot = Spot(room: \"\")", "`Spot?`"), ("@Attribute(.externalStorage) var photo: Data", "= 初期値")])
    func aNewItemTheOldDataLacks(declaration: String, advice: String) throws {
        let found = StoredDataCheck.findings(before: [old], after: [model(adding(declaration))])
        #expect(found.map(\.line) == [9])
        #expect(try #require(found.first).message.contains(advice))
    }

    @Test(arguments: ["var note: String = \"\"", "var note: String?", "var note: Optional<String>", "var place: Place?", "var place: Place? = Place.indoor", "var tags: [String] = []",
                      "@Transient var isNew: Bool = true", "static var count: Int = 0", "var short: String { name }",
                      "@Transient var place: Place = Place.indoor", "var next: Date {\n        lastWatered\n    }",
                      "var next: Int {\n        var days: Int\n        days = interval\n        return days\n    }"])
    func aNewItemTheOldDataCanDoWithout(declaration: String) { #expect(messages(adding(declaration)).isEmpty) }

    @Test func aRenamedItemLosesItsValues() throws {
        let found = messages([Self.id, Self.name, "var hours: Int", Self.watered])
        #expect(found.count == 1)
        #expect(try #require(found.first).contains("`@Attribute(originalName: \"interval\") var hours: Int`"))
        #expect(found[0].contains("`var interval: Int` を元のまま残し"))
        #expect(messages([Self.id, Self.name, "@Attribute(originalName: \"interval\") var hours: Int", Self.watered]).isEmpty)
        #expect(messages([Self.id, Self.name, "@Attribute(originalName: \"interval\")\n    var hours: Int", Self.watered]).isEmpty)
    }

    /// The heir is matched by type, not by declaration order (2026-12-25 mutation audit: taking the first added item
    /// regardless of type passed every test above, since none of them added more than one item alongside a rename).
    @Test func theHeirIsTheAddedItemOfTheSameTypeNotJustTheFirstOne() throws {
        let found = messages([Self.id, Self.name, "var note: String = \"\"", "var hours: Int", Self.watered])
        #expect(found.count == 1)
        #expect(try #require(found.first).contains("`@Attribute(originalName: \"interval\") var hours: Int`"))
    }

    /// Asked for, it may go; a new name for it is never asked for as the loss of its values.
    @Test func aRemovedItemIsLostUnlessItWasToGo() {
        #expect(messages([Self.name, Self.interval, Self.watered]).map { $0.contains("`var id: UUID` を戻してください") } == [true])
        #expect(messages([Self.name, Self.interval, Self.watered], mayRemove: true).isEmpty)
        #expect(messages([Self.id, Self.name, "var hours: Int", Self.watered], mayRemove: true).count == 1)
        #expect(StoredDataCheck.asksToRemove("間隔の項目を削除して"))
        #expect(!StoredDataCheck.asksToRemove("いい感じに直して"))
    }

    @Test func anotherTypeForTheSameName() {
        func changed(_ from: String, _ to: String) -> Int { messages(["var name: String", to], since: ["var name: String", from]).count }
        #expect(changed("var x: Int", "var x: String") == 1)
        #expect(changed("var x: Date", "var x: Double = 0") == 1)
        #expect(changed("var x: String?", "var x: String") == 1)
        #expect(changed("var x: String?", "var x: String = \"\"") == 0)
        #expect(changed("var x: Int", "var x: Double") == 0)
        #expect(changed("var x: Int", "var x: Int?") == 0)
        #expect(changed("var x: Int = 1", "var x: Int") == 0)
    }

    @Test func anotherNameForTheClass() {
        let new = model([Self.id, Self.name, Self.interval, Self.watered], class: "Flower")
        #expect(StoredDataCheck.findings(before: [old], after: [new]).map { $0.message.contains("`Plant` から `Flower`") } == [true])
        #expect(StoredDataCheck.findings(before: [old], after: [old, new]).isEmpty)
    }

    /// `Store` still names the old place, but no screen uses it any more.
    @Test(arguments: [".modelContainer(for: Plant.self)", ".modelContainer(Self.shared)"])
    func aStoreThatMovedIsFound(scene: String) throws {
        let more = scene.contains("shared") ? "let configuration = ModelConfiguration(schema: Schema([Plant.self]))" : ""
        let found = StoredDataCheck.findings(before: [old, Self.store, app(".modelContainer(store.container)")], after: [old, Self.store, app(scene, more)])
        #expect(found.map(\.path) == ["App/PlantApp.swift"])
        #expect(try #require(found.first).message.contains("「PlantStore」から既定の場所に変わっています"))
        #expect(found[0].message.contains("前の書き方: `.modelContainer(store.container)`"))
    }

    @Test func aStoreThatStayedIsLeftAlone() {
        let before = [old, Self.store, app(".modelContainer(store.container)")]
        #expect(StoredDataCheck.findings(before: before, after: before).isEmpty)
        // A second place for something new, one that is only in memory, and the first store a project gets.
        #expect(StoredDataCheck.findings(before: before, after: before + [("App/Log.swift", "let log = ModelConfiguration(\"Log\", schema: Schema([Entry.self]))")]).isEmpty)
        #expect(StoredDataCheck.findings(before: before, after: before + [("App/Preview.swift", "let preview = ModelConfiguration(isStoredInMemoryOnly: true)")]).isEmpty)
        #expect(StoredDataCheck.findings(before: [app("")], after: [old, app(".modelContainer(for: Plant.self)")]).isEmpty)
    }

    /// A project with its own migration knows what it does.
    @Test func aProjectWithItsOwnMigrationIsLeftAlone() {
        let plan = (path: "App/Plan.swift", text: "enum Plan: SchemaMigrationPlan { static var schemas: [any VersionedSchema.Type] { [] } }")
        #expect(StoredDataCheck.findings(before: [old], after: [model([Self.name]), plan]).isEmpty)
    }

    /// Only what this run changed; a file whose text before is not known counts as unchanged.
    @Test func onlyWhatThisRunChanged() throws {
        let folder = try CodeFolder(["App/Plant.swift": model(adding("var note: String")).text])
        func found(_ saved: [String], _ before: String?) -> [String] {
            StoredDataCheck.diagnostics(request: "メモを書けるようにして", rootURL: folder.root, savedFiles: saved) { _ in before }.map(\.relativePath)
        }
        #expect(found(["App/Plant.swift"], old.text) == ["App/Plant.swift"])
        #expect(found([], old.text).isEmpty)
        #expect(found(["App/Plant.swift"], nil).isEmpty)
        #expect(found(["App/Plant.swift"], "").isEmpty)
    }

    /// What every request carries about the project may speak of deleting as well.
    @Test func onlyTheUsersOwnWordsLetAnItemGo() throws {
        let folder = try CodeFolder(["App/Plant.swift": model([Self.id, Self.name, Self.watered]).text])
        func found(_ request: String) -> Int {
            StoredDataCheck.diagnostics(request: request, rootURL: folder.root, savedFiles: ["App/Plant.swift"]) { _ in old.text }.count
        }
        let purpose = "\n\nこのアプリの目的(直すときもこれを外さないこと。): 不要になった植物を削除できる。"
        #expect(found("いい感じに直して。" + purpose) == 1)
        #expect(found("間隔の項目をなくして。" + purpose) == 0)
    }
}
