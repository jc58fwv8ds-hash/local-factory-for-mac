import HarnessCore
import SwiftUI

struct AppleAppLibraryView: View {
    @Bindable var store: WorkspaceStore
    @State private var session: AppleAppLibrarySession
    @State private var installRecords = DeviceInstallRecordStore.standard.load()

    init(store: WorkspaceStore) {
        self.store = store
        _session = State(
            initialValue: AppleAppLibrarySession(
                sources: store.appleAppSources,
                provider: store.appleAppLibraryProvider
            )
        )
    }

    var body: some View {
        HStack(spacing: 0) {
            library
            Rectangle().fill(FactoryDesign.hairline).frame(width: 1)
            AppleAppInstallPanel(
                session: session,
                onOpenXcode: openSelectedAppInXcode,
                onInstall: { session.installSelected() }
            )
            .frame(width: 338)
        }
        .onChange(of: session.reports.count) { _, _ in installRecords = DeviceInstallRecordStore.standard.load() }
        .task {
            session.updateSources(store.appleAppSources)
            if session.apps.isEmpty && !session.isBusy {
                session.refresh()
            }
        }
        .onDisappear { session.stop() }
    }

    private var library: some View {
        FactoryScreen {
            FactoryHead(eyebrow: "Apps — Library", title: "Apps", sub: Text(connections)) {
                Button("更新") {
                    session.updateSources(store.appleAppSources)
                    session.refresh()
                }
                .disabled(session.isBusy)
                .accessibilityIdentifier(HarnessAccessibilityID.appLibraryRefresh)
            }
            feedback
            expiringInstalls
            content
        }
        .accessibilityIdentifier(HarnessAccessibilityID.appLibrary)
    }

    private var connections: String {
        AppleAppPlatform.allCases.map { "\($0.displayName) \(session.devices(for: $0).isEmpty ? "未接続" : "接続済み")" }
            .joined(separator: " ／ ")
    }

    /// Apps on a device whose signature runs out (free account: weekly), each with one 入れ直す button.
    @ViewBuilder
    private var expiringInstalls: some View {
        let due = installRecords.filter { $0.expiryNote() != nil }.sorted { ($0.daysLeft() ?? 0) < ($1.daysLeft() ?? 0) }
        if !due.isEmpty {
            FactoryEntry(label: "Signature — 署名の期限") {
                ForEach(due) { record in
                    HStack(alignment: .firstTextBaseline, spacing: 18) {
                        Text(record.appName).font(.harness(size: 13)).foregroundStyle(FactoryDesign.rowText)
                        Text(record.expiryNote() ?? "").font(.harness(size: 11)).tracking(0.6)
                            .foregroundStyle(record.needsReinstall() ? FactoryDesign.failed : FactoryDesign.caption)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("入れ直す") {
                            if let problem = session.reinstall(record) { session.errorMessage = problem }
                        }
                        .disabled(session.isBusy)
                    }
                    .factoryLine(.bottom)
                }
            }
        }
    }

    @ViewBuilder
    private var feedback: some View {
        if let error = session.errorMessage {
            FactoryAttention(title: "うまくいきませんでした", lines: [error], isFailure: true).padding(.top, 24)
        } else if let status = session.statusMessage, !session.apps.isEmpty {
            Text(status).factoryCaption().padding(.top, 18)
        }
    }

    @ViewBuilder
    private var content: some View {
        if session.phase == .loading && session.apps.isEmpty {
            FactoryProgress(text: "アプリを探しています").padding(.vertical, 26)
        } else if store.appleAppSources.isEmpty {
            FactoryEntry(label: "Empty", isLast: true, spacing: 8) {
                Text("プロジェクトにXcodeのソースフォルダを接続すると、ここへ並びます。").factoryBody(dim: true)
                FactoryLinks { Button("プロジェクトを開く") { store.selectedSection = .projects } }
            }
        } else if session.apps.isEmpty {
            FactoryEntry(label: "Empty", isLast: true) {
                Text("入れられるアプリがありません。Xcodeで共有schemeを作ってから、更新してください。").factoryBody(dim: true)
            }
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190, maximum: 260), spacing: 18, alignment: .top)],
                      alignment: .leading, spacing: 26) {
                ForEach(session.apps) { app in
                    VStack(alignment: .leading, spacing: 4) {
                        AppleAppTile(
                            app: app,
                            isSelected: app.id == session.selectedAppID,
                            expiryNotes: installRecords.filter { $0.appKey == app.source.rootPath }.compactMap { record in
                                record.expiryNote().map { ($0, record.needsReinstall()) }
                            }
                        ) {
                            session.selectApp(app.id)
                        }
                        // Beside the tile, not inside it: a button inside a button is pressed along with the outer one.
                        Button("つないでいる端末に入れる") { session.installOnEveryDevice(app.id) }.disabled(session.isBusy)
                    }
                }
            }
            .padding(.vertical, 26)
        }
    }

    private func openSelectedAppInXcode() {
        guard let rootPath = session.selectedApp?.source.rootPath else { return }
        do {
            try store.xcodeProjectOpener.openXcodeProject(rootPath: rootPath)
        } catch {
            session.present(error: error)
        }
    }
}
