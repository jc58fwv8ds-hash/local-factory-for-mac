import AppKit
import Foundation
import HarnessCore
import HarnessWire
import SwiftUI
import Testing
@testable import HarnessApp

/// GUI 残り F1・I7 の実機確認: 画面キャプチャ・XCUITest が通らない検証環境でも、実物の View をオフスクリーンで
/// 描き出し、ピクセルで「表示が状態に連動して変わっているか」を見る（2026-12-24、監督指示）。
@MainActor
struct GUIParityRenderTests {
    private func render(_ view: some View, width: CGFloat, height: CGFloat) async throws -> NSBitmapImageRep {
        let hosting = NSHostingView(rootView: view.frame(width: width, height: height))
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(500))
        hosting.layoutSubtreeIfNeeded()
        let picture = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: picture)
        return picture
    }

    private func bytes(_ rep: NSBitmapImageRep) -> Data { rep.representation(using: .png, properties: [:]) ?? Data() }

    // MARK: - F1: Images のサイズ選択（ImageSize.choices から選んだものが画面に出る）

    /// `FactoryChoice` のラベルは選ばれている値の名前を出す（`FactoryControls.swift`）。選択が違えば、同じ場所に
    /// 違う文字が描かれて、ピクセルも違うはず。選択に関係なく同じ絵が出るなら、画面側の配線が外れている。
    @Test func imageSizeChoiceRendersTheSelectedSizeNotAFixedOne() async throws {
        struct Wrap: View {
            let selection: String
            var body: some View {
                FactoryChoice(label: "サイズ", options: ImageSize.choices.map { ($0, $0) }, selection: .constant(selection))
            }
        }
        let a = try await render(Wrap(selection: "1024x1024"), width: 220, height: 40)
        let b = try await render(Wrap(selection: "1536x1024"), width: 220, height: 40)
        #expect(bytes(a) != bytes(b), "サイズを変えても同じ絵が出ている（選択が描画に反映されていない）")
    }

    /// Images の生成バーに実際にサイズ選択が組み込まれている（`ImagesView.swift` の `options:` 節）ことを、
    /// 本物の `ImagesView` を描いて、サイズ違いで生成バーの絵が変わることで確かめる。
    @Test func imagesViewGenerationBarChangesWithStoredSize() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("gui-parity-images-\(UUID())")
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let repository = WorkspaceRepository(fileURL: base.appendingPathComponent("workspace.json"))
        let record = ProjectRecord(project: HarnessProject(id: UUID(), name: "絵", summary: "絵", targets: [.iPhone], stage: .design,
                                                            progress: 0, currentActivity: "", workItems: [], activity: []), kind: .chat)
        try repository.saveLibrary(ProjectLibrary(records: [record], selectedProjectID: record.id))

        func renderImages(size: String) async throws -> NSBitmapImageRep {
            UserDefaults.standard.set(size, forKey: ImageSize.settingKey)
            let store = WorkspaceStore(repository: repository)
            let works = WorksModel(linksFile: base.appendingPathComponent("work-links-\(size).json"))
            return try await render(ImagesView(store: store, works: works), width: 1180, height: 200)
        }
        defer { UserDefaults.standard.removeObject(forKey: ImageSize.settingKey) }

        let square = try await renderImages(size: "1024x1024")
        let tall = try await renderImages(size: "1024x1536")
        #expect(bytes(square) != bytes(tall), "保存したサイズを変えても Images の生成バーが同じ絵のまま")
    }

    // MARK: - I7: Agents の「前回のセッション」(1件だけ・再開) と履歴一覧(全件・もう一度頼む)

    /// `AgentsView.history`（`AgentsView.swift` 145〜169行目）は `works.agentFilter == .history` で
    /// 表示件数（1件 ⇔ 全件）とボタンの文言（再開 ⇔ もう一度頼む）の両方を切り替える。2件の過去セッションを
    /// 用意し、コンパクト表示(`.running`)と履歴一覧(`.history`)を描き比べて、件数が増える分だけ絵が変わる
    /// ことを確かめる（実際に送信ボタンを押すと本物のエージェントが走ってしまうため、クリックは行わない。
    /// 送信を起こす条件 `works.agentFilter != .history` はコードを読んで確認済み — RESULTS.md 参照）。
    @Test func agentHistoryShowsMoreThanTheCompactLastSession() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("gui-parity-agents-\(UUID())")
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let repository = WorkspaceRepository(fileURL: base.appendingPathComponent("workspace.json"))
        let record = ProjectRecord(project: HarnessProject(id: UUID(), name: "水やり", summary: "水やり", targets: [.iPhone], stage: .design,
                                                            progress: 0, currentActivity: "", workItems: [], activity: []), kind: .chat)
        try repository.saveLibrary(ProjectLibrary(records: [record], selectedProjectID: record.id))

        func renderAgents(filter: WorksModel.AgentFilter) async throws -> NSBitmapImageRep {
            let store = WorkspaceStore(repository: repository)
            let works = WorksModel(linksFile: base.appendingPathComponent("work-links.json"))
            works.agentFilter = filter
            let agent = AgentStore()
            agent.entries = [
                AgentEntry(kind: .request, text: "植物ごとにメモを書けるようにして。"),
                AgentEntry(kind: .outcome, text: "できました。"),
                AgentEntry(kind: .request, text: "いい感じに直して。"),
                AgentEntry(kind: .outcome, text: "できました。"),
            ]
            return try await render(AgentsView(store: store, agent: agent, works: works), width: 1180, height: 1400)
        }

        let compact = try await renderAgents(filter: .running)
        let history = try await renderAgents(filter: .history)

        func writtenRowCount(_ picture: NSBitmapImageRep, width: Int) -> Int {
            let scale = Double(picture.pixelsWide) / Double(width)
            return (0..<picture.pixelsHigh).count { y in
                stride(from: 0, to: width, by: 4).contains { x in
                    (picture.colorAt(x: Int(Double(x) * scale), y: y)?.brightnessComponent ?? 0) > 0.4
                }
            }
        }
        let compactRows = writtenRowCount(compact, width: 1180)
        let historyRows = writtenRowCount(history, width: 1180)
        // 「履歴を消す」リンクなど件数に関係ない差だけでは起こらない大きさの差を要求する(実測: 正しい実装で+49行、
        // 一覧が1件に固定された壊れ方では+23行だった)。
        #expect(historyRows - compactRows > 35,
                "履歴一覧(2件)がコンパクト表示(1件)より十分増えていない(差 \(historyRows - compactRows) 行。1件固定の壊れ方でも+23行は出る)")
    }

    // MARK: - Swap: 完成した work の操作欄に「顔を入れ替える」が出る(ファイルがある ready な work だけ)

    /// `WorkActions.swift`(2026-12-24、GUI 差異 C4/F4/H1): `.ready` でファイルがある work には「顔を入れ替える」が
    /// 出て、ファイルがない work には出ない。本物の `WorkActions` を描いて、絵が変わることで確かめる。
    @Test func workActionsOffersSwapOnlyWhenTheWorkHasAFile() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("gui-parity-swap-\(UUID())")
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let repository = WorkspaceRepository(fileURL: base.appendingPathComponent("workspace.json"))
        let projectID = UUID()
        let record = ProjectRecord(project: HarnessProject(id: projectID, name: "絵", summary: "絵", targets: [.iPhone], stage: .design,
                                                            progress: 0, currentActivity: "", workItems: [], activity: []), kind: .chat)
        try repository.saveLibrary(ProjectLibrary(records: [record], selectedProjectID: record.id))

        func renderActions(file: URL?) async throws -> NSBitmapImageRep {
            let store = WorkspaceStore(repository: repository)
            let works = WorksModel(linksFile: base.appendingPathComponent("work-links.json"))
            let work = Work(id: UUID(), projectID: projectID, file: file, isVideo: false, instruction: "猫の絵", madeAt: Date(), state: .ready)
            return try await render(WorkActions(store: store, works: works, work: work), width: 640, height: 60)
        }

        let withFile = try await renderActions(file: URL(fileURLWithPath: "/tmp/cat.png"))
        let withoutFile = try await renderActions(file: nil)
        #expect(bytes(withFile) != bytes(withoutFile), "ファイルの有無で操作欄の絵が変わっていない(Swap の表示条件が効いていない)")
    }

    // MARK: - 声を付ける: 動画・ファイルあり・voiceCommand ありの時だけ出る(GUI 差異 G1)

    /// `WorkActions.swift`(2026-12-24、GUI 差異 G1): 「声を付ける」は動画・ファイルあり・カタログに `voiceCommand`
    /// がある時だけ出る。静止画や、カタログに音声コマンドがない時は出ない。
    @Test func workActionsOffersVoiceOverOnlyForVideoWithAVoiceCommand() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("gui-parity-voice-\(UUID())")
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let repository = WorkspaceRepository(fileURL: base.appendingPathComponent("workspace.json"))
        let projectID = UUID()
        let record = ProjectRecord(project: HarnessProject(id: projectID, name: "動画", summary: "動画", targets: [.iPhone], stage: .design,
                                                            progress: 0, currentActivity: "", workItems: [], activity: []), kind: .chat)
        try repository.saveLibrary(ProjectLibrary(records: [record], selectedProjectID: record.id))

        func renderActions(isVideo: Bool, hasVoiceCommand: Bool) async throws -> NSBitmapImageRep {
            let store = WorkspaceStore(repository: repository)
            if hasVoiceCommand {
                var catalog = PurposeModelCatalog()
                catalog.voiceCommand = ["tool", "--video", "{video}", "--text", "{text}", "--output", "{output}"]
                store.purposeSettingsOverride = PurposeModelSettings(defaults: UserDefaults(suiteName: "gui-parity-voice-\(UUID())")!, catalog: catalog)
            }
            let works = WorksModel(linksFile: base.appendingPathComponent("work-links.json"))
            let work = Work(id: UUID(), projectID: projectID, file: URL(fileURLWithPath: "/tmp/clip.mp4"),
                            isVideo: isVideo, instruction: "海の動画", madeAt: Date(), state: .ready)
            return try await render(WorkActions(store: store, works: works, work: work), width: 640, height: 60)
        }

        let videoWithCommand = try await renderActions(isVideo: true, hasVoiceCommand: true)
        let videoWithoutCommand = try await renderActions(isVideo: true, hasVoiceCommand: false)
        let pictureWithCommand = try await renderActions(isVideo: false, hasVoiceCommand: true)
        #expect(bytes(videoWithCommand) != bytes(videoWithoutCommand), "voiceCommand の有無で絵が変わっていない(声を付けるの表示条件が効いていない)")
        #expect(bytes(videoWithCommand) != bytes(pictureWithCommand), "動画かどうかで絵が変わっていない(声を付けるが静止画にも出ている)")
    }
}
