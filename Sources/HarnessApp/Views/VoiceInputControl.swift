import HarnessCore
import SwiftUI

struct VoiceInputControl: View {
    @Bindable var store: WorkspaceStore

    private var session: VoiceCaptureSession { store.voiceCapture }

    var body: some View {
        Button(action: {}) {
            Text(session.phase == .listening ? "聞いています" : "音声入力")
                .font(.harness(size: 11)).tracking(2.8)
                .foregroundStyle(iconColor).liveGlow(session.phase == .listening)
                .padding(.vertical, 6).padding(.horizontal, 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(VoicePressButtonStyle { isPressed in
            if isPressed {
                store.beginVoiceInput()
            } else {
                store.endVoiceInput()
            }
        })
        .disabled(store.isGenerating || store.voiceConversation.isActive)
        .help(helpText)
        .accessibilityLabel("押している間、音声を下書きへ入力")
        .accessibilityValue(session.message)
        .accessibilityIdentifier(HarnessAccessibilityID.commandVoicePushToTalk)
    }

    private var iconColor: Color {
        switch session.phase {
        case .listening: FactoryDesign.live
        case .failed: FactoryDesign.failed
        default: FactoryDesign.dim
        }
    }

    private var helpText: String {
        guard session.availability == .available else {
            return "音声入力にはmacOS 26以降が必要です"
        }
        return session.microphoneAuthorization.pushToTalkHelp
    }
}

struct VoiceConversationControl: View {
    @Bindable var store: WorkspaceStore

    private var session: VoiceConversationSession { store.voiceConversation }

    var body: some View {
        Button(controlLabel) { store.toggleVoiceConversation() }
        .buttonStyle(.factoryLink(session.isActive ? FactoryDesign.live : FactoryDesign.dim, tracking: 2.8))
        .disabled(!session.isActive && cannotStart)
        .help(controlHelp)
        .accessibilityLabel(controlHelp)
        .accessibilityValue(session.message)
        .accessibilityIdentifier(HarnessAccessibilityID.commandVoiceConversation)
    }

    private var cannotStart: Bool {
        store.interactionBlocker(for: .startVoiceConversation) != nil
            || store.voiceCapture.isPressed
            || store.voiceCapture.phase == .listening
            || store.voiceCapture.phase == .transcribing
    }

    private var controlLabel: String {
        if session.phase == .speaking { return "話す" }
        return session.isActive
            ? "終了"
            : "音声会話・\(store.voiceLibrary.selectedProfile.displayName)"
    }


    private var controlHelp: String {
        if session.phase == .speaking { return "読み上げを止めて話す。声での割り込みもできます" }
        if session.isActive { return "ボイスモードを終了" }
        guard session.availability == .available else {
            return "ボイスモードにはmacOS 26以降が必要です"
        }
        if let blocker = store.interactionBlocker(for: .startVoiceConversation) {
            return store.interactionMessage(for: blocker)
        }
        return "\(store.voiceLibrary.selectedProfile.displayName)で、"
            + session.microphoneAuthorization.conversationHelp
    }
}

/// What a voice feature is doing: state, the words heard so far, and the way to end it.
private struct VoiceStatusLine: View {
    let state: String
    let color: Color
    let transcript: String?
    let isVolatile: Bool
    var note: String?
    let button: String
    let help: String
    let identifier: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(state).font(.harness(size: 11)).tracking(1.1).foregroundStyle(color)
                if let transcript, !transcript.isEmpty {
                    Text(transcript).font(.harness(size: 13)).lineLimit(2)
                        .foregroundStyle(isVolatile ? FactoryDesign.dim : FactoryDesign.bodyText)
                }
                if let note { Text(note).factoryCaption().lineLimit(1) }
            }
            Spacer(minLength: 8)
            Button(button, action: action).help(help).accessibilityIdentifier(identifier)
        }
        .accessibilityElement(children: .contain)
    }
}

struct VoiceConversationStatus: View {
    @Bindable var store: WorkspaceStore

    private var session: VoiceConversationSession { store.voiceConversation }

    var body: some View {
        VoiceStatusLine(
            state: "\(phaseLabel) ／ \(session.message)\(session.isActive ? " ／ 端末内音声" : "")",
            color: session.phase == .failed ? FactoryDesign.failed : session.isActive ? FactoryDesign.live : FactoryDesign.caption,
            transcript: session.transcript?.text, isVolatile: session.transcript?.stability == .volatile,
            note: session.lastMetrics.map { "直前：\(VoiceConversationMetricsFormatter.summary(for: $0))" },
            button: session.isActive ? "終了" : "閉じる", help: session.isActive ? "ボイスモードを終了" : "閉じる",
            identifier: HarnessAccessibilityID.commandVoiceConversationStop
        ) {
            if session.isActive { store.toggleVoiceConversation() } else { store.dismissVoiceConversationStatus() }
        }
    }

    private var phaseLabel: String {
        let state = switch session.phase {
        case .listening: "あなたの番"
        case .transcribing: "言葉を確認中"
        case .thinking: "Local Factoryが考え中"
        case .speaking: "Local Factoryが話しています"
        case .interrupted: "割り込みました"
        case .failed: "確認が必要"
        default: "音声会話"
        }
        return "\(store.voiceLibrary.selectedProfile.displayName)・\(state)"
    }
}

struct VoiceTranscriptStatus: View {
    @Bindable var store: WorkspaceStore

    private var session: VoiceCaptureSession { store.voiceCapture }

    var body: some View {
        VoiceStatusLine(
            state: session.message,
            color: session.phase == .failed ? FactoryDesign.failed : session.phase == .listening ? FactoryDesign.live : FactoryDesign.caption,
            transcript: session.transcript?.text, isVolatile: session.transcript?.stability == .volatile,
            button: session.isPressed ? "取り消す" : "閉じる", help: session.isPressed ? "音声入力を取り消す" : "閉じる",
            identifier: HarnessAccessibilityID.commandVoiceCancel
        ) {
            if session.isPressed || session.phase == .listening || session.phase == .transcribing {
                store.cancelVoiceInput()
            } else {
                store.dismissVoiceStatus()
            }
        }
    }
}

private struct VoicePressButtonStyle: ButtonStyle {
    let onPressChanged: @MainActor (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, isPressed in
                onPressChanged(isPressed)
            }
    }
}
