import SwiftUI

struct ExistingProjectAppStarterView: View {
    let projectName: String
    let onCreate: (String, String) -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var productName: String
    @State private var organizationIdentifier = "local.harness"

    init(projectName: String, onCreate: @escaping (String, String) -> Bool) {
        self.projectName = projectName
        self.onCreate = onCreate
        _productName = State(initialValue: Self.productName(from: projectName))
    }

    var body: some View {
        FactorySheet(eyebrow: "Projects — iPhone app", title: "iPhoneアプリの土台", sub: projectName, onClose: { dismiss() }) {
            FactoryEntry(label: "App — 名前", isLast: true, spacing: 20) {
                Text("ビルドできるSwiftUIアプリを安全に作成して接続します。作成・保管・接続・診断まで Local Factory が行います。").factoryBody(dim: true)
                FactoryFormField(label: "製品名（アプリ名とXcodeプロジェクト名に使います）", prompt: "英字で始まる英数字", text: $productName)
                FactoryFormField(label: "組織ID", prompt: "例: local.harness", text: $organizationIdentifier)
            }
        } footer: {
            Spacer(minLength: 0)
            Button("作成 →") { if onCreate(productName, organizationIdentifier) { dismiss() } }
                .buttonStyle(.factoryMain)
                .keyboardShortcut(.defaultAction)
                .disabled([productName, organizationIdentifier].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        }
        .frame(width: 600, height: 520)
    }

    private static func productName(from projectName: String) -> String {
        let alphanumeric = projectName.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) && $0.isASCII
        }
        let candidate = String(String.UnicodeScalarView(alphanumeric))
        guard let first = candidate.first, first.isLetter, candidate.count >= 3 else {
            return "HarnessApp"
        }
        return String(candidate.prefix(40))
    }
}
