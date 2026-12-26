import Foundation
import HarnessCore
import HarnessExecution
import HarnessWire
import HarnessExecution
import Observation

/// Minimal agent identity for remote-control pairing.
struct AgentIdentity {
    let id: UUID = UUID()
    let name: String = "HarnessAgent"
}

/// Minimal approval queue that collects pending agent approvals.
@Observable
final class AgentApprovalQueue {
    private(set) var pending: [UUID: String] = [:]

    func enqueue(id: UUID, description: String) {
        pending[id] = description
    }

    func resolve(id: UUID) {
        pending.removeValue(forKey: id)
    }
}

@MainActor
@Observable
final class WorkspaceStore {
    var selectedSection: StudioSection = .home
    var library: ProjectLibrary {
        didSet { synchronizeReplySuggestions() }
    }
    var instruction = ""
    var isShowingModelManager = false
    var isShowingNewProject = false
    var isShowingComputerOperator = false
    var showsDetails = false
    var notice: WorkspaceNotice?
    var pendingApprovalQueue: AgentApprovalQueue?
    var pendingApprovalProjectID: UUID?
    /// Code changes asked for in the chat, keyed by the asking message (not persisted; see WorkspaceStore+ChatChange).
    var chatChanges: [UUID: ChatChange] = [:]
    var documentAttachments: [DocumentText] = []   // PDF, Word, Excel, CSV, text for the next message, read on attach
    /// A folder attached for bulk rename; a voice file as the next video's lines (+VoiceAttachment); rename cards.
    var attachedFolder: URL?
    var attachedVoice: AttachedVoice?
    var renameChanges: [UUID: RenameChange] = [:]
    var spreadsheetChanges: [UUID: SpreadsheetChange] = [:]
    var analysisChanges: [UUID: AnalysisChange] = [:]
    var pdfChanges: [UUID: PDFChange] = [:]
    var wordChanges: [UUID: WordChange] = [:]
    var appInstallChanges: [UUID: AppInstallChange] = [:]
    var fileOperationHooks: [any FileOperationHook] = [OriginalProtectionHook()]   // checks / records per file operation (#42)
    /// Chat or code (WorkspaceStore+Mode), what the next message is for, image / video cards, a request awaiting consent.
    var workspaceMode: WorkspaceMode = .saved
    var composerPurpose: ComposerPurpose = .conversation
    var imageChanges: [UUID: ImageChange] = [:]
    var pendingConsent: PendingConsent?
    /// The running 「おまかせ」 file edit, owned by the store so it starts whether or not the inspector view is
    /// mounted (2026-12-16). Presented as a sheet from the app scene; clearing it consumes the next pending
    /// request, if one arrived while this run was open.
    var autopilotFileEditContext: FileEditContext? {
        didSet {
            if autopilotFileEditContext == nil { consumePendingAutopilotRequest() }
        }
    }
    var autopilotExternalReviewContext: ExternalReviewContext? {
        didSet {
            if autopilotExternalReviewContext == nil {
                isPresentingAutopilotExternalReview = false
                consumePendingAutopilotRequest()
            }
        }
    }
    var chatAutopilot = ChatAutopilotState()   // AUTOPILOT asked for in a chat (+ChatAutopilot)
    @ObservationIgnored var isPresentingAutopilotExternalReview = false
    @ObservationIgnored var consumedAutopilotRequestIDs: Set<UUID> = []
    var consentedImages: Set<Int> = []   // attached images the user said 続ける for in this session
    @ObservationIgnored var purposeSettingsOverride: PurposeModelSettings?
    @ObservationIgnored var imageGenerator: any ImageGenerating = ImageGenerationService()
    /// Tests inject the orchestrated run here; the App uses OrchestratedRunSettings.
    @ObservationIgnored var chatOrchestratorOverride: (any OrchestratedEditing)?
    var inspectingSourceProjectIDs = Set<UUID>()
    var sourceChangeSummaries: [UUID: SourceChangeSummary] = [:]
    var generationPhase: GenerationPhase = .idle { didSet { generationTimingChanged(from: oldValue) } }
    var streamingResponse = ""
    var generationStartedAt: Date?
    var generationProjectID: UUID?
    var generationTimings: [InferenceResponseTiming] = []
    var lastConversationPerformance: ConversationPerformance?
    /// The last PromptBudgetMonitor generation already shown to the user (項目7): a long conversation keeps crossing
    /// the same warning line every turn once it is past it, so this is tracked per-store to surface it once instead
    /// of repeating it every turn.
    @ObservationIgnored var lastShownPromptBudgetGeneration = 0

