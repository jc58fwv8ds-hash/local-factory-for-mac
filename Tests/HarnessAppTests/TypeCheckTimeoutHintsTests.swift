import Foundation
import Testing
@testable import HarnessCore

struct TypeCheckTimeoutHintsTests {
    @Test func namesTheModifierAndMemberThatDoNotExist() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("tct-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try """
        final class TranslationController {
            var lastTranslation: String = ""
            var history: [String] = []
        }
        """.write(to: root.appendingPathComponent("TranslationController.swift"), atomically: true, encoding: .utf8)
        let screen = """
        struct TranslationScreen: View {
            var controller: TranslationController
            var body: some View {
                ScrollView {
                    ForEach(controller.translations, id: \\.id) { t in
                        Text(t.text).font(.title)
                    }
                }
                .scrollToID(nil, anchor: .bottom)
            }
        }
        """
        try screen.write(to: root.appendingPathComponent("TranslationScreen.swift"), atomically: true, encoding: .utf8)
        let hint = try #require(TypeCheckTimeoutHints.hint(
            messages: ["the compiler is unable to type-check this expression in reasonable time"],
            lines: screen.components(separatedBy: "\n"), errorLines: [4], projectRoot: root,
            sdkDeclares: { ["font", "title"].contains($0) }))
        #expect(hint.contains(".scrollToID(…)"))
        #expect(hint.contains("controller.translations: TranslationController に translations はありません"))
        #expect(hint.contains("history"))
        #expect(hint.contains("proxy.scrollTo"))
        #expect(!hint.contains(".font("))
    }

    // 2026-12-23: `DSCornerRadius.card`, where the project has sm, md, lg and pill — the capitalized-type branch.
    @Test func namesATypeMemberThatDoesNotExist() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("tct-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try """
        enum DSCornerRadius {
            static let sm: CGFloat = 4
            static let md: CGFloat = 8
            static let lg: CGFloat = 16
            static let pill: CGFloat = 999
        }
        """.write(to: root.appendingPathComponent("DSCornerRadius.swift"), atomically: true, encoding: .utf8)
        let screen = """
        struct Card: View {
            var body: some View {
                Text("x").cornerRadius(DSCornerRadius.card)
            }
        }
        """
        try screen.write(to: root.appendingPathComponent("Card.swift"), atomically: true, encoding: .utf8)
        let hint = try #require(TypeCheckTimeoutHints.hint(
            messages: ["failed to produce diagnostic for expression"],
            lines: screen.components(separatedBy: "\n"), errorLines: [3], projectRoot: root, sdkDeclares: { _ in false }))
        #expect(hint.contains("DSCornerRadius.card: DSCornerRadius に card はありません"))
        #expect(hint.contains("sm, md, lg, pill"))
    }

    @Test func givesGenericAdviceWhenNoRealNameIsFound() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("tct-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let screen = """
        struct Plain: View {
            var body: some View {
                Text("x").font(.title)
            }
        }
        """
        try screen.write(to: root.appendingPathComponent("Plain.swift"), atomically: true, encoding: .utf8)
        let hint = try #require(TypeCheckTimeoutHints.hint(
            messages: ["unable to type-check this expression in reasonable time"],
            lines: screen.components(separatedBy: "\n"), errorLines: [3], projectRoot: root, sdkDeclares: { _ in true }))
        #expect(hint.contains("長い式の中の名前が実在するかを確かめ"))
    }

    @Test func silentForOtherErrors() {
        #expect(TypeCheckTimeoutHints.hint(messages: ["cannot find 'x' in scope"], lines: [], errorLines: [],
                                           projectRoot: URL(fileURLWithPath: "/")) == nil)
    }
}
