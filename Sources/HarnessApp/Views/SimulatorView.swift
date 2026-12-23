import AppKit
import HarnessCore
import SwiftUI

struct SimulatorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var session: SimulatorSession

    init(provider: any SimulatorProviding) {
        _session = State(initialValue: SimulatorSession(provider: provider))
    }

    var body: some View {
        FactorySheet(eyebrow: "Simulator", title: "Simulator確認",
                     sub: "起動状態を確認し、画面を一時的に取得します。", onClose: { dismiss() }) {
            FactoryEntry(label: "Command — 固定されたSimulator操作", spacing: 10) {
                Text("simctl list  →  必要時のみ boot  →  io screenshot")
                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(FactoryDesign.rowText)
                Text("端末の作成・削除・初期化・終了は行いません。画像はメモリ上だけで表示します。").factoryCaption()
            }
            content
        } footer: {
            Text("利用可能 \(session.devices.count)台").factoryCaption()
            Spacer(minLength: 0)
            Button("一覧を更新") { session.refresh() }.disabled(session.isBusy)
            if let device = session.selectedDevice {
                if device.state == .booted {
                    Button("スクリーンショットを取得") { session.captureSelected() }
                        .buttonStyle(.factoryBox).disabled(session.isBusy)
                } else {
                    Button("この端末を起動") { session.bootSelected() }
                        .buttonStyle(.factoryBox).disabled(session.isBusy || device.state == .other)
                }
            }
        }
        .frame(minWidth: 760, minHeight: 620)
        .task {
            if session.devices.isEmpty && !session.isBusy {
                session.refresh()
            }
        }
        .onDisappear { session.stop() }
    }

    @ViewBuilder
    private var content: some View {
        if let errorMessage = session.errorMessage {
            FactoryAttention(title: "Simulatorを操作できませんでした", lines: [errorMessage], isFailure: true)
        }
        if session.devices.isEmpty {
            FactoryEntry(label: "Devices — 端末", isLast: true) {
                if session.phase == .loading {
                    FactoryProgress(text: "利用可能なSimulatorを確認しています")
                } else {
                    Text("利用可能なSimulatorがありません。XcodeのSettings > ComponentsまたはDevice Hubを確認してください。").factoryBody()
                }
            }
        } else {
            FactoryEntry(label: "Devices — 端末") {
                ForEach(session.devices) { device in
                    SimulatorDeviceRow(device: device, isSelected: device.id == session.selectedDeviceID) {
                        session.selectDevice(device.id)
                    }
                }
            }
            FactoryEntry(label: "Screen — 画面", isLast: true, spacing: 10) {
                screenshotPreview
                if session.errorMessage == nil, let statusMessage = session.statusMessage {
                    Text(statusMessage).factoryCaption()
                }
            }
        }
    }

    @ViewBuilder
    private var screenshotPreview: some View {
        if session.phase == .booting {
            FactoryProgress(text: "Simulatorを起動しています")
        } else if session.phase == .capturing {
            FactoryProgress(text: "スクリーンショットを取得しています")
        } else if let screenshot = session.screenshot,
                  let image = NSImage(data: screenshot.pngData) {
            Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 420, alignment: .leading)
            Text("\(screenshot.device.name)・\(screenshot.capturedAt, style: .time)").factoryCaption()
        } else {
            Text("画面はまだ取得していません。起動中の端末を選び、スクリーンショットを取得してください。").factoryBody(dim: true)
        }
    }
}

private struct SimulatorDeviceRow: View {
    let device: SimulatorDevice
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                Text(device.name).font(.harness(size: 13))
                    .foregroundStyle(isSelected ? .white : FactoryDesign.muted)
                Text(device.runtimeName).factoryCaption()
                Spacer(minLength: 0)
                Text(device.state.displayName).font(.harness(size: 11))
                    .foregroundStyle(device.state == .booted ? FactoryDesign.link : FactoryDesign.caption)
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .factoryLine(.bottom, isSelected ? FactoryDesign.glassLineStrong : FactoryDesign.glassLine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
