import HarnessCore
import SwiftUI

struct NewProjectView: View {
    @Bindable var store: WorkspaceStore
    @Environment(\.dismiss) private var dismiss

    @State private var draft = ProjectDraft()
    @State private var createsIPhoneApp = false
    @State private var productName = ""
    /// Follows the project name until the user types their own (2026-11-10).
    @State private var productNameEdited = false
    @State private var choosesFolder = false
    @State private var organizationIdentifier = "local.harness"

    var body: some View {
        FactorySheet(eyebrow: "Projects — New", title: "新規プロジェクト",
                     sub: "アイデアと対象端末を登録します。あとから変更できます。", onClose: { dismiss() }) {
            ProjectFormFields(draft: $draft, showsStage: false)
            FactoryEntry(label: "Template — iPhone アプリ", isLast: true, spacing: 18) {
                Toggle("ビルド可能なiPhoneアプリ雛形も作成", isOn: $createsIPhoneApp)
                    .font(.harness(size: 13))
                    .accessibilityIdentifier(HarnessAccessibilityID.newProjectIPhoneTemplate)
                if createsIPhoneApp { template }
            }
        } footer: {
            Spacer(minLength: 0)
            Button("作成 →", action: create)
                .buttonStyle(.factoryMain)
                .keyboardShortcut(.defaultAction)
                .disabled(!canCreate)
                .accessibilityIdentifier(HarnessAccessibilityID.newProjectCreate)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(HarnessAccessibilityID.newProjectSheet)
        .onChange(of: draft.name, initial: true) { _, name in
            if !productNameEdited { productName = AppleAppProductName.suggested(from: name) }
        }
        .frame(width: 640, height: createsIPhoneApp ? 800 : 620)
    }

    @ViewBuilder private var template: some View {
        HStack(alignment: .top, spacing: 24) {
            FactoryFormField(label: "製品名", prompt: "英数字",
                             text: Binding(get: { productName }, set: { productName = $0; productNameEdited = true }))
                .accessibilityIdentifier(HarnessAccessibilityID.newProjectProductName)
            FactoryFormField(label: "組織ID", text: $organizationIdentifier)
        }
        Toggle("保存先のフォルダを自分で選ぶ", isOn: $choosesFolder).font(.harness(size: 13))
        Text(choosesFolder ? "作成時に保存先フォルダを選びます。同名の項目は上書きしません。"
             : "Local Factory のプロジェクト用フォルダに作ります。同名の項目は上書きしません。").factoryCaption()
    }

    private var canCreate: Bool {
        guard draft.isValid else { return false }
        return !createsIPhoneApp || ![productName, organizationIdentifier]
            .contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private func create() {
        let created = if !createsIPhoneApp {
            store.createProject(from: draft)
        } else if choosesFolder {
            store.createIPhoneAppProjectChoosingDestination(
                from: draft, productName: productName, organizationIdentifier: organizationIdentifier)
        } else {
            store.createIPhoneAppProjectInManagedFolder(
                from: draft, productName: productName, organizationIdentifier: organizationIdentifier)
        }
        if created { dismiss() }
    }
}
