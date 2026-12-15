import Foundation

/// Publishing a Factory-made app to GitHub.
///
/// Authentication design (2026-12-15): Factory never stores, reads, or displays
/// credentials. Two delegated routes only:
///   1. New repository: the `gh` CLI creates it. Sign-in is done by the user
///      themselves (`gh auth login`, browser/device flow); `gh` keeps the
///      credential in the system keychain. Factory only checks the exit code
///      of `gh auth status` and never asks `gh` to print a token.
///   2. Existing `origin` remote: plain `git push`, authenticated by whatever
///      the user already configured (SSH key or git credential helper).
/// `GIT_TERMINAL_PROMPT=0` guarantees a missing credential fails fast with a
/// typed error instead of hanging on an invisible prompt, and any URL userinfo
/// is redacted before output reaches logs or the UI. Pushes are never forced.
public enum GitHubVisibility: String, Codable, Sendable {
    case `private`
    case `public`
}

public struct GitHubPublishRequest: Sendable {
    public let projectPath: String
    public let repositoryName: String
    public let visibility: GitHubVisibility
    /// Commit pending changes before pushing. When false, a dirty tree is an error.
    public let commitPendingChanges: Bool
    public let commitMessage: String

    public init(
        projectPath: String,
        repositoryName: String,
        visibility: GitHubVisibility = .private,
        commitPendingChanges: Bool = true,
        commitMessage: String = "Initial commit"
    ) {
        self.projectPath = projectPath
        self.repositoryName = repositoryName
        self.visibility = visibility
        self.commitPendingChanges = commitPendingChanges
        self.commitMessage = commitMessage
    }
}

public struct GitHubPublishResult: Equatable, Sendable {
    public let repositoryURL: String?
    public let branch: String
    public let createdRepository: Bool
    public let committedChanges: Bool
}

public enum GitHubPublishError: Error, Equatable, Sendable {
    case invalidRepositoryName(String)
    case projectNotFound(String)
    case gitUnavailable
    case gitIdentityMissing
    case dirtyWorkingTree
    case secretFilesPresent([String])
    case nonGitHubOrigin(String)
    case ghUnavailable
    case ghNotAuthenticated
    case commandFailed(String)
}

public protocol GitHubCommandRunning: Sendable {
    func run(executablePath: String, arguments: [String], currentDirectoryPath: String?) async throws -> BoundedCommandResult
}

public struct BoundedGitHubCommandRunner: GitHubCommandRunning {
    private let runner: BoundedCommandRunner

    public init(timeout: Duration = .seconds(300)) {
        self.runner = BoundedCommandRunner(timeout: timeout, maximumOutputBytes: 40_000)
    }

    public func run(executablePath: String, arguments: [String], currentDirectoryPath: String?) async throws -> BoundedCommandResult {
        try await runner.run(
            executableURL: URL(fileURLWithPath: executablePath),
            arguments: arguments,
            currentDirectoryURL: currentDirectoryPath.map { URL(fileURLWithPath: $0) },
            environment: ["GIT_TERMINAL_PROMPT": "0", "GH_PROMPT_DISABLED": "1", "NO_COLOR": "1"]
        )
    }
}

public struct GitHubPublishService: Sendable {
    private let runner: any GitHubCommandRunning
    private let gitPath: String
    private let ghCandidates: [String]

    public init(
        runner: any GitHubCommandRunning = BoundedGitHubCommandRunner(),
        gitPath: String = "/usr/bin/git",
        ghCandidates: [String] = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"]
    ) {
        self.runner = runner
        self.gitPath = gitPath
        self.ghCandidates = ghCandidates
    }

    public static func isValidRepositoryName(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= 100, name != ".", name != "..",
              !name.hasSuffix(".git") else { return false }
        return name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_") }
    }

    /// Names that must never be committed to a fresh repository.
    public static func secretLikeFiles(in paths: [String]) -> [String] {
        paths.filter { path in
            let base = (path as NSString).lastPathComponent.lowercased()
            if base == ".env" || base.hasPrefix(".env.") { return true }
            if base.hasPrefix("credentials") || base.hasPrefix("id_rsa") || base.hasPrefix("id_ed25519") { return true }
            if base.hasSuffix(".pem") || base.hasSuffix(".key") || base.hasSuffix(".p12") { return true }
            return false
        }
    }

    /// Strip `scheme://userinfo@` so a credential-bearing remote URL can never
    /// leak into logs, errors, or the UI.
    public static func redacted(_ text: String) -> String {
        text.replacingOccurrences(
            of: #"([a-zA-Z][a-zA-Z0-9+.-]*://)[^/@\s]+@"#,
            with: "$1",
            options: .regularExpression
        )
    }

