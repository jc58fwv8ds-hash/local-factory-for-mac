import AppKit
import HarnessCore
import SwiftUI

/// An app, on the same tile as a picture: square, thin line, white with black text when it is the chosen one.
struct AppleAppTile: View {
    let app: InstallableAppleApp
    let isSelected: Bool
    /// 「iPhone: 署名の期限まであと 3 日」 per device this app was installed on (free accounts must reinstall weekly).
    var expiryNotes: [(text: String, urgent: Bool)] = []
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                AppleAppPicture(app: app, side: 64)
                VStack(alignment: .leading, spacing: 5) {
                    Text(app.displayName).font(.harness(size: 14)).tracking(0.5)
                        .foregroundStyle(isSelected ? .black : FactoryDesign.title).lineLimit(1)
                    line(app.source.projectName)
                    line(app.supportedPlatforms.map(\.displayName).joined(separator: " ／ "))
                    line(app.needsSigningSetup ? "署名設定の確認が必要" : "インストール準備済み")
                    ForEach(expiryNotes, id: \.text) { note in
                        Text(note.text).font(.harness(size: 11)).tracking(0.6)
                            .foregroundStyle(isSelected ? .black : note.urgent ? FactoryDesign.failed : FactoryDesign.caption)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
            .background(isSelected ? Color.white : FactoryDesign.emptyTile)
            .overlay { Rectangle().strokeBorder(isSelected ? Color.white : FactoryDesign.tileLine, lineWidth: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tileHover()
        .sandCrumble(enabled: isSelected)
        .accessibilityLabel("\(app.displayName)、\(app.supportedPlatforms.map(\.displayName).joined(separator: "、"))対応")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(HarnessAccessibilityID.appTile(app.id))
    }

    private func line(_ text: String) -> some View {
        Text(text).font(.harness(size: 11)).tracking(0.6)
            .foregroundStyle(isSelected ? Color.black.opacity(0.62) : FactoryDesign.caption).lineLimit(1)
    }
}

/// The app's own icon, or its first letter in a square when it has none.
struct AppleAppPicture: View {
    let app: InstallableAppleApp
    let side: CGFloat

    var body: some View {
        if let data = app.iconData, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFit().frame(width: side, height: side)
        } else {
            Text(app.displayName.prefix(1)).font(.harness(size: side * 0.42, weight: .thin))
                .foregroundStyle(FactoryDesign.link)
                .frame(width: side, height: side)
                .background(FactoryDesign.black)
                .overlay { Rectangle().strokeBorder(FactoryDesign.tileLine, lineWidth: 1) }
        }
    }
}
