import AppKit
import ApplicationServices
import Foundation
import HarnessCore

/// Computer Use stage 1 on the real Mac (2026-10-18): the frontmost app other than Local Factory is read through the
/// accessibility API and numbered; the agent's action is done on the element with that number. Needs the user's
/// accessibility permission (granted by the user in System Settings; this app never changes it).
final class AccessibilityComputerUse: ComputerUseControlling, @unchecked Sendable {
    enum Failure: LocalizedError {
        case permission, noApplication, appNotFound(String), element(Int), action(String)
        var errorDescription: String? {
            switch self {
            case .permission: "画面操作には macOS のアクセシビリティの許可が必要です(システム設定でご自身で有効にしてください)"
            case .noApplication: "操作するアプリが前面にありません"
            case .appNotFound(let name): "「\(name)」というアプリが見つかりません"
            case .element(let id): "部品 [\(id)] は画面から消えています"
            case .action(let detail): detail
            }
        }
    }

    private let lock = NSLock()
    private var elementsByID: [Int: AXUIElement] = [:]
    private var target: NSRunningApplication?
    private var windowFrame: CGRect?

    /// Brings a running app to the front and makes it the one to operate (the self-test's --target).
    @MainActor
    func focus(on app: NSRunningApplication) {
        app.activate()
        lock.withLock { target = app }
    }

    func observe() async throws -> ComputerUseObservation {
        guard AXIsProcessTrusted() else { throw Failure.permission }
        // The lock screen (2026-11-04: asked from the iPhone with the lid just opened, the model took it for a login page and
        // tried keys and apps). Web search still works; nothing on the screen can be operated.
        if await MainActor.run(body: { Self.isLocked }) {
            return ComputerUseObservation(application: "(Mac の画面がロック中。検索はできるが、アプリやブラウザは操作できない)", window: "", elements: [])
        }
        let app = await MainActor.run { () -> NSRunningApplication? in
            let own = Bundle.main.bundleIdentifier
            if let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier != own { return front }
            return lock.withLock { target }
        }
        // Nothing to operate yet (the request was typed into Local Factory itself, 2026-11-02 agent screen): the model starts
        // by opening an app or a page.
        guard let app else { return ComputerUseObservation(application: "(操作中のアプリなし)", window: "", elements: []) }
        lock.withLock { target = app }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        let window = string(focusedWindow(root) ?? root, kAXTitleAttribute)
        var found: [(AXUIElement, ComputerUseElement)] = []
        var queue: [(AXUIElement, Int)] = [(focusedWindow(root) ?? root, 0)]
        var index = 0
        while index < queue.count, found.count < 150 {
            let (element, depth) = queue[index]; index += 1
            let role = string(element, kAXRoleAttribute)
            let label = [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute]
                .map { string(element, $0) }.first { !$0.isEmpty } ?? ""
            let useful = ["AXButton", "AXTextField", "AXTextArea", "AXSecureTextField", "AXCheckBox", "AXRadioButton",
                          "AXPopUpButton", "AXMenuButton", "AXLink", "AXTab", "AXCell", "AXRow", "AXComboBox",
                          "AXSearchField", "AXStaticText"].contains(role)
            if useful, !(role == "AXStaticText" && label.isEmpty && string(element, kAXValueAttribute).isEmpty) {
                let value = role == "AXSecureTextField" ? "" : string(element, kAXValueAttribute)
                let id = found.count + 1
                found.append((element, .init(id: id, role: role, label: label.isEmpty ? value.prefix(60).description : label,
                                             value: role == "AXStaticText" ? "" : value, enabled: bool(element, kAXEnabledAttribute) ?? true)))
            }
            guard depth < 10 else { continue }
            queue.append(contentsOf: children(element).prefix(80).map { ($0, depth + 1) })
        }
        lock.withLock { elementsByID = Dictionary(uniqueKeysWithValues: found.map { ($0.1.id, $0.0) }) }
        // Too few elements to act on (a game, a canvas, a web view without accessibility): add the window's picture.
        let actionable = found.filter { $0.1.role != "AXStaticText" }.count
        var screenshot: Data?
        if actionable < 5, let capture = await ComputerUseScreenshot.capture(processIdentifier: app.processIdentifier) {
            screenshot = capture.png
            lock.withLock { windowFrame = capture.frame }
        }
        return ComputerUseObservation(application: app.localizedName ?? "アプリ", window: window, elements: found.map(\.1),
                                      screenshot: screenshot)
    }

