import HarnessCore
import SwiftUI

extension StudioView {
    /// Mock v2 project head (Screen 01): eyebrow, large light title, one sub line
    /// (stage / model / iPhone, CHAT·CODE and PREVIEW at the right end), 4-cell loop.
    /// The old top-bar chips (stage, plan %, preview) live here or in the plan entry
    /// in the thread; the status strip under the loop is gone — state reads from the
    /// eyebrow and the loop's current cell.
    var projectHead: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Button { isSidebarVisible.toggle() } label: { Image(systemName: "sidebar.left") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(FactoryDesign.muted)
                    .help(isSidebarVisible ? "サイドバーを閉じる" : "サイドバーを開く")
                Text(eyebrow)
                    .font(.harness(size: 11, weight: .light)).tracking(3.2)
                    .foregroundStyle(FactoryDesign.muted)
                Spacer()
                headUtilities
            }
            Text(store.project.name)
                .font(.harness(size: 33, weight: .light)).tracking(1.5)
                .foregroundStyle(Color(white: 0.95)).lineLimit(1)
                .padding(.top, 10)
            HStack(alignment: .center, spacing: 18) {
                subLine
                Spacer(minLength: 12)
                modeSwitch
                Button { isShowingPreview.toggle() } label: {
                    Text("PREVIEW")
                        .font(.harness(size: 11, weight: .light)).tracking(2.4)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 16).padding(.vertical, 7)
                        .overlay(Rectangle().stroke(Color(white: 0.48)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverGrainShake()
                .popover(isPresented: $isShowingPreview, arrowEdge: .bottom) {
                    ScrollView { ProductPreview().padding(16) }.popupSurface(width: 460, maxHeight: 420)
                }
                Button { isInspectorVisible.toggle() } label: { Image(systemName: "sidebar.right") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(isInspectorVisible ? Color.white : FactoryDesign.muted)
                    .help(isInspectorVisible ? "詳細パネルを閉じる" : "詳細パネルを開く")
            }
            .padding(.top, 9)
            HStack(spacing: 0) {
                loopCell("01", "指示", state: 0)
                loopCell("02", "制作", state: 1)
                loopCell("03", "検証", state: 2)
                loopCell("04", "完成", state: 3)
            }
            .overlay(alignment: .top) { Rectangle().fill(FactoryDesign.hairline).frame(height: 1) }
            .overlay(alignment: .bottom) { Rectangle().fill(FactoryDesign.hairline).frame(height: 1) }
            .padding(.top, 28)
        }
        .padding(.horizontal, 30)
        .padding(.top, 26)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black)
    }

    private var eyebrow: String {
        let index = (store.modeRecords.firstIndex { $0.id == store.library.selectedProjectID } ?? 0) + 1
        let state: String = switch productionState.phase {
        case .working: "IN PRODUCTION"
        case .waitingForDecision(let count): "WAITING — \(count)"
        case .idle: stageEnglish
        }
        return String(format: "PROJECT %02d — %@", index, state)
    }

    private var stageEnglish: String {
        switch store.project.stage {
        case .concept: "CONCEPT"
        case .design: "DESIGN"
        case .build: "IN PRODUCTION"
        case .test: "VALIDATION"
        case .finish: "FINISHING"
        case .release: "RELEASED"
        }
    }

    private var subLine: some View {
        let model = (store.effectiveModel?.displayName ?? store.project.selectedModel?.displayName)?
            .components(separatedBy: "(").first
        let remote = AgentRemoteLink.shared
        return HStack(spacing: 0) {
            Text(store.project.stage.rawValue)
            if let model { Text(" ／ \(model)") }
            Text(" ／ iPhone ")
            Text(remote.connectedCount > 0 ? "接続済み" : "未接続")
                .foregroundStyle(remote.connectedCount > 0 ? FactoryDesign.live : FactoryDesign.muted)
        }
        .font(.harness(size: 12.5, weight: .light))
        .foregroundStyle(FactoryDesign.dim)
        .lineLimit(1)
    }

    private var modeSwitch: some View {
        HStack(spacing: 18) {
            ForEach(WorkspaceMode.allCases) { mode in
                Button(mode == .chat ? "CHAT" : "CODE") { store.switchMode(mode) }
                    .buttonStyle(.plain)
                    .font(.harness(size: 11, weight: .light)).tracking(2.4)
                    .foregroundStyle(store.workspaceMode == mode ? Color.white : FactoryDesign.muted)
                    .hoverGrainShake()
            }
        }
    }

    /// Rarely-used project controls, icon-only at the eyebrow's right end:
    /// targets, conventions, schedules, computer operator. Nothing here is a chip.
    @ViewBuilder private var headUtilities: some View {
        HStack(spacing: 14) {
            ForEach(store.project.targets) { target in
                Image(systemName: symbol(for: target))
                    .foregroundStyle(FactoryDesign.muted)
                    .help(target.rawValue)
            }
            if let conventions = store.project.conventions, !conventions.isEmpty {
                Button { isShowingConventions.toggle() } label: {
                    Label("\(conventions.count)", systemImage: "list.bullet.rectangle")
                        .font(.harness(size: 11, weight: .light))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(FactoryDesign.muted)
                .help("このプロジェクトの約束ごと")
                .popover(isPresented: $isShowingConventions, arrowEdge: .bottom) { conventionList }
            }
            if !store.scheduledInstructions.isEmpty {
                Button { isShowingSchedules.toggle() } label: {
                    Label("\(store.scheduledInstructions.count)", systemImage: "clock")
                        .font(.harness(size: 11, weight: .light))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(FactoryDesign.muted)
                .help("予約した指示")
                .popover(isPresented: $isShowingSchedules, arrowEdge: .bottom) { scheduleList }
            }
            Button { store.openComputerOperator() } label: { Image(systemName: "desktopcomputer.and.macbook") }
                .buttonStyle(.borderless)
                .foregroundStyle(FactoryDesign.muted)
                .help("Computer")
                .accessibilityIdentifier(HarnessAccessibilityID.computerOperatorOpen)
        }
    }

    /// Which loop cell is current: working → 制作, waiting → 検証, otherwise the stage.
    private var loopCurrent: Int {
        switch productionState.phase {
        case .working: 1
        case .waitingForDecision: 2
        case .idle:
            if store.project.progress >= 1 { 3 }
            else {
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
        let current = loopCurrent
        let total = productionState.totalItems
        let cycle = min(total, productionState.completedItems + (productionState.phase == .working ? 1 : 0))
        let numberLine = state == 1 && total > 0 ? "\(number) — Cycle \(cycle) / \(total)" : number
        return VStack(alignment: .leading, spacing: 6) {
            Text(numberLine)
                .font(.harness(size: 11, weight: .light)).tracking(3)
                .foregroundStyle(state == current ? FactoryDesign.live : FactoryDesign.muted)
            Text(title)
                .font(.harness(size: 13, weight: .light)).tracking(1.8)
                .foregroundStyle(state == current ? Color.white
                                 : state < current ? Color(white: 0.44) : Color(white: 0.71))
        }
        .padding(.horizontal, 14).padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) {
            if state > 0 { Rectangle().fill(FactoryDesign.faint).frame(width: 1) }
        }
    }

}
