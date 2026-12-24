import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// 2026-12-23: 「植物を一覧から削除できるようにして。削除の前に確認を出して。」 was reported as done. On the iPhone the row went away
/// unasked, nothing was deleted, and it was back at the next start. Every form here was built and pressed in the simulator.
@Suite struct LostConfirmationCheckTests {
    private static let swipe = """
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) {
                    isDeleting = true
                } label: {
                    Label("削除", systemImage: "trash")
                }
                .tint(.red)
            }
    """
    private static let dialog = """
            .confirmationDialog(
                "「\\(plant.title)」を削除しますか？",
                isPresented: $isDeleting,
                titleVisibility: .visible
            ) {
                Button("取消", role: .cancel) {}
                Button("削除", role: .destructive) { onDelete(plant) }
            }
    """

    private func row(_ modifiers: String...) -> String {
        """
        struct PlantRowView: View {
            let plant: Plant
            let onDelete: (Plant) -> Void
            @State private var isDeleting = false
            var body: some View {
                HStack { Text(plant.title) }
                    .padding()
        \(modifiers.joined(separator: "\n"))
            }
        }
        """
    }

    /// The list, with what stands on the row, on the ForEach and on the List.
    private func list(row: String = "", each: String = "", list: String = "") -> String {
        """
        struct ContentView: View {
            @State private var asked: Plant?
            var body: some View {
                List {
                    ForEach(plants) { plant in
                        PlantRowView(plant: plant)
                        \(row)
                    }
                    \(each)
                }
                \(list)
            }
        }
        """
    }

    private func found(_ text: String) -> [LostConfirmationCheck.Finding] { LostConfirmationCheck.findings(in: [("Row.swift", text)]) }

    @Test func theRowOfThePlantAppIsFound() throws {
        let odd = "        .task(id: isDeleting) {\n            guard isDeleting else { return }\n        }"
        let lost = try #require(found(row(Self.swipe, odd, Self.dialog)).first)
        #expect(lost == .init(path: "Row.swift", line: 8, isInside: false))
        #expect(lost.message.contains("`role: .destructive` を外し") && lost.message.contains("`.tint(.red)`"))
        #expect(found(row(Self.dialog, Self.swipe)).count == 1)
    }

    /// Spelled out, not just the inferred short form (2026-12-25 mutation audit: dropping the `(ButtonRole)?` group from
    /// `destructiveButtons`'s pattern passed every test in the suite, since none of them wrote the role out in full).
    @Test func theRoleWrittenOutInFullIsFoundTheSameWay() throws {
        let swipe = Self.swipe.replacingOccurrences(of: "role: .destructive", with: "role: ButtonRole.destructive")
        let lost = try #require(found(row(swipe, Self.dialog)).first)
        #expect(lost == .init(path: "Row.swift", line: 8, isInside: false))
    }

    @Test func anAlertIsLostTheSameWay() {
        let alert = ".alert(\"削除しますか？\", isPresented: $isDeleting) { Button(\"削除\", role: .destructive) { onDelete(plant) } }"
        #expect(found(row(Self.swipe, alert)).count == 1)
    }

    @Test func aRowAskedByTheListsOwnStateIsFound() {
        let row = """
        .swipeActions { Button("削除", role: .destructive) { asked = plant } }
        .confirmationDialog("削除しますか？", isPresented: Binding(get: { asked == plant }, set: { if !$0 { asked = nil } })) {
            Button("削除", role: .destructive) { modelContext.delete(plant) }
        }
        """
        #expect(found(list(row: row)).map(\.line) == [7])
    }

    /// Whatever the button's role is: there it is never shown.
    @Test(arguments: ["Button(role: .destructive)", "Button"])
    func aQuestionInsideTheSwipeIsFound(button: String) {
        let swipe = ".swipeActions {\n\(button) { isDeleting = true } label: { Text(\"削除\") }\n\(Self.dialog)\n}"
        #expect(found(row(swipe)).map(\.isInside) == [true])
        #expect(found(row(swipe)).first?.message.contains("外へ出し") == true)
    }

    /// The forms that ask on the iPhone, and what is no question about deleting.
    @Test func whatIsAskedIsLeftAlone() {
        let plain = Self.swipe.replacingOccurrences(of: "Button(role: .destructive)", with: "Button")
        #expect(found(row(plain, Self.dialog)).isEmpty)
        let onList = ".confirmationDialog(\"削除しますか？\", isPresented: isAsking) { Button(\"削除\", role: .destructive) { delete(asked) } }"
        #expect(found(list(row: ".swipeActions { Button(role: .destructive) { asked = plant } }", list: onList)).isEmpty)
        #expect(found(list(each: ".onDelete { offsets in asked = plants[offsets.first!] }", list: onList)).isEmpty)
        let failure = ".alert(\"保存できませんでした\", isPresented: $hasFailed) { Button(\"OK\") {} }"
        #expect(found(row(".swipeActions { Button(role: .destructive) { onDelete(plant) } }", failure)).isEmpty)
        #expect(found(row("// " + Self.dialog.replacingOccurrences(of: "\n", with: " "), Self.swipe)).isEmpty)
        #expect(found(row(Self.dialog)).isEmpty)
    }

    /// Two buttons: only the one that takes the row away loses its question.
    @Test func theOtherSwipeButtonMayAsk() {
        let two = ".swipeActions { Button(role: .destructive) { onDelete(plant) }; Button(\"保管\") { isDeleting = true } }"
        #expect(found(row(two, Self.dialog)).isEmpty)
    }

    @Test @MainActor func theRunRepairsItAndNamesItWhenItStays() throws {
        for (setting, expected) in [("IPHONEOS_DEPLOYMENT_TARGET = 18.0;", "Row.swift"), ("MACOSX_DEPLOYMENT_TARGET = 15.0;", nil)] {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("lost-confirmation-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: root) }
            try FileManager.default.createDirectory(at: root.appendingPathComponent("App.xcodeproj"), withIntermediateDirectories: true)
            try setting.write(to: root.appendingPathComponent("App.xcodeproj/project.pbxproj"), atomically: true, encoding: .utf8)
            try row(Self.swipe, Self.dialog).write(to: root.appendingPathComponent("Row.swift"), atomically: true, encoding: .utf8)
            let autopilot = FileChangeAutopilot()
            autopilot.rootPath = root.path
            let next = autopilot.nextStaticRepair(root: root, savedFiles: [])
            #expect(next?.relativePath == expected)
            autopilot.repairedStaticChecks.formUnion(next?.diagnostics.map(FileChangeAutopilot.key) ?? [])
            let report = ProjectValidationReport(startedAt: .now, finishedAt: .now, checks: [])
            #expect(autopilot.verdict(fixedLeftover: false, report: report).unusable.count == (expected == nil ? 0 : 1))
        }
    }
}
