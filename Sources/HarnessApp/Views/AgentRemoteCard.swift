import SwiftUI

/// The link to the iPhone remote (AgentWire): on or off, pairing, the devices, the addresses it can be reached at.
/// `AgentRemoteLink` has nothing for production commands, an approval queue or attachments (2026-12-14), so there is
/// nothing of that here either.
struct AgentRemoteCard: View {
    @Bindable var link: AgentRemoteLink
    @State private var addresses: [AgentRemoteLink.Address] = []
    var onInstallApp: () -> Void = {}

    var body: some View {
        FactoryEntry(label: "Link — 接続", spacing: 10) {
            Toggle(isOn: Binding(get: { link.isEnabled }, set: { link.setEnabled($0) })) {
                Text("iPhone からの接続を受け付ける").font(.harness(size: 13)).foregroundStyle(FactoryDesign.rowText)
            }
            if link.isEnabled { pairing }
            if !link.message.isEmpty { Text(link.message).factoryCaption() }
            FactoryLinks {
                if link.isEnabled, link.pendingPairing == nil, link.pairingOpenUntil == nil {
                    Button(link.devices.isEmpty ? "iPhone をつなぐ" : "別の iPhone をつなぐ") { link.openPairing() }
                }
                Button("iPhone にアプリを入れる") { onInstallApp() }
                    .help("APPS に移ります。iPhone を USB か同じ Wi-Fi でつなぎ、「Local Factory Remote(iPhone)」を選んで入れてください")
            }
        }
        if link.isEnabled {
            if !link.devices.isEmpty {
                FactoryEntry(label: "Devices — つないだ端末", spacing: 10) {
                    ForEach(Array(link.devices.enumerated()), id: \.element.id) { index, device in
                        HStack(spacing: 0) {
                            FactoryIndexLine(number: String(format: "%02d", index + 1), title: device.name)
                            Button("外す") { link.remove(device) }.buttonStyle(.factoryLink(FactoryDesign.quiet))
                        }
                    }
                }
            }
            FactoryEntry(label: "Address — 接続先", spacing: 10) {
                ForEach(addresses) { address in
                    FactoryValueLine(name: address.isTailscale ? "外から（Tailscale）" : "家の中", value: address.ip).textSelection(.enabled)
                }
                if !addresses.contains(where: \.isTailscale) { Text("Tailscale 未接続。家の外からはつながりません。").factoryCaption() }
            }
        }
        Color.clear.frame(height: 0)
            .onAppear { addresses = AgentRemoteLink.addresses() }
            .onChange(of: link.isEnabled) { addresses = AgentRemoteLink.addresses() }
    }

    @ViewBuilder
    private var pairing: some View {
        if let pending = link.pendingPairing {
            FactoryAttention(title: "「\(pending.deviceName)」をつなぎますか", lines: ["iPhone に同じ 6 桁が出ているときだけ「つなぐ」を押してください。"])
            Text(pending.code).font(.harness(size: 34, weight: .thin)).tracking(8).monospacedDigit().foregroundStyle(.white)
                .textSelection(.enabled)
            HStack(spacing: 18) {
                Button("つなぐ") { link.decidePairing(true) }.buttonStyle(.factoryBox)
                Button("断る") { link.decidePairing(false) }
            }
        } else if link.pairingOpenUntil != nil {
            FactoryProgress(text: "iPhone からの接続を待っています")
            FactoryLinks { Button("やめる") { link.closePairing() } }
        }
    }
}
