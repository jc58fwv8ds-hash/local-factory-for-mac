import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-24: 「植物ごとにメモを書けるようにして」 put `@Attribute(.unique)` on `note: String = ""`. Every new plant started with the
/// same empty note, so the second one collided with the first under SwiftData's uniqueness and the two merged into one.
@Suite struct SharedIdentityCheckTests {
    private func model(_ property: String, class name: String = "Plant") -> (path: String, text: String) {
        ("App/Plant.swift", """
        import SwiftData

        @Model
        final class \(name) {
            var id: UUID = UUID()
            \(property)
            var name: String = ""
        }
        """)
    }

    private func found(_ property: String) -> [SharedIdentityCheck.Finding] {
        SharedIdentityCheck.findings(in: [model(property)])
    }

    @Test func theIncidentItselfIsFound() throws {
        let findings = try #require(found(#"@Attribute(.unique) var note: String = """#).first)
        #expect(findings.name == "note" && findings.path == "App/Plant.swift")
        #expect(findings.message.contains("`note`") && findings.message.contains("空の文字列") && findings.message.contains("`id`"))
    }

    @Test(arguments: [
        "@Attribute(.unique) var count: Int = 0", "@Attribute(.unique) var score: Double = 0.0",
        "@Attribute(.unique) var active: Bool = false", "@Attribute(.unique) var tags: [String] = []",
        "@Attribute([.unique, .externalStorage]) var note: String = \"\"",   // the option written in a list
    ])
    func everySharedDefaultIsFound(_ property: String) {
        #expect(found(property).count == 1, "\(property)")
    }

    @Test func theIdentifierItselfIsLeftAlone() {
        #expect(found("@Attribute(.unique) var id: String = \"\"").isEmpty)
        #expect(found("@Attribute(.unique) var plantID: String = \"\"").isEmpty)
        #expect(found("@Attribute(.unique) var uuid: String = \"\"").isEmpty)
        #expect(found("@Attribute(.unique) var identifier: String = \"\"").isEmpty)
    }

    @Test func aDefaultThatIsNotSharedIsLeftAlone() {
        #expect(found("@Attribute(.unique) var token: String = UUID().uuidString").isEmpty)
        #expect(found("@Attribute(.unique) var startedAt: Date = Date()").isEmpty)
        #expect(found("@Attribute(.unique) var serial: Int = Int.random(in: 0...99)").isEmpty)
    }

    @Test func noAttributeOrNoDefaultIsLeftAlone() {
        #expect(found("var note: String = \"\"").isEmpty)   // no .unique at all
        #expect(found("@Attribute(.unique) var note: String").isEmpty)   // no default; init may give each a real one
        #expect(found("@Attribute(.preserveValueOnDeletion) var note: String = \"\"").isEmpty)   // a different option
    }

    @Test func onlyInsideAStoredModelCounts() {
        let struct_ = "struct Draft {\n    @Attribute(.unique) var note: String = \"\"\n}"
        #expect(SharedIdentityCheck.findings(in: [("App/Draft.swift", struct_)]).isEmpty)
        // A class without @Model is not SwiftData's doing: the same text, only the marker removed.
        let plainClass = "final class Draft {\n    @Attribute(.unique) var note: String = \"\"\n}"
        #expect(SharedIdentityCheck.findings(in: [("App/Draft.swift", plainClass)]).isEmpty)
    }

    @Test func theLineReportedIsTheDeclarationsOwnLine() throws {
        let (path, text) = model("@Attribute(.unique) var note: String = \"\"")
        let finding = try #require(SharedIdentityCheck.findings(in: [(path, text)]).first)
        #expect(text.components(separatedBy: "\n")[finding.line - 1].contains("@Attribute(.unique) var note"))
    }
}
