import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// 2026-12-24, 「植物ごとにメモを書けるようにして」: the planner saw file names only. It counted on a mode of `AddPlantSheet` that was not
/// there and left `Store.add` out of the plan; three runs ended with a memo field whose text went nowhere.
@MainActor
struct PlannerOutlineTests {
    private static let model = """
    @Model final class Plant {
        var name: String
        init(name: String) { self.name = name }
    }
    @Observable final class Store {
        func add(name: String, interval: Int) {
            let hidden = 1
        }
    }
    """
    private static let sheet = "struct AddSheet: View {\n    @State private var typed = \"\"\n    var body: some View { Text(typed) }\n}"

    @Test func thePlannerIsShownWhatTheCodeHasAndThatDataIsThere() throws {
        let folder = try CodeFolder(["App/Plant.swift": Self.model, "App/AddSheet.swift": Self.sheet, "AppTests/PlantTests.swift": "struct PlantTests { var made = 1 }"])
        let told = try #require(ProjectOutline.overview(projectRoot: folder.root))
        #expect(told.contains("App/Plant.swift:\n"))
        #expect(told.contains("func add(name: String, interval: Int)"))
        #expect(told.contains("struct AddSheet { var body: some View }"))
        for hidden in ["hidden", "typed", "PlantTests"] { #expect(!told.contains(hidden)) }
        #expect(told.contains("登録したデータがすでにあります(Plant)"))
    }

    @Test func withoutAStoredClassNothingIsSaidOfData() throws {
        let folder = try CodeFolder(["App/AddSheet.swift": Self.sheet])
        #expect(try #require(ProjectOutline.overview(projectRoot: folder.root)).contains("登録したデータ") == false)
    }

    /// 「全体の作り直しは書かないで」 would keep the start's own screen in a new app.
    @Test func anAppStillToBeMadeHasNoOutline() throws {
        let files = AppleAppStarterFiles.make(for: AppleAppScaffoldRequest(parentDirectoryPath: "/tmp", productName: "Plants", displayName: "植物"))
            .filter { $0.key.hasSuffix(".swift") }
        let new = try CodeFolder(files)
        #expect(ProjectOutline.overview(projectRoot: new.root) == nil)
        var made = files
        made["Plants/ContentView.swift"] = "struct ContentView: View { }"
        made["Plants/AddSheet.swift"] = Self.sheet
        let folder = try CodeFolder(made)
        let told = try #require(ProjectOutline.overview(projectRoot: folder.root))
        #expect(told.contains("Plants/AddSheet.swift") && !told.contains("RemoteSession"))
    }

    /// A file too long to fit is left out whole, so that 「これがすべてです」 stays true of those that are named.
    @Test func aFileThatDoesNotFitIsLeftOutWhole() throws {
        let long = "struct Long {\n" + (0..<400).map { "    var name\($0) = \($0)\n" }.joined() + "}"
        let folder = try CodeFolder(["App/ALong.swift": long, "App/AddSheet.swift": Self.sheet])
        let told = try #require(ProjectOutline.overview(projectRoot: folder.root))
        #expect(!told.contains("ALong.swift") && told.contains("AddSheet.swift"))
    }

    @Test func thePlansOwnRequestCarriesIt() async throws {
        actor Planner: ModelInferenceProvider {
            private(set) var asked = ""
            func events(for request: InferenceRequest) -> AsyncThrowingStream<String, Error> {
                asked = request.messages.last?.content ?? ""
                return AsyncThrowingStream { $0.yield(#"{"files":[{"path":"App/Plant.swift","instruction":"足す"}]}"#); $0.finish() }
            }
        }
        let folder = try CodeFolder(["App/Plant.swift": Self.model]), planner = Planner()
        let session = ArtifactPlanSession(rootPath: folder.root.path, model: .init(identifier: "scripted", displayName: "台本", runtime: .backburner),
                                          editor: ProjectFileEditor(), inferenceProvider: planner) { _ in }
        session.instruction = "メモを書けるようにして"
        session.generate(existingPaths: ["App/Plant.swift"])
        for _ in 0..<500 where session.isGenerating { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await planner.asked.contains("func add(name: String, interval: Int)"))
        #expect(await planner.asked.contains("登録したデータがすでにあります(Plant)"))
    }
}
