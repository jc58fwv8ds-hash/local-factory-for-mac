import HarnessCore
import SwiftUI

extension StudioView {
    /// Mock Screen 01: label, title, one line (what it is, the model, the iPhone; CHAT CODE and PREVIEW at its right
    /// end), and the four steps of the loop.
    var projectHead: some View {
        VStack(alignment: .leading, spacing: 0) {
            FactoryHead(eyebrow: eyebrow, title: store.project.name, sub: subLine) {
                modeSwitch
                Button("PREVIEW") { isShowingPreview = true }
                    .buttonStyle(.factoryBox)
                    .help("Simulator の画面を開く")
            }
            .overlay(alignment: .topTrailing) { headLinks.offset(y: -6) }
            HStack(alignment: .top, spacing: 0) {
                loopCell("01", "指示", state: 0)
                loopCell("02", "制作", state: 1)
                loopCell("03", "検証", state: 2)
                loopCell("04", "完成", state: 3)
            }
            .fixedSize(horizontal: false, vertical: true)
            .factoryLine(.top, FactoryDesign.glassLineStrong)
            .factoryLine(.bottom, FactoryDesign.glassLineStrong)
            .padding(.top, 28).padding(.bottom, 6)
        }
    }

    /// The same head for a chat, without the loop: a conversation has no production steps.
    var chatHead: some View {
        FactoryHead(eyebrow: chatEyebrow, title: store.project.name, sub: Text(chatSub)) { modeSwitch }
            .padding(.bottom, 22)
            .factoryLine(.bottom, FactoryDesign.glassLineStrong)
    }

    private var projectNumber: Int {
        (store.modeRecords.firstIndex { $0.id == store.library.selectedProjectID } ?? 0) + 1
    }

    private var eyebrow: String {
        let state: String = switch productionState.phase {
        case .working: "In Production"
        case .waitingForDecision(let count): "Waiting — \(count)"
        case .idle: stageEnglish
        }
        return String(format: "Project %02d — %@", projectNumber, state)
    }

    private var stageEnglish: String {
        switch store.project.stage {
        case .concept: "Concept"
        case .design: "Design"
        case .build: "In Production"
        case .test: "Validation"
        case .finish: "Finishing"
        case .release: "Released"
        }
    }

    private var modelName: String? {
        (store.effectiveModel?.displayName ?? store.project.selectedModel?.displayName)?
            .components(separatedBy: "(").first?.trimmingCharacters(in: .whitespaces)
    }

    private var subLine: Text {
        let summary = store.project.summary.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let subject = summary.isEmpty ? store.project.stage.rawValue : summary.count > 24 ? summary.prefix(23) + "…" : summary
        let isConnected = AgentRemoteLink.shared.connectedCount > 0
        let phone = Text(isConnected ? "接続済み" : "未接続").foregroundStyle(isConnected ? FactoryDesign.live : FactoryDesign.muted)
        return Text("\([subject, modelName].compactMap { $0 }.joined(separator: " ／ ")) ／ iPhone \(phone)")
    }

    private var chatEyebrow: String {
        String(format: "%@ %02d", store.composerPurpose == .image ? "Images" : store.composerPurpose == .video ? "Film" : "Chat", projectNumber)
    }

    private var chatSub: String {
        switch store.composerPurpose {
        case .image: "画像の生成と加工"
        case .video: "動画の生成と仕上げ"
        default: ["会話", modelName].compactMap { $0 }.joined(separator: " ／ ")
        }
    }

    var modeSwitch: some View {
        HStack(spacing: 10) {
            ForEach(WorkspaceMode.allCases) { mode in
                Button(mode == .chat ? "CHAT" : "CODE") { store.switchMode(mode) }
                    .buttonStyle(.factoryLink(store.workspaceMode == mode ? .white : FactoryDesign.dim))
                    .accessibilityAddTraits(store.workspaceMode == mode ? .isSelected : [])
            }
        }
    }

    /// Conventions and scheduled instructions: words at the right of the label, only when there are any.
    private var headLinks: some View {
        HStack(spacing: 14) {
            if let conventions = store.project.conventions, !conventions.isEmpty {
                Button("約束ごと \(conventions.count)") { isShowingConventions.toggle() }
                    .buttonStyle(.factoryLink(FactoryDesign.dim)).help("このプロジェクトの約束ごと")
                    .popover(isPresented: $isShowingConventions, arrowEdge: .bottom) { conventionList }
            }
            if !store.scheduledInstructions.isEmpty {
                Button("予約 \(store.scheduledInstructions.count)") { isShowingSchedules.toggle() }
                    .buttonStyle(.factoryLink(FactoryDesign.dim)).help("予約した指示")
                    .popover(isPresented: $isShowingSchedules, arrowEdge: .bottom) { scheduleList }
            }
        }
    }

    /// Which loop cell is current: working → 制作, waiting → 検証, otherwise the stage.
    private var loopCurrent: Int {
        switch productionState.phase {
        case .working: 1
        case .waitingForDecision: 2
        case .idle:
            if store.project.progress >= 1 { 3 } else {
                switch store.project.stage {
                case .concept, .design: 0
                case .build: 1
                case .test: 2
                case .finish, .release: 3
                }
            }
        }
    }

    private func loopCell(_ number: String, _ title: String, state: Int) -> some View {
        let isNow = state == loopCurrent
        let total = productionState.totalItems
        let cycle = min(total, productionState.completedItems + (productionState.phase == .working ? 1 : 0))
        return VStack(alignment: .leading, spacing: 18) {
            ViewThatFits(in: .horizontal) {
                if state == 1 && total > 0 {
                    Text("\(number) — Cycle \(cycle) / \(total)")
                    Text("\(number) — \(cycle) / \(total)")
                }
                Text(number)
            }
            .font(.harness(size: 11)).tracking(3.3).lineLimit(1)
            .foregroundStyle(isNow ? FactoryDesign.live : FactoryDesign.dim).liveGlow(isNow)
            Text(title)
                .font(.harness(size: 13)).tracking(1.8)
                .foregroundStyle(isNow ? Color.white : state < loopCurrent ? FactoryDesign.muted : FactoryDesign.loopText)
                .padding(.leading, 14).padding(.vertical, 13)
                .overlay(alignment: .leading) { Rectangle().fill(FactoryDesign.glassLine).frame(width: 1) }
        }
        .padding(.leading, state == 0 ? 0 : 14).padding(.trailing, 14)
        .padding(.top, 26).padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) {
            if state > 0 { Rectangle().fill(FactoryDesign.glassLine).frame(width: 1) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isNow ? .isSelected : [])
    }
}
