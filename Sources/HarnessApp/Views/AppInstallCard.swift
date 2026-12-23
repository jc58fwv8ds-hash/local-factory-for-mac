import AppKit
import SwiftUI

/// The entry under 「◯◯をインストールして」 (#49): Homebrew cask candidates with where each comes from; install only on
/// the button, then the signature and notarization checks.
struct AppInstallCard: View {
    let change: AppInstallChange
    @Bindable var store: WorkspaceStore

    var body: some View {
        FactoryEntry(label: "Factory — インストール", note: change.query) {
            VStack(alignment: .leading, spacing: 10) {
                switch change.status {
                case .searching:
                    FactoryProgress(text: "Homebrew で候補を探しています。まだ何もダウンロードしていません")
                case .failed(let message):
                    FactoryAttention(title: "インストールできませんでした", lines: [message], isFailure: true)
                case .discarded:
                    Text("インストールはやめました。").factoryBody(dim: true)
                case .ready, .installing:
                    VStack(spacing: 0) { ForEach(change.candidates) { row($0) } }.factoryLine(.top)
                    if change.status == .installing {
                        FactoryProgress(text: "インストールしています(Homebrew がダウンロードを確かめてから入れます)")
                    } else {
                        FactoryLinks {
                            Button("インストールする") { Task { await store.installApp(change) } }
                                .buttonStyle(.factoryBox).padding(.trailing, 6)
                                .disabled(change.selected == nil)
                            Button("やめる") { store.discardAppInstall(change) }
                        }
                    }
                case .installed(let checks):
                    ForEach(checks, id: \.app) { check in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(URL(fileURLWithPath: check.app).lastPathComponent).font(.harness(size: 13)).foregroundStyle(FactoryDesign.rowText)
                            Text("署名: \(check.signed ? "確認済み" : "確認できません")、Apple の公証: \(check.notarized ? "確認済み" : "確認できません")")
                                .font(.harness(size: 11)).foregroundStyle(check.signed && check.notarized ? FactoryDesign.caption : FactoryDesign.failed)
                        }
                    }
                    if let first = checks.first {
                        FactoryLinks { Button("開く") { NSWorkspace.shared.open(URL(fileURLWithPath: first.app)) } }
                    }
                }
            }
        }
    }

    private func row(_ candidate: AppInstaller.Candidate) -> some View {
        let isSelected = change.selected == candidate.token
        return Button { if change.status == .ready { change.selected = candidate.token } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(candidate.name)  \(candidate.version)").font(.harness(size: 13)).foregroundStyle(isSelected ? .white : FactoryDesign.rowText)
                    if !candidate.summary.isEmpty { Text(candidate.summary) }
                    Text("公式サイト: \(candidate.homepage)")
                    Text("ダウンロード元: \(candidate.downloadHost)")
                    if !candidate.hasChecksum {
                        Text("この配布物はチェックサムで確かめられません(配布元が版ごとの値を出していません)").foregroundStyle(FactoryDesign.failed)
                    }
                    if candidate.installed { Text("すでに入っています") }
                }
                .font(.harness(size: 11)).foregroundStyle(FactoryDesign.caption).multilineTextAlignment(.leading)
                Spacer(minLength: 14)
                Text(isSelected ? "選択中" : "選ぶ").font(.harness(size: 11)).tracking(1.6)
                    .foregroundStyle(isSelected ? .white : FactoryDesign.link)
            }
            .padding(.vertical, 11)
            .contentShape(Rectangle())
            .factoryLine(.bottom)
            .rowHover()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
