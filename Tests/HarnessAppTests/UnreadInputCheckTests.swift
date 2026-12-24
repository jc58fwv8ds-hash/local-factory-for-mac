import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-24: 「植物ごとにメモを書けるようにして」 ended with 「できました」 and a memo field whose content nothing used.
@Suite struct UnreadInputCheckTests {
    private func sheet(_ field: String = "TextField(\"メモ\", text: $note)", use: String = "store.add(name: name, interval: Int(interval))",
                       more: String = "") -> String {
        """
        struct AddPlantSheet: View {
            @State private var name = ""
            @State private var interval: Double = 7
            @State private var note: String = ""
            var body: some View {
                Form {
                    TextField("植物の名前", text: $name)
                    Slider(value: $interval, in: 1...30)
                    \(field)
                    Button("追加") { \(use) }
                }\(more)
            }
        }
        """
    }
    private func found(_ text: String) -> [String] { UnreadInputCheck.findings(in: "Sheet.swift", text).map(\.name) }

    @Test func aFieldWhoseContentIsNotUsedIsFound() {
        let findings = UnreadInputCheck.findings(in: "Sheet.swift", sheet())
        #expect(findings == [.init(path: "Sheet.swift", line: 9, name: "note")])
        #expect(findings[0].message.contains("入力欄の `note`"))
    }

    /// A new value, a label or a member of the same name, and a remark do not use it.
    @Test(arguments: ["store.add(name: name, interval: Int(interval)); note = \"\"", "plant.note = name; save(Int(interval))", "save(plant.note, name, Int(interval))",
                      "store.add(name: name, note: name, interval: Int(interval))", "store.add(name: name, interval: Int(interval)) // note"])
    func whatOnlyLooksLikeUseDoesNotCount(use: String) {
        #expect(found(sheet(use: use)) == (use.contains("//") ? [] : ["note"]))
    }

    @Test(arguments: ["TextEditor(text: $note)", "Toggle(\"室内\", isOn: $note)", "Picker(\"場所\", selection: $note) { Text(\"窓\").tag(1) }",
                      "Section { TextField(\"メモ\", text: $note, axis: .vertical).lineLimit(3) }"])
    func otherFieldsAreLookedAtToo(field: String) { #expect(found(sheet(field)) == ["note"]) }

    @Test(arguments: ["store.add(name: name, interval: Int(interval), note: note)", "plant.note = note; save(name, interval)",
                      "save(name, interval, self.note)", "save(name, interval, \"メモ: \\(note)\")", "if !note.isEmpty { save(name, interval) }",
                      "if note == \"\" { return }\nsave(name, interval)"])
    func contentThatIsUsedIsLeftAlone(use: String) { #expect(found(sheet(use: use)).isEmpty) }

    /// Handed on as a binding, watched, or no field at all: somebody else may read it.
    @Test func aBindingGivenToSomethingElseIsLeftAlone() {
        #expect(found(sheet("NoteField(text: $note)")).isEmpty)
        #expect(found(sheet(more: "\n        .onChange(of: note) { save() }")).isEmpty)
        #expect(found(sheet(more: "\n        .sheet(isPresented: $note) { Help() }")).isEmpty)
        #expect(found(sheet("Text(\"\")")).isEmpty)
    }

    /// Only what the run wrote, and not what was so before it.
    @Test func whatWasThereBeforeIsLeftAlone() throws {
        let folder = try CodeFolder(["Sheet.swift": sheet()])
        #expect(UnreadInputCheck.diagnostics(rootURL: folder.root, savedFiles: ["Sheet.swift"]) { _ in "" }.map(\.line) == [9])
        #expect(UnreadInputCheck.diagnostics(rootURL: folder.root, savedFiles: ["Sheet.swift"]) { _ in sheet() }.isEmpty)
        #expect(UnreadInputCheck.diagnostics(rootURL: folder.root, savedFiles: ["Other.swift"]) { _ in "" }.isEmpty)
    }
}
