import Foundation

/// The harness side of an investigation: it only *looks* — lists, reads, searches, parses
/// plists and crash reports, and runs a fixed allowlist of read-only system commands.
/// It contains no diagnosis logic; what the evidence means is the model's job.
/// Safety boundary: file access is jailed to `root` (symlinks resolved before the check),
/// credential-shaped files are refused, live system commands are off unless explicitly
/// enabled, every command is an allowlisted argv (never a shell string), and every
/// result is byte-capped with truncation stated in the text the model reads.
public struct ObservationRequest: Codable, Equatable, Sendable {
    public var kind: String
    public var path: String?
    public var pattern: String?
    public var startLine: Int?
    public var lineCount: Int?
    public var keyPath: String?
    public var name: String?
    public var minutes: Int?
    public var process: String?

    public init(kind: String, path: String? = nil, pattern: String? = nil, startLine: Int? = nil,
                lineCount: Int? = nil, keyPath: String? = nil, name: String? = nil,
                minutes: Int? = nil, process: String? = nil) {
        self.kind = kind; self.path = path; self.pattern = pattern; self.startLine = startLine
        self.lineCount = lineCount; self.keyPath = keyPath; self.name = name
        self.minutes = minutes; self.process = process
    }
}

public struct ObservationResult: Codable, Equatable, Sendable {
    public let kind: String
    public let ok: Bool
    public let text: String
    public let truncated: Bool
    public var bytes: Int { text.utf8.count }
}
