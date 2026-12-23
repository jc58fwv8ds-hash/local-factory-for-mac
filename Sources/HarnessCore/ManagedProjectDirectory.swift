import Foundation

public protocol ManagedProjectDirectoryProviding: Sendable {
    /// Where `prepare` makes it. Asking changes nothing on the disk, so it can be shown before anything is decided.
    var location: URL? { get }
    func prepare() throws -> URL
}

public enum ManagedProjectDirectoryError: LocalizedError, Sendable {
    case unavailable

    public var errorDescription: String? {
        "Local Factoryのプロジェクト保管場所を準備できませんでした。"
    }
}

public struct ManagedProjectDirectory: ManagedProjectDirectoryProviding, Sendable {
    private let baseDirectory: URL?

    public init(baseDirectory: URL? = nil) {
        self.baseDirectory = baseDirectory
    }

    public var location: URL? {
        let supportDirectory = baseDirectory ?? FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first
        return supportDirectory?
            .appendingPathComponent("Harness", isDirectory: true)
            .appendingPathComponent("Projects", isDirectory: true)
            .standardizedFileURL
    }

    public func prepare() throws -> URL {
        guard let projectsDirectory = location else {
            throw ManagedProjectDirectoryError.unavailable
        }
        do {
            try FileManager.default.createDirectory(
                at: projectsDirectory,
                withIntermediateDirectories: true
            )
            return projectsDirectory
        } catch {
            throw ManagedProjectDirectoryError.unavailable
        }
    }
}
