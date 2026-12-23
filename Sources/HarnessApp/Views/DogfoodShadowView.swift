import AppKit
import Foundation
import HarnessExecution
import SwiftUI

/// Developer-only D0 entry point. It reads paths and saves a plan, never edits source.
struct DogfoodShadowView: View {
    let sourcePath: String?
    @State private var rootPath = ""
    @State private var selectedFolder: URL?
    @State private var objective = ""
    @State private var result: DogfoodShadowResult?
    @State private var resultPath: String?
    @State private var errorMessage: String?
    @State private var isPlanning = false
    @State private var progressPath = ""
    @State private var explorationMilliseconds: Int?

    var body: some View {
        FactoryScreen {
            FactoryHead(eyebrow: "Developer — Shadow", title: "開発", sub: Text("作業案を作るだけで、ファイルの編集やAIの実行はしません")) {
                Button("フォルダを選ぶ", action: chooseFolder)
            }
            FactoryGenerationBar(prompt: "何を直したいですか？", text: $objective, button: "作業案を作る →",
                                 isEnabled: !isPlanning && selectedFolder != nil, submit: createPlan) { EmptyView() }
            Text(rootPath.isEmpty ? "Candidateのソースフォルダを選んでください" : rootPath)
                .factoryCaption().textSelection(.enabled).padding(.top, 11)
            if isPlanning { FactoryProgress(text: "候補ファイルを調べています　\(progressPath)").padding(.top, 20) }
            if let errorMessage {
                FactoryAttention(title: "作業案を作れませんでした", lines: [errorMessage], isFailure: true).padding(.top, 20)
            }
            if let result { plan(result) }
        }
        .onAppear { if rootPath.isEmpty { rootPath = sourcePath ?? "" } }
    }

    @ViewBuilder private func plan(_ result: DogfoodShadowResult) -> some View {
        FactoryEntry(label: "Plan — 保存した作業案", note: explorationMilliseconds.map { "候補の調査 \($0) ms" }, spacing: 10) {
            Text("担当候補：\(result.route.route.rawValue) ／ \(result.route.reason)").factoryBody()
            if !result.risks.isEmpty { FactoryAttention(title: "気をつけること", lines: result.risks) }
            if let resultPath { Text("記録：\(resultPath)").factoryCaption().textSelection(.enabled) }
        }
        files("Files — 候補ファイル", result.selectedFiles)
        files("Checks — 確認候補", result.selectedTests)
    }

    private func files(_ label: String, _ paths: [String]) -> some View {
        FactoryEntry(label: label) {
            ForEach(Array(paths.enumerated()), id: \.offset) { index, path in
                FactoryIndexLine(number: String(format: "%02d", index + 1), title: path)
            }
            .textSelection(.enabled)
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "このフォルダを使う"
        if let sourcePath { panel.directoryURL = URL(fileURLWithPath: sourcePath) }
        if panel.runModal() == .OK, let url = panel.url {
            selectedFolder = url
            rootPath = url.path
        }
    }

    private func createPlan() {
        isPlanning = true
        progressPath = ""
        guard let selectedFolder else { return }
        let source = selectedFolder.path
        let request = objective
        Task {
            let outcome = await Task.detached(priority: .userInitiated) { () -> PlanOutcome in
                do {
                    let accessed = selectedFolder.startAccessingSecurityScopedResource()
                    defer { if accessed { selectedFolder.stopAccessingSecurityScopedResource() } }
                    return .saved(try await DogfoodShadowWorkspace().createPlan(
                        rootPath: source, objective: request,
                        onProgress: { path in Task { @MainActor in progressPath = path } }))
                } catch {
                    return .failed(error.localizedDescription)
                }
            }.value
            switch outcome {
            case let .saved(saved):
                result = saved.result
                resultPath = saved.path
                explorationMilliseconds = saved.explorationMilliseconds
                errorMessage = nil
            case let .failed(message):
                errorMessage = message
            }
            isPlanning = false
        }
    }
}

private enum PlanOutcome: Sendable {
    case saved(DogfoodShadowWorkspace.SavedPlan)
    case failed(String)
}
