import AppKit
import Foundation
import HarnessCore
import SwiftUI
import Testing
@testable import HarnessApp

/// A chat with a long answer opened blank: nothing between the head and the line below the answer (2026-12-24, on the real screen,
/// after an answer of 69 lines).
@MainActor
struct ConversationHeightTests {
    @Test func theEndOfALongAnswerIsSeen() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("conversation-height-\(UUID())")
        defer { try? FileManager.default.removeItem(at: base) }
        var record = ProjectRecord(project: HarnessProject(id: UUID(), name: "チャット", summary: "チャット", targets: [.iPhone], stage: .design, progress: 0,
                                                           currentActivity: "", workItems: [], activity: []), kind: .chat)
        let answer = (1...40).map { "\($0). 一覧の行に、植物の名前とメモの1行目を並べて表示します。\n\n```swift\nText(plant.name)\n    .lineLimit(1)\n```\n" }.joined(separator: "\n")
        record.project.conversation = [ConversationMessage(role: .user, content: "植物ごとにメモを書けるようにして。", origin: .user),
                                       ConversationMessage(role: .assistant, content: answer, origin: .localModel)]
        let repository = WorkspaceRepository(fileURL: base.appendingPathComponent("workspace.json"))
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        try repository.saveLibrary(ProjectLibrary(records: [record], selectedProjectID: record.id))
        let store = WorkspaceStore(repository: repository)
        store.workspaceMode = .chat

        let size = NSRect(x: 0, y: 0, width: 1180, height: 960)
        let hosting = NSHostingView(rootView: StudioView(store: store).frame(width: size.width, height: size.height).background(Color.black))
        hosting.frame = size
        let window = NSWindow(contentRect: size, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(800))
        hosting.layoutSubtreeIfNeeded()
        let picture = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: picture)
        if let out = ProcessInfo.processInfo.environment["HARNESS_HEIGHT_OUT"] { try picture.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out)) }

        // Rows of the picture in which something is written, between the head and the composer.
        let scale = Double(picture.pixelsHigh) / size.height
        let written = (200..<700).filter { y in
            stride(from: 32, to: 400, by: 1).contains { (picture.colorAt(x: Int(Double($0) * scale), y: Int(Double(y) * scale))?.brightnessComponent ?? 0) > 0.4 }
        }
        #expect(written.count > 100, "only \(written.count) of 500 rows have something written on them")
    }

    /// What the box is made for and what is drawn in it come from the same layout.
    @Test(arguments: ["Plant.swift", "水やり", "水やり\n\n水やり abc", String(repeating: "Text(plant.name)\n\n植物の名前を表示します。\n", count: 40)])
    func theBoxFitsWhatIsDrawn(text: String) throws {
        let hosting = NSHostingView(rootView: ExplainedResponseText(text: text, model: nil, service: NoExplanations()).frame(width: 640))
        hosting.frame = NSRect(origin: .zero, size: hosting.fittingSize)
        hosting.layoutSubtreeIfNeeded()
        func find(_ view: NSView) -> ResponseTextView? { view as? ResponseTextView ?? view.subviews.lazy.compactMap(find).first }
        let view = try #require(find(hosting))
        #expect(view.textLayoutManager == nil)
        view.layoutManager!.ensureLayout(for: view.textContainer!)
        let used = view.layoutManager!.usedRect(for: view.textContainer!).height
        #expect(used <= view.frame.height && view.frame.height - used <= 4)
    }

    private struct NoExplanations: TermExplanationProviding {
        func explanation(for term: ResponseTerm, model: ModelSelection) async throws -> String { "" }
    }
}