    func perform(_ action: ComputerUseAction, in observation: ComputerUseObservation) async throws -> String {
        let note = try await act(action)
        try? await Task.sleep(for: .milliseconds(800))   // let the app redraw before the next look
        return note
    }

    /// True while the login window is in front: the screen is locked or nobody has logged in.
    @MainActor static var isLocked: Bool { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.loginwindow" }

    private func act(_ action: ComputerUseAction) async throws -> String {
        if await MainActor.run(body: { Self.isLocked }) {
            throw Failure.action("Mac の画面がロックされているので操作できません。ロックを解除してから頼み直してください")
        }
        switch action {
        case .openApplication(let name):
            let url = try await MainActor.run { () throws -> URL in try Self.applicationURL(named: name) }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            let app = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            lock.withLock { target = app }
            try? await Task.sleep(for: .milliseconds(1200))
            return "開いた"
        case .press(let id):
            let element = try self.element(id)
            guard AXUIElementPerformAction(element, kAXPressAction as CFString) == .success else {
                throw Failure.action("[\(id)] は押せませんでした")
            }
            return "押した"
        case .type(let id, let text):
            let element = try self.element(id)
            AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            if AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, text as CFString) != .success {
                typeCharacters(text)
            }
            return "入力した"
        case .menu(let path):
            guard let app = lock.withLock({ target }) else { throw Failure.noApplication }
            var current: AXUIElement? = attribute(AXUIElementCreateApplication(app.processIdentifier), kAXMenuBarAttribute)
            for (depth, title) in path.enumerated() {
                let items = children(current).flatMap { item in string(item, kAXRoleAttribute) == "AXMenu" ? children(item) : [item] }
                guard let item = items.first(where: { string($0, kAXTitleAttribute).localizedCaseInsensitiveCompare(title) == .orderedSame }) else {
                    throw Failure.action("メニュー「\(title)」が見つかりません")
                }
                AXUIElementPerformAction(item, kAXPressAction as CFString)
                if depth < path.count - 1 { try? await Task.sleep(for: .milliseconds(300)) }
                current = item
            }
            return "選んだ"
        case .key(let key):
            try press(key: key)
            return "押した"
        case .click(let x, let y, _):
            guard let frame = lock.withLock({ windowFrame }) else { throw Failure.action("ウィンドウの位置が分かりません") }
            let point = CGPoint(x: frame.minX + x * frame.width, y: frame.minY + y * frame.height)
            // Ground the guessed point first (OpenSky boundary, 2026-12-15): when accessibility knows a pressable
            // element exactly there, press that verified element instead of clicking raw coordinates. The raw
            // click remains only for places accessibility cannot see, and only after the user's approval.
            if let element = pressableElement(at: point) {
                AXUIElementPerformAction(element, kAXPressAction as CFString)
                return "押した"
            }
            ComputerUseScreenshot.click(at: point)
            return "押した"
        case .write(let text):
            typeCharacters(text)
            return "書いた"
        case .openURL(let text):
            // Safari, whatever the default browser is (the user asked for Safari, 2026-11-02); the risk check allowed http(s) only.
            guard let url = URL(string: text) else { throw Failure.action("URL を読めません") }
            let safari = try await MainActor.run { () throws -> URL in try Self.applicationURL(named: "Safari") }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            let app = try await NSWorkspace.shared.open([url], withApplicationAt: safari, configuration: configuration)
            lock.withLock { target = app }
            try? await Task.sleep(for: .milliseconds(2500))   // the page loads
            return "開いた"
        case .done, .askUser, .search:
            return ""
        }
    }

    // MARK: helpers

