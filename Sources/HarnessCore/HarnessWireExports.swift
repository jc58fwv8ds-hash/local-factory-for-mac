/// `HarnessWire` holds the types shared with HarnessRemote (iOS): the agent/project wire protocol (`AgentWire`,
/// `AgentPairing`), the Computer-Use conversation (`AgentEntry` etc.) and `ConversationMessage` (2026-12-08). This
/// re-export keeps every existing `import HarnessCore` call site working unchanged.
@_exported import HarnessWire
