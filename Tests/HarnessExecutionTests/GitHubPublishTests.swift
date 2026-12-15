import Foundation
import HarnessCore
import Testing

struct GitHubPublishTests {
    final class FakeRunner: GitHubCommandRunning, @unchecked Sendable {
        var responses: [String: BoundedCommandResult] = [:]
        private(set) var calls: [String] = []

        func run(executablePath: String, arguments: [String], currentDirectoryPath: String?) async throws -> BoundedCommandResult {
            let key = ([(executablePath as NSString).lastPathComponent] + arguments).joined(separator: " ")
            calls.append(key)
            if let exact = responses[key] { return exact }
            for (prefix, result) in responses where key.hasPrefix(prefix) { return result }
            return BoundedCommandResult(exitCode: 0, output: "", outputWasTruncated: false, duration: 0)
        }
    }

    private func result(_ code: Int32, _ output: String = "") -> BoundedCommandResult {
        BoundedCommandResult(exitCode: code, output: output, outputWasTruncated: false, duration: 0)
    }

    private func service(_ runner: FakeRunner) -> GitHubPublishService {
        GitHubPublishService(runner: runner, ghCandidates: ["/usr/bin/true"])
    }

    @Test func repositoryNameValidation() {
        #expect(GitHubPublishService.isValidRepositoryName("my-app_1.0"))
        #expect(!GitHubPublishService.isValidRepositoryName(""))
        #expect(!GitHubPublishService.isValidRepositoryName("a/b"))
        #expect(!GitHubPublishService.isValidRepositoryName(".."))
        #expect(!GitHubPublishService.isValidRepositoryName("name.git"))
        #expect(!GitHubPublishService.isValidRepositoryName("名前"))
    }

    @Test func secretFilesAreDetectedAndRedactionStripsUserinfo() {
        let found = GitHubPublishService.secretLikeFiles(in: ["Sources/App.swift", ".env", "keys/id_rsa", "cert.pem", ".env.example"])
        #expect(found == [".env", "keys/id_rsa", "cert.pem", ".env.example"])
        #expect(GitHubPublishService.redacted("https://user:secret@github.com/a/b.git") == "https://github.com/a/b.git")
        #expect(GitHubPublishService.webURL(fromRemote: "git@github.com:owner/repo.git") == "https://github.com/owner/repo")
    }

    @Test func createsRepositoryThroughGhWithoutTouchingTokens() async throws {
        let runner = FakeRunner()
        runner.responses["git rev-parse --verify HEAD"] = result(1)
        runner.responses["git ls-files"] = result(0, "Package.swift\nSources/App.swift\n")
        runner.responses["git config user.name"] = result(0, "Dev\n")
        runner.responses["git config user.email"] = result(0, "dev@example.com\n")
        runner.responses["git branch --show-current"] = result(0, "main\n")
        // First origin lookup fails (no remote); after gh create it succeeds.
        var originLookups = 0
        let counting = CountingOriginRunner(base: runner) { originLookups += 1; return originLookups }
        let outcome = try await GitHubPublishService(runner: counting, ghCandidates: ["/usr/bin/true"])
            .publish(GitHubPublishRequest(projectPath: "/tmp", repositoryName: "demo-app"))
        #expect(outcome.createdRepository)
        #expect(outcome.committedChanges)
        #expect(outcome.repositoryURL == "https://github.com/owner/demo-app")
        #expect(runner.calls.contains("true auth status"))
        #expect(runner.calls.contains("true repo create demo-app --private --source=. --remote=origin --push"))
        #expect(!runner.calls.contains { $0.contains("token") })
    }

    @Test func pushesToExistingGitHubOrigin() async throws {
        let runner = FakeRunner()
        runner.responses["git ls-files"] = result(0, "Package.swift\n")
        runner.responses["git branch --show-current"] = result(0, "main\n")
        runner.responses["git remote get-url origin"] = result(0, "git@github.com:owner/existing.git\n")
        let outcome = try await service(runner)
            .publish(GitHubPublishRequest(projectPath: "/tmp", repositoryName: "existing"))
        #expect(!outcome.createdRepository)
        #expect(runner.calls.contains("git push -u origin main"))
        #expect(!runner.calls.contains { $0.contains("repo create") })
    }

    @Test func refusesSecretFilesAndUnauthenticatedGh() async {
        let secretRunner = FakeRunner()
        secretRunner.responses["git ls-files"] = result(0, ".env\n")
        await #expect(throws: GitHubPublishError.secretFilesPresent([".env"])) {
            try await service(secretRunner).publish(GitHubPublishRequest(projectPath: "/tmp", repositoryName: "demo"))
        }

        let unauthed = FakeRunner()
        unauthed.responses["git ls-files"] = result(0, "Package.swift\n")
        unauthed.responses["git branch --show-current"] = result(0, "main\n")
        unauthed.responses["git remote get-url origin"] = result(2)
        unauthed.responses["true auth status"] = result(1)
        await #expect(throws: GitHubPublishError.ghNotAuthenticated) {
            try await service(unauthed).publish(GitHubPublishRequest(projectPath: "/tmp", repositoryName: "demo"))
        }
    }

    /// Wraps FakeRunner so `git remote get-url origin` fails once, then succeeds.
    final class CountingOriginRunner: GitHubCommandRunning, @unchecked Sendable {
        let base: FakeRunner
        let tick: () -> Int
        init(base: FakeRunner, tick: @escaping () -> Int) { self.base = base; self.tick = tick }
        func run(executablePath: String, arguments: [String], currentDirectoryPath: String?) async throws -> BoundedCommandResult {
            if arguments == ["remote", "get-url", "origin"] {
                if tick() == 1 {
                    return BoundedCommandResult(exitCode: 2, output: "", outputWasTruncated: false, duration: 0)
                }
                return BoundedCommandResult(exitCode: 0, output: "https://github.com/owner/demo-app.git\n", outputWasTruncated: false, duration: 0)
            }
            return try await base.run(executablePath: executablePath, arguments: arguments, currentDirectoryPath: currentDirectoryPath)
        }
    }
}

