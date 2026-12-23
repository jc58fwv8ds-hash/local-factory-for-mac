import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// 2026-12-23: the plan's first file declared `DSCornerRadius.lg` and `applyCardStyle()`; the writer of the second was not told.
struct ProjectOutlineTests {
    private let design = """
    import SwiftUI

    enum DSCornerRadius {
        static let sm: CGFloat = 8
        static let lg: CGFloat = 16
        private static let odd: CGFloat = 3
    }
    enum Tab { case home, settings(Int) }
    struct Design {
        enum Line {
            static let thin: CGFloat = 1
        }
        func made() -> Int {
            let inside = 1
            return inside
        }
    }
    private struct Hidden {
        static let secret = 1
    }
    extension View {
        func applyCardStyle() -> some View {
            modifier(CardStyle())
        }
    }
    """

    private func project(_ files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("outline-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for (name, text) in files { try Data(text.utf8).write(to: root.appendingPathComponent(name)) }
        return root
    }

    @Test func theWriterIsToldWhatTheEarlierFilesDeclare() throws {
        let root = try project(["Design.swift": design, "Other.swift": "struct Other { var unnamed = 1 }", "Screen.swift": "struct Screen {}"])
        defer { try? FileManager.default.removeItem(at: root) }
        let told = try #require(ProjectOutline.reference(for: "画面を直す", target: "Screen.swift", writtenBefore: ["Design.swift"], projectRoot: root))
        #expect(told.contains("Design.swift:\n"))
        #expect(told.contains("enum DSCornerRadius { static let sm: CGFloat = 8; static let lg: CGFloat = 16 }"))
        #expect(told.contains("extension View { func applyCardStyle() -> some View }"))
        #expect(told.contains("enum Line { static let thin: CGFloat = 1 }"))
        for hidden in ["odd", "secret", "inside", "unnamed"] { #expect(!told.contains(hidden)) }
    }

    @Test func aTypeTheStepNamesIsToldAndNothingElse() throws {
        let root = try project(["Other.swift": "struct Other { var amount = 1 }", "Screen.swift": "struct Screen { var own = 1 }"])
        defer { try? FileManager.default.removeItem(at: root) }
        let told = try #require(ProjectOutline.reference(for: "Screen で Other の数を出す", target: "Screen.swift", writtenBefore: [], projectRoot: root))
        #expect(told.contains("struct Other { var amount = 1 }") && !told.contains("own"))
        #expect(ProjectOutline.reference(for: "画面を直す", target: "Screen.swift", writtenBefore: [], projectRoot: root) == nil)
    }

    @Test func membersIncludeCasesAndNestedTypes() throws {
        let root = try project(["Design.swift": design])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(ProjectOutline.members(of: "DSCornerRadius", projectRoot: root) == ["sm", "lg"])
        #expect(ProjectOutline.members(of: "Tab", projectRoot: root) == ["home", "settings"])
        #expect(ProjectOutline.members(of: "Line", projectRoot: root) == ["thin"])
        // Only extended here: what it has of its own is not known.
        #expect(ProjectOutline.members(of: "View", projectRoot: root).isEmpty)
    }

    /// The compiler said only this, nine times, and each repair changed the shadow line.
    @Test func theNameBehindAFailedDiagnosticIsNamed() throws {
        let screen = """
        extension View {
            func cardStyle() -> some View {
                self
                    .clipShape(RoundedRectangle(cornerRadius: DSCornerRadius.card))
                    .padding(DSCornerRadius.lg)
            }
        }
        """
        let root = try project(["Design.swift": design, "Screen.swift": screen])
        defer { try? FileManager.default.removeItem(at: root) }
        let hint = try #require(TypeCheckTimeoutHints.hint(
            messages: ["failed to produce diagnostic for expression; please submit a bug report"],
            lines: screen.components(separatedBy: "\n"), errorLines: [2], projectRoot: root, sdkDeclares: { _ in true }))
        #expect(hint.contains("- DSCornerRadius.card: DSCornerRadius に card はありません(あるのは: sm, lg)"))
        #expect(!hint.contains("DSCornerRadius.lg:"))
    }

    @Test @MainActor func aRunTellsTheSecondWriterTheFirstFilesNames() async throws {
        let run = try await ScriptedRun(first: "enum Size { static let small = 1 }", written: [
            "First.swift": ["<<<<<<< いま\nenum Size { static let small = 1 }\n=======\nenum Size { static let large = 2 }\n>>>>>>> 変更後"],
            "Second.swift": ["<<<<<<< いま\nlet second = 1\n=======\nlet second = 2\n>>>>>>> 変更後"]], checked: ["OK", "OK"])
        #expect(run.good == true)
        let asked = try #require(await run.model.instructions(for: "Second.swift").first)
        #expect(asked.contains("enum Size { static let large = 2 }"))
        #expect(!(try #require(await run.model.instructions(for: "First.swift").first)).contains("すでにある名前"))
    }
}