    /// An app by its file name ("Notes"), the name shown in the user's language ("メモ") or its bundle id (2026-10-18: the
    /// model asked for 「メモ」 and only Notes.app exists on disk).
    @MainActor
    static func applicationURL(named name: String) throws -> URL {
        let wanted = name.replacingOccurrences(of: ".app", with: "").trimmingCharacters(in: .whitespaces)
        if wanted.contains("."), let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: wanted) { return url }
        let folders = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities",
                       NSHomeDirectory() + "/Applications"]
        for folder in folders {
            let apps = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".app") }
            for app in apps {
                let path = folder + "/" + app
                let names = [String(app.dropLast(4)), FileManager.default.displayName(atPath: path)
                    .replacingOccurrences(of: ".app", with: "")] + localizedNames(ofAppAt: path)
                if names.contains(where: { $0.compare(wanted, options: [.caseInsensitive, .widthInsensitive]) == .orderedSame }) {
                    return URL(fileURLWithPath: path)
                }
            }
        }
        throw Failure.appNotFound(name)
    }

    /// The app's display names in every language it ships (InfoPlist.loctable, or <lang>.lproj/InfoPlist.strings), so
    /// 「メモ」 finds Notes.app even when this process runs in English.
    private static func localizedNames(ofAppAt path: String) -> [String] {
        let resources = URL(fileURLWithPath: path).appendingPathComponent("Contents/Resources")
        var names: [String] = []
        if let table = NSDictionary(contentsOf: resources.appendingPathComponent("InfoPlist.loctable")) as? [String: [String: Any]] {
            names += table.values.flatMap { [$0["CFBundleDisplayName"], $0["CFBundleName"]].compactMap { $0 as? String } }
        }
        for language in ["ja", "Japanese", "en"] {
            let strings = resources.appendingPathComponent("\(language).lproj/InfoPlist.strings")
            if let table = NSDictionary(contentsOf: strings) as? [String: String] {
                names += [table["CFBundleDisplayName"], table["CFBundleName"]].compactMap { $0 }
            }
        }
        return names
    }

    /// The pressable accessibility element at a screen point, walking up from the hit element to its nearest
    /// pressable ancestor in the target app. Nil when accessibility sees nothing pressable there (a canvas, a
    /// game), when the hit belongs to another app, or when it is a secure field.
    private func pressableElement(at point: CGPoint) -> AXUIElement? {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success,
              var element = hit else { return nil }
        let targetPID = lock.withLock { target?.processIdentifier }
        for _ in 0..<6 {
            var owner: pid_t = 0
            AXUIElementGetPid(element, &owner)
            if let targetPID, owner != targetPID { return nil }
            if string(element, kAXRoleAttribute) == "AXSecureTextField" { return nil }
            var actions: CFArray?
            if AXUIElementCopyActionNames(element, &actions) == .success,
               let names = actions as? [String], names.contains(kAXPressAction as String) { return element }
            guard let parent = attribute(element, kAXParentAttribute) else { return nil }
            element = parent
        }
        return nil
    }

    private func element(_ id: Int) throws -> AXUIElement {
        guard let element = lock.withLock({ elementsByID[id] }) else { throw Failure.element(id) }
        return element
    }

    private func attribute(_ element: AXUIElement?, _ name: String) -> AXUIElement? {
        guard let element else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success, let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func focusedWindow(_ app: AXUIElement) -> AXUIElement? { attribute(app, kAXFocusedWindowAttribute) }

    private func children(_ element: AXUIElement?) -> [AXUIElement] {
        guard let element else { return [] }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private func string(_ element: AXUIElement, _ name: String) -> String {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return "" }
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }

    private func bool(_ element: AXUIElement, _ name: String) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return (value as? NSNumber)?.boolValue
    }

    private func typeCharacters(_ text: String) {
        for scalar in text.utf16 {
            var unit = scalar
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                event?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &unit)
                event?.post(tap: .cghidEventTap)
            }
        }
    }

    static let keyCodes: [String: CGKeyCode] = [
        "return": 36, "enter": 76, "tab": 48, "escape": 53, "space": 49, "delete": 51, "backspace": 51,
        "left": 123, "right": 124, "down": 125, "up": 126,
        "a": 0, "s": 1, "f": 3, "z": 6, "c": 8, "v": 9, "w": 13, "r": 15, "t": 17, "q": 12, "l": 37, "n": 45,
    ]

    private func press(key: String) throws {
        let parts = key.lowercased().replacingOccurrences(of: " ", with: "").split(separator: "+").map(String.init)
        guard let last = parts.last, let code = Self.keyCodes[last] else { throw Failure.action("キー \(key) は使えません") }
        var flags: CGEventFlags = []
        if parts.contains("cmd") { flags.insert(.maskCommand) }
        if parts.contains("shift") { flags.insert(.maskShift) }
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }
}