    public func publish(_ request: GitHubPublishRequest) async throws -> GitHubPublishResult {
        guard Self.isValidRepositoryName(request.repositoryName) else {
            throw GitHubPublishError.invalidRepositoryName(request.repositoryName)
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: request.projectPath, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw GitHubPublishError.projectNotFound(request.projectPath)
        }
        guard FileManager.default.isExecutableFile(atPath: gitPath) else {
            throw GitHubPublishError.gitUnavailable
        }
        let root = request.projectPath

        if try await git(["rev-parse", "--is-inside-work-tree"], root: root).exitCode != 0 {
            try await requireGit(["init", "-b", "main"], root: root)
        }

        let tracked = try await requireGit(
            ["ls-files", "--cached", "--others", "--exclude-standard"], root: root
        ).output.split(separator: "\n").map(String.init)
        let secrets = Self.secretLikeFiles(in: tracked)
        guard secrets.isEmpty else { throw GitHubPublishError.secretFilesPresent(secrets) }

        let hasCommit = try await git(["rev-parse", "--verify", "HEAD"], root: root).exitCode == 0
        let dirty = !(try await requireGit(["status", "--porcelain"], root: root).output
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        var committed = false
        if !hasCommit || dirty {
            guard request.commitPendingChanges else { throw GitHubPublishError.dirtyWorkingTree }
            try await requireIdentity(root: root)
            try await requireGit(["add", "-A"], root: root)
            try await requireGit(["commit", "-m", request.commitMessage], root: root)
            committed = true
        }

        let branch = try await requireGit(["branch", "--show-current"], root: root).output
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveBranch = branch.isEmpty ? "main" : branch

        let origin = try await git(["remote", "get-url", "origin"], root: root)
        if origin.exitCode == 0 {
            let url = origin.output.trimmingCharacters(in: .whitespacesAndNewlines)
            guard url.contains("github.com") else {
                throw GitHubPublishError.nonGitHubOrigin(Self.redacted(url))
            }
            try await requireGit(["push", "-u", "origin", effectiveBranch], root: root)
            return GitHubPublishResult(
                repositoryURL: Self.webURL(fromRemote: url),
                branch: effectiveBranch,
                createdRepository: false,
                committedChanges: committed
            )
        }

        guard let gh = ghCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw GitHubPublishError.ghUnavailable
        }
        // Exit code only: never request or capture the token itself.
        let auth = try await runner.run(executablePath: gh, arguments: ["auth", "status"], currentDirectoryPath: root)
        guard auth.exitCode == 0 else { throw GitHubPublishError.ghNotAuthenticated }

        let create = try await runner.run(
            executablePath: gh,
            arguments: [
                "repo", "create", request.repositoryName,
                request.visibility == .private ? "--private" : "--public",
                "--source=.", "--remote=origin", "--push"
            ],
            currentDirectoryPath: root
        )
        guard create.exitCode == 0 else {
            throw GitHubPublishError.commandFailed(Self.redacted(create.output))
        }
        let createdOrigin = try await git(["remote", "get-url", "origin"], root: root)
        let url = createdOrigin.exitCode == 0
            ? Self.webURL(fromRemote: createdOrigin.output.trimmingCharacters(in: .whitespacesAndNewlines))
            : nil
        return GitHubPublishResult(
            repositoryURL: url,
            branch: effectiveBranch,
            createdRepository: true,
            committedChanges: committed
        )
    }

    public static func webURL(fromRemote remote: String) -> String? {
        var value = redacted(remote.trimmingCharacters(in: .whitespacesAndNewlines))
        if value.hasSuffix(".git") { value = String(value.dropLast(4)) }
        if value.hasPrefix("git@github.com:") {
            return "https://github.com/" + value.dropFirst("git@github.com:".count)
        }
        if value.hasPrefix("ssh://git@github.com/") {
            return "https://github.com/" + value.dropFirst("ssh://git@github.com/".count)
        }
        if value.hasPrefix("https://github.com/") { return value }
        return nil
    }

    private func requireIdentity(root: String) async throws {
        let name = try await git(["config", "user.name"], root: root)
        let email = try await git(["config", "user.email"], root: root)
        let missing = [name, email].contains {
            $0.exitCode != 0 || $0.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !missing else { throw GitHubPublishError.gitIdentityMissing }
    }

    private func git(_ arguments: [String], root: String) async throws -> BoundedCommandResult {
        try await runner.run(executablePath: gitPath, arguments: arguments, currentDirectoryPath: root)
    }

    @discardableResult
    private func requireGit(_ arguments: [String], root: String) async throws -> BoundedCommandResult {
        let result = try await git(arguments, root: root)
        guard result.exitCode == 0 else {
            throw GitHubPublishError.commandFailed(Self.redacted(result.output))
        }
        return result
    }
}