    let runtimes: [RuntimeCandidate]
    let modelManager: ModelManagerStore
    let computerOperator: ComputerOperatorSession
    let computerUse = ComputerUseSession()   // Computer Use stage 1: one action at a time, approval before the irreversible
    let permissionPolicy = PermissionPolicy()
    let approvalQueue = AgentApprovalQueue()
    let inferenceProvider: any ModelInferenceProvider
    let termExplanationService: any TermExplanationProviding
    let replySuggestions: ReplySuggestionSession
    let visualAttachments: VisualAttachmentSession
    let voiceLibrary: VoiceLibraryStore
    let voiceCapsules: VoiceCapsuleLibraryStore
    let voiceEngine: VoiceEngineStore
    let voiceCapture: VoiceCaptureSession
    let voiceConversation: VoiceConversationSession
    let sourceContextProvider: any ProjectSourceContextProviding
    let fileEditor: any ProjectFileEditing
    let gitCheckpointProvider: any GitCheckpointing
    let validationProvider: any ProjectValidating
    let simulatorProvider: any SimulatorProviding
    let physicalDeviceProvider: any PhysicalDeviceProviding
    let appleAppLibraryProvider: any AppleAppLibraryProviding
    let xcodeProjectOpener: any XcodeProjectOpening
    let externalReviewHandoff: any ExternalReviewHandoffProviding
    let appleAppScaffolder: any AppleAppScaffolding
    let directorySelector: any DirectorySelectionProviding
    let managedProjectDirectory: any ManagedProjectDirectoryProviding

    @ObservationIgnored var installRecords = DeviceInstallRecordStore.standard
    @ObservationIgnored var automaticInstalls = AutomaticInstallLimiter.shared

    let repository: WorkspaceRepository
    @ObservationIgnored let sourceMonitor = ProjectSourceMonitor()
    @ObservationIgnored var noticeDismissTask: Task<Void, Never>?
    @ObservationIgnored var inferenceTask: Task<Void, Never>?

