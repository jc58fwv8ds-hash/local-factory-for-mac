/// `HarnessWire` holds types that need to stay iOS-compatible: the Computer-Use conversation (`AgentEntry` etc.),
/// `ConversationMessage` and visual-attachment metadata (2026-12-08; HarnessRemote, the iOS app this was first
/// shared with, was removed 2026-12-26 — these types stayed because the Mac app's own local features use them
/// too). This re-export keeps every existing `import HarnessCore` call site working unchanged.
@_exported import HarnessWire
