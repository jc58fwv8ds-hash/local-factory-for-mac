import SwiftUI

/// The Settings screen: the screens without an entry of their own in the menu, then what is stopped and why. The same
/// guard section is in the ⌘, window.
struct SettingsView: View {
    @Bindable var store: WorkspaceStore

    var body: some View {
        FactoryScreen {
            FactoryHead(eyebrow: "Settings — Local Factory", title: "Settings", sub: "設定は、この Mac の中だけに保存されます")
            FactoryEntry(label: "Contents — 目次") {
                line(1, "モデル", "使うモデル、用途ごとの選択、補助の Mac", .models, HarnessAccessibilityID.sidebarModelManager)
                line(2, "声", "読み上げの声と、声の見本", .voices, HarnessAccessibilityID.sidebarVoices)
                line(3, "リモート", "iPhone との接続", .agent, HarnessAccessibilityID.sidebarRemote + ".settings")
                #if DEBUG
                line(4, "開発", "Local Factory 自身の記録（開発用のビルドだけ）", .developer, HarnessAccessibilityID.sidebarDeveloper)
                #endif
            }
            ContentGuardSection()
        }
    }

    private func line(_ number: Int, _ title: String, _ about: String, _ section: StudioSection, _ identifier: String) -> some View {
        Button { store.selectedSection = section } label: {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(String(format: "%02d", number)).font(.harness(size: 10)).tracking(2)
                    .foregroundStyle(FactoryDesign.muted).frame(width: 44, alignment: .leading)
                Text(title).font(.harness(size: 13)).foregroundStyle(FactoryDesign.rowText).frame(width: 120, alignment: .leading)
                Text(about).factoryCaption()
                Spacer(minLength: 0)
                Text("開く →").font(.harness(size: 11)).tracking(2.4).foregroundStyle(FactoryDesign.link)
            }
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowHover()
        .factoryLine(.bottom)
        .accessibilityIdentifier(identifier)
    }
}