    init(
        repository: WorkspaceRepository = WorkspaceRepository(),
        inferenceProvider: any ModelInferenceProvider = LoggingInferenceProvider(base: BackburnerAwareInferenceProvider(base: LocalInferenceService())),
        sourceContextProvider: any ProjectSourceContextProviding = ProjectSourceContextCollector(),
        fileEditor: any ProjectFileEditing = RecordedProjectFileEditor(),
        gitCheckpointProvider: (any GitCheckpointing)? = nil,
        validationProvider: any ProjectValidating = RecordedProjectValidationService(),
        simulatorProvider: any SimulatorProviding = LocalSimulatorService(),
        physicalDeviceProvider: any PhysicalDeviceProviding = LocalPhysicalDeviceService(
            preparationProvider: RecordedDevicePreparationService(),
            signingRepairer: XcodeSigningRepairer()),
        appleAppLibraryProvider: any AppleAppLibraryProviding = LocalAppleAppLibraryService(
            preparationProvider: RecordedDevicePreparationService(),
            signingRepairer: XcodeSigningRepairer()),
        xcodeProjectOpener: any XcodeProjectOpening = SystemXcodeProjectOpener(),
        externalReviewHandoff: (any ExternalReviewHandoffProviding)? = nil,
        appleAppScaffolder: any AppleAppScaffolding = AppleAppScaffolder(),
        directorySelector: any DirectorySelectionProviding = SystemDirectorySelectionPanel(),
        managedProjectDirectory: any ManagedProjectDirectoryProviding = ManagedProjectDirectory(),
        voiceTranscriptionProvider: (any VoiceTranscriptionProviding)? = nil,
        voiceConversationTranscriptionProvider: (any VoiceTranscriptionProviding)? = nil,
        voiceResponseSpeaker: (any VoiceResponseSpeaking)? = nil,
        voiceLibrary: VoiceLibraryStore? = nil,
        voiceCapsules: VoiceCapsuleLibraryStore? = nil,
        voiceEngine: VoiceEngineStore? = nil
    ) {
        let detectedRuntimes = ModelRuntimeProbe().detect()
        let loadedLibrary: ProjectLibrary
        let startupNotice: WorkspaceNotice?
        do {
            let loadResult = try repository.loadWorkspace()
            loadedLibrary = loadResult.library ?? .starter
            startupNotice = loadResult.recoveredFromBackup
                ? WorkspaceNotice(
                    message: "ワークスペース本体が壊れていたため、直前のバックアップから復元しました。",
                    kind: .information
                )
                : nil
        } catch {
            loadedLibrary = .starter
            startupNotice = WorkspaceNotice(
                message: "ワークスペースを読み込めませんでした。元ファイルは変更していません：\(error.localizedDescription)",
                kind: .error
            )
        }
        self.repository = repository
        self.inferenceProvider = inferenceProvider
        self.termExplanationService = TermExplanationService(inference: inferenceProvider)
        self.replySuggestions = ReplySuggestionSession(service: ReplySuggestionService(inference: inferenceProvider))
        self.visualAttachments = VisualAttachmentSession()
        let configuredVoiceLibrary = voiceLibrary ?? VoiceLibraryStore()
        self.voiceLibrary = configuredVoiceLibrary
        let configuredVoiceCapsules = voiceCapsules ?? VoiceCapsuleLibraryStore()
        self.voiceCapsules = configuredVoiceCapsules
        let configuredVoiceEngine = voiceEngine ?? VoiceEngineStore()
        self.voiceEngine = configuredVoiceEngine
        self.voiceCapture = VoiceCaptureSession(
            provider: voiceTranscriptionProvider
                ?? VoiceTranscriptionProviderFactory.makeSystemProvider()
        )
        self.voiceConversation = VoiceConversationSession(
            transcriber: voiceConversationTranscriptionProvider
                ?? VoiceTranscriptionProviderFactory.makeSystemProvider(),
            speaker: voiceResponseSpeaker
                ?? VoiceResponseSpeakerFactory.makeSystemSpeaker {
                    configuredVoiceLibrary.selectedProfile
                }
        )
        self.sourceContextProvider = sourceContextProvider
        self.fileEditor = fileEditor
        self.gitCheckpointProvider = gitCheckpointProvider
            ?? GitCheckpointService(fileEditor: fileEditor)
        self.validationProvider = validationProvider
        self.simulatorProvider = simulatorProvider
        self.physicalDeviceProvider = physicalDeviceProvider
        self.appleAppLibraryProvider = appleAppLibraryProvider
        self.xcodeProjectOpener = xcodeProjectOpener
        self.externalReviewHandoff = externalReviewHandoff
            ?? SystemExternalReviewHandoff()
        self.appleAppScaffolder = appleAppScaffolder
        self.directorySelector = directorySelector
        self.managedProjectDirectory = managedProjectDirectory
        self.library = loadedLibrary
        self.runtimes = detectedRuntimes
        self.modelManager = ModelManagerStore(
            runtimes: detectedRuntimes,
            acquisitionCheckpoint: loadedLibrary.modelAcquisitionCheckpoint
        )
        self.computerOperator = ComputerOperatorSession(
            inferenceProvider: inferenceProvider,
            validationProvider: validationProvider
        )
        self.modelManager.configureCheckpointPersistence { [weak self] checkpoint in
            guard let self else { return }
            guard self.library.modelAcquisitionCheckpoint != checkpoint else { return }
            self.library.modelAcquisitionCheckpoint = checkpoint
            self.persist()
        }
        self.computerOperator.configureResultHandler { [weak self] projectID, result in
            self?.recordComputerOperation(result, projectID: projectID)
        }
        self.computerOperator.configureCheckpointPersistence { [weak self] projectID, checkpoint in
            guard let self else { return }
            guard self.library.records.first(where: { $0.id == projectID })?
                .project.computerOperationCheckpoint != checkpoint else { return }
            self.library.updateProject(projectID) { project in
                project.computerOperationCheckpoint = checkpoint
            }
            self.persist()
        }
        self.voiceCapture.onFinalizedDraft = { [weak self] transcript in
            self?.insertVoiceDraft(transcript)
        }
        self.voiceConversation.onFinalizedTurn = { [weak self] transcript in
            self?.acceptVoiceConversationTurn(transcript)
                ?? .paused(message: "Local Factoryの会話を確認できませんでした")
        }
        if let startupNotice {
            presentNotice(startupNotice.message, kind: startupNotice.kind)
        }
        // 「おまかせ」 requests are consumed here, not by a view (2026-12-16).
        tellStoppedRuns()
        AutopilotRequests.shared.registerConsumer(self)
        consumePendingAutopilotRequest()
        Task { await configuredVoiceCapsules.refresh() }
        Task { await configuredVoiceEngine.refresh() }
    }
}
