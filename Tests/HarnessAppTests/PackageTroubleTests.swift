import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// 2026-12-24: a project with a package whose address is gone cannot be built, whatever its code says. All that was told was that
/// the kind of cause could not be made out.
@Suite struct PackageTroubleTests {
    /// As Xcode 27 wrote it, with a shorter folder.
    static let output = """
    xcodebuild: error: Could not resolve package dependencies:
      Git command 'git -C /tmp/org.swift.swiftpm/repositories/plant-tips-252a05b4 config --get remote.origin.url' failed: fatal: cannot change to '/tmp/org.swift.swiftpm/repositories/plant-tips-252a05b4': No such file or directory
    """
    static let project = """
    IPHONEOS_DEPLOYMENT_TARGET = 18.0; /* First.swift */ /* Second.swift */
    isa = XCRemoteSwiftPackageReference;
    repositoryURL = "https://git.plant-tips.invalid/plant-tips.git";
    """
    private static let other = "repositoryURL = \"git@example.com:tools/charts\";"

    @Test func theFailureIsNotTheCodes() {
        let assessment = ValidationFailureClassifier.classify(report: report(Self.output), analysis: nil)
        #expect(assessment.domain == .dependency)
        #expect(!assessment.permitsCodeChanges)
    }

    /// The same first words before a mistake in the project's own manifest, which is there to be repaired.
    @Test func aMistakeInTheManifestIsAnother() {
        let assessment = ValidationFailureClassifier.classify(
            report: report("error: Could not resolve package dependencies:\n  Package.swift:7:12: error: expected ',' separator"), analysis: nil)
        #expect(assessment.domain != .dependency)
    }

    @Test func thePackageAndItsAddressAreNamed() throws {
        let folder = try CodeFolder([:], project: Self.project + Self.other)
        let reason = try #require(PackageTrouble.reason(output: Self.output, rootURL: folder.root))
        #expect(reason.hasPrefix("外部パッケージ「plant-tips」(https://git.plant-tips.invalid/plant-tips.git)を取ってこられない"))
        #expect(!reason.contains("charts"))
        // Not named by the error: any of them.
        #expect(PackageTrouble.reason(output: "failed to clone repository", rootURL: folder.root)?.contains("のどれかを") == true)
        #expect(PackageTrouble.packages(under: folder.root).map(\.name) == ["charts", "plant-tips"])
    }

    @Test func aPackageOfAManifest() throws {
        let folder = try CodeFolder(["Package.swift": ".package(url: \"https://example.com/a/Kit.git\", from: \"1.0.0\"), .package(path: \"../Mine\")"], project: "")
        #expect(PackageTrouble.packages(under: folder.root).map(\.name) == ["Kit"])
        #expect(try PackageTrouble.reason(output: Self.output, rootURL: CodeFolder([:]).root) == nil)
    }

    @Test func aRequestAboutThePackages() throws {
        let folder = try CodeFolder([:], project: Self.project)
        #expect(PackageTrouble.isSubject(of: "plant-tips を外して", rootURL: folder.root))
        #expect(PackageTrouble.isSubject(of: "使っていないパッケージを消して", rootURL: folder.root))
        #expect(!PackageTrouble.isSubject(of: "植物ごとにメモを書けるようにして", rootURL: folder.root))
    }

    /// Nothing is written on a project that cannot be built; the request waits, and the words say for what.
    @MainActor @Test func aRequestIsNotBegunOnIt() async throws {
        let run = try await ScriptedRun(written: ["First.swift": ["let first = 2\n"]], checked: ["OK"], failingFirst: true, failingWith: Self.output,
                                        project: Self.project, instruction: "植物ごとにメモを書けるようにして。")
        #expect(run.good == false)
        #expect(run.closed == true)
        #expect(run.text("First.swift") == run.first)
        #expect(await run.model.instructions(for: "First.swift").isEmpty)
        let last = try #require(run.reports.last)
        #expect(last.contains("「plant-tips」"))
        #expect(last.contains("まだ始めていません"))
        #expect(last.contains("「続けて」と書けば"))
        #expect(!last.contains("できました"))
    }

    @MainActor @Test func aRequestAboutItIsBegun() async throws {
        let run = try await ScriptedRun(steps: 1, written: ["First.swift": ["<<<<<<< いま\nlet first = 1\n=======\nlet first = 2\n>>>>>>> 変更後"]], checked: ["OK"],
                                        failingFirst: true, failingWith: Self.output, project: Self.project, instruction: "plant-tips のパッケージを使わないようにして。")
        #expect(run.text("First.swift").contains("let first = 2"))
        #expect(run.good == true)
    }

    /// Gone only after the files were written: they stay, and the end says what could not be checked, and why.
    @MainActor @Test func goneAfterTheFilesWereWritten() async throws {
        let run = try await ScriptedRun(steps: 1, written: ["First.swift": ["<<<<<<< いま\nlet first = 1\n=======\nlet first = 2\n>>>>>>> 変更後"]], checked: ["OK"],
                                        failingAfter: true, failingWith: Self.output, project: Self.project)
        #expect(run.text("First.swift").contains("let first = 2"))
        let last = try #require(run.reports.last)
        #expect(last.contains("未検証: 外部パッケージ「plant-tips」"))
        #expect(!last.contains("。。"))
        #expect(!last.contains("できました"))
    }

    private func report(_ output: String) -> ProjectValidationReport {
        .init(startedAt: .now, finishedAt: .now, checks: [ProjectValidationCheck(kind: .xcodeBuild, succeeded: false, exitCode: 74, output: output, outputWasTruncated: false, duration: 1)])
    }
}
