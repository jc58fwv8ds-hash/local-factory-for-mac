import AppKit
import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// A page drawn for a test, with the places of its words as text recognition would give them.
struct DrawnPage {
    var size = CGSize(width: 1440, height: 900)
    var ground = "#F2EFE6", text = "#1C2B22", font = "HiraginoSans-W3", headingFont = "HiraginoSans-W3"
    var card: (face: String, line: String?, width: Double, radius: Double, shadow: Bool)? = ("#FFFFFF", "#3E6B52", 2, 18, false)
    var button: (face: String, text: String, radius: Double)? = ("#21543B", "#FFFFFF", 10)
    var accent: String? = "#E2671F"
    var isCentered = false

    func picture() throws -> (data: Data, lines: [VisualRecognizedLine]) {
        let scale = 2.0, (width, height) = (Int(size.width * scale), Int(size.height * scale))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        let before = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        defer { NSGraphicsContext.current = before }
        color(ground).setFill()
        CGRect(origin: .zero, size: size).fill()
        var lines: [VisualRecognizedLine] = []
        func write(_ words: String, _ x: Double, _ y: Double, _ points: Double, _ font: String, _ hex: String, within: Double? = nil) throws {
            let attributes: [NSAttributedString.Key: Any] = [.font: try #require(NSFont(name: font, size: points)), .foregroundColor: color(hex)]
            let drawn = (words as NSString).size(withAttributes: attributes)
            let left = within.map { x + ($0 - drawn.width) / 2 } ?? x
            (words as NSString).draw(at: CGPoint(x: left, y: y), withAttributes: attributes)
            lines.append(VisualRecognizedLine(text: words, confidence: 1, bounds: VisualNormalizedRect(
                x: left / size.width, y: 1 - (y + drawn.height) / size.height, width: drawn.width / size.width, height: drawn.height / size.height)))
        }
        let whole: Double? = isCentered ? Double(size.width) : nil, left = isCentered ? 0 : 90.0
        try write("海辺の工房だより", left, 60, 44, headingFont, text, within: whole)
        try write("木の器と布の小物を毎月すこしずつ作っています", left, 140, 20, font, text, within: whole)
        try write("工房は駅から歩いて五分の川沿いにあります", left, 180, 20, font, text, within: whole)
        if let button {
            let box = CGRect(x: isCentered ? 610 : 90, y: 240, width: 220, height: 56)
            color(button.face).setFill()
            NSBezierPath(roundedRect: box, xRadius: button.radius, yRadius: button.radius).fill()
            try write("見学する", box.minX, 254, 20, font, button.text, within: Double(box.width))
        }
        if let accent { color(accent).setFill(); CGRect(x: 1200, y: 60, width: 120, height: 60).fill() }
        for index in 0..<3 {
            let box = CGRect(x: 90 + Double(index) * 430, y: 380, width: 390, height: 300)
            if let card {
                NSGraphicsContext.saveGraphicsState()
                if card.shadow { context.setShadow(offset: CGSize(width: 0, height: -12), blur: 48, color: NSColor.black.withAlphaComponent(0.3).cgColor) }
                color(card.face).setFill()
                let path = NSBezierPath(roundedRect: box.insetBy(dx: card.width / 2, dy: card.width / 2), xRadius: card.radius, yRadius: card.radius)
                path.fill()
                NSGraphicsContext.restoreGraphicsState()
                if let line = card.line { color(line).setStroke(); path.lineWidth = card.width; path.stroke() }
            }
            let (inside, room): (Double, Double?) = isCentered ? (box.minX, box.width) : (box.minX + 30, nil)
            try write("今月の器", inside, box.minY + 30, 28, headingFont, text, within: room)
            try write("栗の木を削った浅い鉢です", inside, box.minY + 90, 20, font, text, within: room)
            try write("汁気のない料理に合います", inside, box.minY + 130, 20, font, text, within: room)
        }
        let image = try #require(context.makeImage())
        return (try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])), lines)
    }

    private func color(_ hex: String) -> NSColor {
        let value = Int(hex.dropFirst(), radix: 16) ?? 0
        return NSColor(srgbRed: Double(value >> 16) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255, alpha: 1)
    }
}

/// 2026-12-23: 「このサイトのデザインの雰囲気を、このアプリに取り入れて」. The model that sees told what was written on the page; every value in the
/// plan was made up.
struct DesignTasteTests {
    private func measured(_ page: DrawnPage) throws -> DesignTaste {
        let picture = try page.picture()
        return try #require(DesignTaste.measure(data: picture.data, lines: picture.lines))
    }

    @Test func theValuesOfAPageAreMeasured() throws {
        let taste = try measured(DrawnPage())
        #expect(taste.ground.hex == "#F2EFE6")
        #expect(taste.text?.hex == "#1C2B22")
        let frame = try #require(taste.frame), block = try #require(taste.block)
        #expect(frame.face.hex == "#FFFFFF" && frame.line?.hex == "#3E6B52" && !frame.hasShadow)
        #expect(abs(frame.lineWidth - 2) <= 0.5 && abs(frame.radius - 18) <= 2)
        #expect(block.face.hex == "#21543B" && block.text.hex == "#FFFFFF" && abs(block.radiusShare - 10.0 / 56) < 0.04)
        #expect(taste.accent?.hex == "#E2671F")
        #expect(taste.letters == TasteLetters(isSerif: false, isHeadingBold: false, isBodyBold: false))
        #expect(taste.isCentered == false)
    }

