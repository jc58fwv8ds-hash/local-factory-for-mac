import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// A picture given for its look, on its way from the composer to the plan (2026-12-23: the plan got what was written on the page).
extension AutopilotConsumptionTests {
    /// The request as the run gets it.
    private func request(_ text: String, page: DrawnPage? = DrawnPage(), readable: Bool = true, answer: String? = nil) async throws -> (text: String, said: String, words: [String]) {
        let fixture = try Fixture(projects: [("本棚", "")], answer: answer)
        defer { fixture.close() }
        let project = try fixture.project("本棚"), root = try #require(project.sourceLocation)
        var pictures = AutopilotPictures(), words: [String] = []
        if let page {
            let drawn = try page.picture()
            words = drawn.lines.map(\.text)
            let descriptor = VisualAttachmentDescriptor(displayName: "工房のページ.png", format: .png, byteCount: drawn.data.count, pixelWidth: 2_880, pixelHeight: 1_800,
                                                        contentHash: VisualContentHash.sha256Hex(of: drawn.data), source: .filePicker)
            let read = VisualTextTranscript(attachmentID: descriptor.id, displayName: descriptor.displayName, lines: readable ? drawn.lines : [])
            pictures = AutopilotPictures(transcripts: ["読んだ文字: " + words.joined(separator: " ")],
                                         images: [try #require(InferenceImage(descriptor: descriptor, data: drawn.data, recognizedText: read))])
        }
        fixture.store.runAutopilot(text, in: project.id, root: root, pictures: pictures, splits: true)
        #expect(await fixture.waitFor { AutopilotRequests.shared.lastText[project.id] != nil })
        return (AutopilotRequests.shared.lastText[project.id] ?? "", fixture.messages(project.id).joined(separator: "\n"), words)
    }

    @Test func aPictureGivenForItsLookGoesAsMeasuredValues() async throws {
        let text = "このサイトのデザインの雰囲気を、このアプリに取り入れて。色、書体、余白だけ写して。機能は変えないで。"
        let run = try await request(text)
        #expect(run.text.hasPrefix(text) && run.text.contains("#F2EFE6") && LookOnlyCheck.isAsked(run.text))
        #expect(!run.text.contains("読んだ文字") && !run.text.contains("工房のページ") && !run.text.contains("利用者のメッセージ全体"))
        for words in run.words { #expect(!run.text.contains(words) && !run.said.contains(words)) }
        #expect(run.said.contains("・地の色: #F2EFE6"))
    }

    @Test func aLookAskedForWithSomethingElseIsNotHeldToTheLook() async throws {
        let run = try await request("この資料の配色をまねして、感想を書く欄も追加して")
        #expect(run.text.contains("#F2EFE6") && !LookOnlyCheck.isAsked(run.text))
    }

    @Test func aScreenshotOfTheAppIsReadAsBefore() async throws {
        let run = try await request("ここのボタンの形を丸から四角にして")
        #expect(run.text.contains("読んだ文字: " + (run.words.first ?? "")) && !run.text.contains("#F2EFE6"))
    }

    @Test func aPictureThatCannotBeMeasuredIsReadAsBefore() async throws {
        let run = try await request("このサイトのデザインの雰囲気を取り入れて", readable: false)
        #expect(run.text.contains("読んだ文字: " + (run.words.first ?? "")) && !run.said.contains("測りました"))
    }

    /// One look is one change of the same files: in parts, each part writes them again (2026-12-23, five requests out of one).
    @Test func aLookIsNotSplitIntoSeveralRequests() async throws {
        let parts = "[\"色を写す\", \"余白を写す\"]"
        let look = try await request("この資料のデザインの雰囲気を取り入れて。色と余白だけ写して。機能は変えないで。", answer: parts)
        #expect(!look.said.contains("件に分けました"))
        let several = try await request("この資料の配色をまねして。感想を書く欄も追加して。並べ替えも追加して。", answer: parts)
        #expect(several.said.contains("2 件に分けました"))
    }
}
