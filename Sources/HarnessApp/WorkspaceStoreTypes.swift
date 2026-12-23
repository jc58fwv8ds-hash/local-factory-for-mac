import Foundation
import HarnessCore
import HarnessExecution
import Observation

/// Small value types used by WorkspaceStore (split out to stay within the architecture line limit).
enum StudioSection: String, CaseIterable, Identifiable {
    case home = "ホーム"
    case projects = "プロジェクト"
    case apps = "アプリ"
    case models = "AIモデル"
    case voices = "声", agent = "リモート", training = "学習"
    case developer = "開発"
    case images = "画像", film = "動画", agents = "エージェント", settings = "設定"

    var id: String { rawValue }
}

struct WorkspaceNotice: Identifiable, Equatable {
    enum Kind: Equatable {
        case success
        case information
        case error
    }

    let id = UUID()
    let message: String
    let kind: Kind
}

enum GenerationPhase: Equatable {
    case idle
    case preparingSource
    case generating
    case revisingResponse
}