    @Test func anotherPageGivesOtherRules() throws {
        let taste = try measured(DrawnPage(ground: "#17191F", text: "#ECEAE4", font: "HiraMinProN-W3", headingFont: "HiraMinProN-W6",
                                           card: ("#23262E", nil, 0, 0, true), button: ("#D9B44A", "#17191F", 28), accent: nil, isCentered: true))
        #expect(taste.ground.hex == "#17191F" && taste.text?.hex == "#ECEAE4")
        #expect(taste.letters?.isSerif == true && taste.letters?.isHeadingBold == true && taste.letters?.isBodyBold == false)
        #expect(taste.frame?.line == nil && (taste.frame?.radius ?? 9) < 1.5)
        #expect(taste.block?.radiusShare ?? 0 > 0.4)
        #expect(taste.accent == nil && taste.isCentered == true)
        let rules = taste.rules.joined(separator: "\n")
        #expect(rules.contains("明朝体。見出しは太字、本文は普通の太さ") && rules.contains("線なし") && rules.contains("両端が半円") && rules.contains("中央揃え"))
        #expect(!rules.contains("差し色"))
    }

    /// Bold everywhere: no thinner text on the page to tell it by.
    @Test(arguments: [("HiraginoSans-W6", "HiraginoSans-W6", true, true), ("HiraginoSans-W3", "HiraginoSans-W6", true, false), ("HiraMinProN-W3", "HiraMinProN-W3", false, false)])
    func theThicknessOfTheLettersIsMeasured(_ body: String, _ heading: String, _ isHeadingBold: Bool, _ isBodyBold: Bool) throws {
        let letters = try #require(try measured(DrawnPage(font: body, headingFont: heading)).letters)
        #expect(letters == TasteLetters(isSerif: body.contains("Min"), isHeadingBold: isHeadingBold, isBodyBold: isBodyBold))
    }

    @Test func aPictureWithoutWordsOrAnEvenGroundGivesNoRules() throws {
        let page = try DrawnPage().picture()
        #expect(DesignTaste.measure(data: page.data, lines: []) == nil)
        #expect(DesignTaste.measure(data: Data("no picture".utf8), lines: page.lines) == nil)
        #expect(DesignTaste.measure([]) == nil)
    }

    @Test func severalPagesMakeOneTaste() throws {
        let cover = try measured(DrawnPage(ground: "#8A3B2E", card: nil, button: nil))
        let plain = try measured(DrawnPage(card: nil, accent: nil)), framed = try measured(DrawnPage(button: nil))
        let taste = try #require(DesignTaste.merged([cover, plain, framed]))
        #expect(taste.ground.hex == "#F2EFE6")
        #expect(taste.frame == framed.frame && taste.block == plain.block && taste.accent == framed.accent)
    }

