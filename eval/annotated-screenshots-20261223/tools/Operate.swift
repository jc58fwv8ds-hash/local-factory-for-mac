import XCTest

/// Works an app through its screen, one line of STEPS at a time, and writes what happened and the pictures to OUT.
final class Operate: XCTestCase {
    func testOperate() throws {
        continueAfterFailure = true
        let env = ProcessInfo.processInfo.environment
        let out = URL(fileURLWithPath: env["OUT"]!), lines = try String(contentsOfFile: env["STEPS"]!, encoding: .utf8).split(separator: "\n").map(String.init)
        var app = XCUIApplication(bundleIdentifier: env["APP"]!)
        var log = ""
        func say(_ t: String) { log += t + "\n"; try? log.write(to: out.appendingPathComponent("log.txt"), atomically: true, encoding: .utf8) }
        func matching(_ t: String) -> XCUIElementQuery {
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR identifier == %@ OR title == %@ OR placeholderValue == %@", t, t, t, t))
        }
        func containing(_ t: String) -> XCUIElementQuery {
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", t, t))
        }
        func first(_ t: String, _ n: Int = 0) -> XCUIElement? {
            for q in [matching(t), containing(t)] {
                _ = q.firstMatch.waitForExistence(timeout: 4)
                let hits = q.allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
                let ranked = hits.filter { [.button, .textField, .secureTextField, .cell, .switch].contains($0.elementType) } + hits
                var seen = Set<String>(), unique: [XCUIElement] = []
                for e in ranked { let k = "\(e.frame.midX.rounded())/\(e.frame.midY.rounded())"; if seen.insert(k).inserted { unique.append(e) } }
                let sorted = unique.sorted { $0.frame.minY < $1.frame.minY }
                if sorted.count > n { return sorted[n] }
            }
            return nil
        }
        for line in lines where !line.hasPrefix("#") {
            let p = line.split(separator: " ", maxSplits: 1).map(String.init), a = p.count > 1 ? p[1] : ""
            var r = "ok"
            switch p[0] {
            case "launch": app.launch()
            case "activate": app.activate()
            case "terminate": app.terminate()
            case "home": XCUIDevice.shared.press(.home)
            case "system": app = XCUIApplication(bundleIdentifier: a)
            case "tap", "press", "swipeleft":
                // "tap 水をあげた #1": the second one from the top
                let q = a.components(separatedBy: " #"), n = q.count > 1 ? Int(q[1]) ?? 0 : 0
                if let e = first(q[0], n) {
                    r = "ok \(e.elementType.rawValue) \(e.frame)"
                    if p[0] == "tap" { e.tap() } else if p[0] == "press" { e.press(forDuration: 1.2) } else { e.swipeLeft() }
                } else { r = "NOT FOUND" }
            case "tapat":
                let xy = a.split(separator: " ").compactMap { Double($0) }
                app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: xy[0], dy: xy[1])).tap()
            case "type": app.typeText(a.replacingOccurrences(of: "\\n", with: "\n"))
            case "clear": app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 30))
            case "slider":
                let s = app.sliders.firstMatch
                if s.waitForExistence(timeout: 3) { s.adjust(toNormalizedSliderPosition: Double(a)!); r = "value \(s.value ?? "")" } else { r = "NOT FOUND" }
            case "stepper":
                // "stepper + 3"
                let q = a.split(separator: " "), b = app.steppers.firstMatch.buttons.element(boundBy: q[0] == "+" ? 1 : 0)
                if b.waitForExistence(timeout: 3) { for _ in 0..<(Int(q[1]) ?? 1) { b.tap() } } else { r = "NOT FOUND" }
            case "scroll": a == "up" ? app.swipeDown() : app.swipeUp()
            case "wait": Thread.sleep(forTimeInterval: Double(a) ?? 1)
            case "expect": r = containing(a).firstMatch.waitForExistence(timeout: 5) ? "yes" : "NO"
            case "expectnot": Thread.sleep(forTimeInterval: 0.5); r = containing(a).firstMatch.exists ? "NO (it is there)" : "yes"
            case "shot": try XCUIScreen.main.screenshot().pngRepresentation.write(to: out.appendingPathComponent(a + ".png"))
            case "tree": try app.debugDescription.write(to: out.appendingPathComponent(a + ".txt"), atomically: true, encoding: .utf8)
            case "texts": r = app.staticTexts.allElementsBoundByIndex.filter(\.exists).sorted { $0.frame.minY < $1.frame.minY }.map(\.label).joined(separator: " | ")
            default: r = "UNKNOWN"
            }
            say("\(line)  →  \(r)")
        }
    }
}
