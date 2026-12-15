import SwiftUI

/// AgentWire remote card (2026-12-09): unified connection card replacing the old
/// RemoteControlCard / RemotePeerTransport. Pairing, device list, and reachable addresses
/// for the iPhone remote.
///
/// 2026-12-14: an earlier draft of this card also had tabs for production commands, a
/// project/model list, an approval queue, and an attachment picker — all written against
/// methods (`link.isConnected`, `link.approve`, `link.sendAttachment`, `link.send(AgentWireEvent...)`,
/// a `cmd.attachments` card, etc.) that `AgentRemoteLink` never actually exposes (its real,
/// compiling surface is `currentProjects()`/`currentModels()`/`currentApprovalQueue()` pull
/// snapshots, not `@Observable` state, and it has no attachment-send path at all — see
/// `AgentRemoteLink+Attachments.swift`). That draft never built. Removed rather than
/// reconciled: there is no real feature behind it to preserve.
struct AgentRemoteCard: View {
    @Bindable var link: AgentRemoteLink
    @State private var addresses: [AgentRemoteLink.Address] = []
    var onInstallApp: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                InspectorLabel(title: "IPHONE")
                Spacer()
                Toggle("", isOn: Binding(get: { link.isEnabled }, set: { link.setEnabled($0) }))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)
            }
            Button("アプリを入れる") { onInstallApp() }
                .buttonStyle(.plain)
                .font(.harness(size: 11.5, weight: .light)).tracking(1.6)
                .foregroundStyle(FactoryDesign.dim)
                .hoverGrainShake()
                .help("「アプリ」欄に移ります。iPhone を USB か同じ Wi-Fi でつなぎ、「Local Factory Remote(iPhone)」を選んで入れてください")
            if link.isEnabled {
                connectionSection
            }
        }
        .inspectorCard()
        .onAppear { addresses = AgentRemoteLink.addresses() }
        .onChange(of: link.isEnabled) { addresses = AgentRemoteLink.addresses() }
    }

    // MARK: - Connection

    @ViewBuilder
    private var connectionSection: some View {
        if let pending = link.pendingPairing {
            VStack(alignment: .leading, spacing: 6) {
                Text("「\(pending.deviceName)」をつなぎますか").font(.harness(.subheadline, weight: .semibold))
                Text(pending.code).font(.system(size: 34, weight: .bold, design: .monospaced))
                Text("iPhone に同じ 6 桁が出ているときだけ「つなぐ」を押してください。").font(.harness(.caption)).foregroundStyle(.secondary)
                HStack {
                    Button("つなぐ") { link.decidePairing(true) }.buttonStyle(.bordered)
                    Button("断る") { link.decidePairing(false) }
                }
            }
            .padding(10)
            .background(Color.orange.opacity(0.12), in: Rectangle())
        } else if link.pairingOpenUntil != nil {
            HStack {
                ProgressView().controlSize(.small)
                Text("iPhone からの接続を待っています").font(.harness(.caption))
                Button("やめる") { link.closePairing() }
            }
        } else if link.connectedCount > 0 {
            HStack(spacing: 6) {
                Circle().fill(.green).frame(width: 8, height: 8)
                Text("\(link.connectedCount) 台 接続済み").font(.harness(size: 12, weight: .light)).foregroundStyle(FactoryDesign.live)
            }
        } else {
            Button("iPhone をつなぐ…") { link.openPairing() }
        }
        ForEach(link.devices) { device in
            HStack {
                Label(device.name, systemImage: "iphone").font(.harness(.caption))
                Spacer()
                Button("外す") { link.remove(device) }.buttonStyle(.borderless)
            }
        }
        DisclosureGroup("接続先") {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(addresses) { address in
                    Text("\(address.isTailscale ? "外から(Tailscale)" : "家の中"): \(address.ip)")
                        .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                }
                if !addresses.contains(where: \.isTailscale) {
                    Text("Tailscale 未接続").font(.harness(.caption)).foregroundStyle(.secondary)
                }
            }
        }
        .font(.harness(size: 11.5, weight: .light))
        .foregroundStyle(FactoryDesign.dim)
        if !link.message.isEmpty { Text(link.message).font(.harness(.caption)) }
    }
}