    @Test(arguments: [
        "このサイトのデザインの雰囲気を、このアプリに取り入れて。機能は変えないで。", "この資料の配色をまねして", "このページみたいなデザインにして", "この画像のデザインを参考に、一覧を作り直して",
        "こういうテイストに寄せて", "このポスターっぽい見た目にしたい", "参考にして、同じ雰囲気の画面にして",
    ])
    func aPictureGivenForItsLook(_ request: String) { #expect(DesignTaste.isAsked(request)) }

    @Test(arguments: [
        "ここのボタンの形を丸から四角にして", "この部分の枠を白にして。今は灰色になってる。", "ここの文字を矢印の所に動かして", "デザインが崩れているので直して", "一覧の見た目を整えて",
        "この画面を明るい雰囲気にして", "写真を追加できるようにして", "この画像をアイコンに使って", "サイトを開くボタンを付けて", "ページの切り替えが遅いので直して",
    ])
    func aScreenshotOfTheAppItself(_ request: String) { #expect(!DesignTaste.isAsked(request)) }

    @Test func theRequestCarriesValuesAndNoWordsOfThePicture() throws {
        let page = try DrawnPage().picture()
        let request = try #require(DesignTaste.measure([page])).request(usesSwiftUI: true)
        for value in ["#F2EFE6", "#1C2B22", "#3E6B52", "#21543B", "#E2671F", ".lookScreen()", ".lookCard()", ".lookButton()", ".lookTag()"] { #expect(request.contains(value)) }
        for line in page.lines { #expect(!request.contains(line.text)) }
        // The plan's writer is shown no more than this of a request, and the person's own words come before it.
        #expect(request.count < ArtifactCreationPlan.maximumInstructionCharacters - 1_000)
    }

    @Test func whatWasNotMeasuredIsNotMadeUp() throws {
        let taste = try measured(DrawnPage(card: nil, button: nil, accent: nil))
        let request = taste.request(usesSwiftUI: true)
        for part in ["lookCard", "lookTag", "lookRow", "Look.accent", "差し色", "角の丸み"] { #expect(!request.contains(part), "\(part)") }
        // A button there must be: in the page's own two colours, not the system's blue.
        #expect(taste.lookFile.contains("static let main = Color(red: 0.110, green: 0.169, blue: 0.133) // #1C2B22"))
        #expect(taste.lookFile.contains("static let onMain = Color(red: 0.949, green: 0.937, blue: 0.902) // #F2EFE6"))
        #expect(!taste.request(usesSwiftUI: false).contains("Look.swift"))
    }

    /// `lookScreen()` sets the text's colour for all that is inside, a filled button's words too (seen in the simulator, 2026-12-24).
    @Test func theWordsOnAButtonHaveTheirOwnColour() throws {
        for page in [DrawnPage(), DrawnPage(button: nil)] {
            let file = try measured(page).lookFile, start = try #require(file.range(of: "func lookButton()")).upperBound
            #expect(file[start...].components(separatedBy: "\n    }").first?.contains(".foregroundStyle(Look.onMain)") == true)
        }
    }

    /// Given to a writer as it is, so it must be Swift; what an iPhone shows of it was looked at in the simulator.
    @Test func theLookFileIsReadBySwift() throws {
        let pages = [DrawnPage(), DrawnPage(size: CGSize(width: 1440, height: 1700), font: "HiraMinProN-W3", headingFont: "HiraMinProN-W6", card: ("#FFFFFF", nil, 0, 0, true)), DrawnPage(card: nil, button: nil, accent: nil)]
        for page in pages {
            let look = try measured(page).lookFile
            let (status, said) = try Self.swiftc(look, ["-typecheck"])
            #expect(status == 0, "\(said)")
            // What stands in `#if os(iOS)` is read for an iPhone only.
            let (phone, saidThere) = try Self.swiftc(look, ["-typecheck", "-target", "arm64-apple-ios17.0-simulator"], sdk: "iphonesimulator")
            #expect(phone == 0, "\(saidThere)")
        }
    }

    /// The row's own file and the list around it both put the card on, and a frame stood in a frame (seen in a real run, 2026-12-24).
    @Test func aCardInACardIsOneFrame() throws {
        let sizes = """
        import AppKit
        @main struct Sizes {
            @MainActor static func size(_ view: some View) -> CGSize { NSHostingView(rootView: view).fittingSize }
            @MainActor static func main() {
                print(size(Text("行")) == size(Text("行").lookCard()), size(Text("行").lookCard()) == size(Text("行").lookCard().lookCard()), size(HStack { Text("行").lookCard() }.lookCard()) == size(Text("行").lookCard()))
            }
        }
        """
        let program = FileManager.default.temporaryDirectory.appendingPathComponent("card-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: program) }
        let (status, said) = try Self.swiftc(try measured(DrawnPage()).lookFile + "\n" + sizes, ["-parse-as-library", "-o", program.path])
        try #require(status == 0, "\(said)")
        #expect(try Self.output(of: program, []).1 == "false true true\n")
    }

    /// The system keeps a screen's title 16 points from the edge; with a wider margin the cards stood 16 points further in than it.
    @Test func theTitleStandsInLineWithTheRest() throws {
        let wide = try measured(DrawnPage(size: CGSize(width: 1440, height: 1700))), usual = try measured(DrawnPage())
        #expect(wide.sideMargin > 16 && wide.lookFile.contains("indent.firstLineHeadIndent = Look.margin - 16") && wide.lookFile.contains(".paragraphStyle: indent]"))
        #expect(usual.sideMargin == 16 && !usual.lookFile.contains("indent"))
    }

    /// Reads one Swift text with the compiler.
    private static func swiftc(_ text: String, _ options: [String], sdk: String = "macosx") throws -> (Int32, String) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Look-\(UUID().uuidString).swift")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(text.utf8).write(to: file)
        return try output(of: URL(fileURLWithPath: "/usr/bin/xcrun"), ["-sdk", sdk, "swiftc", "-swift-version", "6"] + options + [file.path])
    }

    private static func output(of program: URL, _ arguments: [String]) throws -> (Int32, String) {
        let process = Process(), pipe = Pipe()
        (process.executableURL, process.arguments, process.standardOutput, process.standardError) = (program, arguments, pipe, pipe)
        try process.run()
        let said = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, said)
    }

    @Test func theLookFileIsForAnIPhoneAppInSwiftUIOnly() throws {
        let taste = try measured(DrawnPage()), root = FileManager.default.temporaryDirectory.appendingPathComponent("taste-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("App.xcodeproj"), withIntermediateDirectories: true)
        try Data("import SwiftUI\n".utf8).write(to: root.appendingPathComponent("Screen.swift"))
        #expect(!taste.request(projectAt: root).contains("Look.swift"))
        try Data("IPHONEOS_DEPLOYMENT_TARGET = 18.0;".utf8).write(to: root.appendingPathComponent("App.xcodeproj/project.pbxproj"))
        #expect(taste.request(projectAt: root).contains("Look.swift"))
    }
}
