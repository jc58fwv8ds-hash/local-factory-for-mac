import AppKit
import ApplicationServices
import Foundation
import HarnessCore

/// Sets the free signing up in Xcode's own GUI when an install needs it (2026-12-16, the user: pressing install must
/// finish the install, profile and team included, with no approval card per step). Deterministic only: elements are
/// found by role and exact label across every window and sheet, never by guessed coordinates. A sign-in sheet, a
/// keychain prompt, or more than one Personal Team stops it with a typed error for the person, and the labels it saw
/// go to the computer-use journal with team identifiers and account names scrubbed out.
struct XcodeSigningRepairer: SigningRepairing {
    private let journal: ComputerUseJournal

    init(journal: ComputerUseJournal = .standard) {
        self.journal = journal
    }

    func repairSigning(_ request: SigningRepairRequest) async throws {
        guard AXIsProcessTrusted() else { throw SigningRepairError.accessibilityPermissionRequired }
        let previous = await MainActor.run { NSWorkspace.shared.frontmostApplication }
        if previous?.bundleIdentifier == "com.apple.loginwindow" {
            throw SigningRepairError.elementNotFound(step: "画面のロック解除")
        }
        let state = State()
        do {
            try await run(request, state: state)
            journal.record(goal: "Xcode無料署名の自動設定", outcome: "完了")
        } catch {
            journal.record(goal: "Xcode無料署名の自動設定",
                           outcome: "失敗: \(error.localizedDescription) / 見えたラベル: \(state.labels.joined(separator: " | "))")
            restoreFocus(previous)
            throw error
        }
        restoreFocus(previous)
    }

    private func restoreFocus(_ app: NSRunningApplication?) {
        guard let app, !app.isTerminated, app.bundleIdentifier != "com.apple.dt.Xcode" else { return }
        app.activate()
    }

    private func run(_ request: SigningRepairRequest, state: State) async throws {
        let deadline = Date().addingTimeInterval(180)
        let pid = try await openXcode(request)
        let containerName = request.containerURL.deletingPathExtension().lastPathComponent
        _ = try await wait(pid: pid, state: state, deadline: deadline, timeout: 120, step: "プロジェクトウィンドウ") { nodes in
            nodes.contains { node in
                node.role == "AXWindow" && (node.label.contains(containerName)
                    || request.targetName.map { node.label.contains($0) } == true)
            }
        }
        try await selectTarget(request, containerName: containerName, pid: pid, state: state, deadline: deadline)
        let tab = try await wait(pid: pid, state: state, deadline: deadline, timeout: 20, step: "Signing & Capabilities") { nodes in
            nodes.contains { $0.label == "Signing & Capabilities" }
        }
        guard let tabNode = tab.first(where: { $0.label == "Signing & Capabilities" }), press(tabNode) else {
            throw SigningRepairError.signingTabNotFound
        }
        try await confirmAutomaticSigning(pid: pid, state: state, deadline: deadline)
        try await selectTeamIfNeeded(pid: pid, state: state, deadline: deadline)
        if await profileUsable(request, seconds: 15) { return }
        try await runInXcode(request, pid: pid, state: state, deadline: deadline)
        let created = await profileUsable(request, seconds: max(5, min(90, deadline.timeIntervalSinceNow)))
        pressMenu(pid: pid, menu: ["Product"], item: ["Stop", "停止"])
        guard created else { throw SigningRepairError.profileNotCreated }
    }

    private func openXcode(_ request: SigningRepairRequest) async throws -> pid_t {
        guard let xcodeURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.dt.Xcode") else {
            throw SigningRepairError.xcodeUnavailable
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        do {
            let app = try await NSWorkspace.shared.open(
                [request.containerURL], withApplicationAt: xcodeURL, configuration: configuration)
            app.activate()
            return app.processIdentifier
        } catch {
            throw SigningRepairError.xcodeUnavailable
        }
    }

    private func selectTarget(_ request: SigningRepairRequest, containerName: String,
                              pid: pid_t, state: State, deadline: Date) async throws {
        let target = request.targetName ?? containerName
        for attempt in 0..<2 {
            let nodes = try? await wait(pid: pid, state: state, deadline: deadline,
                                        timeout: attempt == 0 ? 20 : 30, step: "ターゲット") { nodes in
                nodes.contains { $0.label == target && ["AXCell", "AXRow", "AXStaticText", "AXButton"].contains($0.role) }
            }
            if let node = nodes?.filter({ $0.label == target })
                .sorted(by: { rank($0.role) < rank($1.role) }).first {
                if pressOrAncestor(node) { return }
            }
            // The editor may still show the file navigator: opening the project row brings the target list up.
            if attempt == 0,
               let project = scan(pid: pid, state: state).first(where: { $0.label == containerName }) {
                _ = pressOrAncestor(project)
            }
        }
        throw SigningRepairError.targetNotFound
    }

    private func rank(_ role: String) -> Int {
        ["AXRow": 0, "AXCell": 1, "AXButton": 2].first { $0.key == role }?.value ?? 3
    }

    private func confirmAutomaticSigning(pid: pid_t, state: State, deadline: Date) async throws {
        let nodes = try await wait(pid: pid, state: state, deadline: deadline, timeout: 20,
                                   step: "Automatically manage signing") { nodes in
            nodes.contains { $0.role == "AXCheckBox" && $0.label.contains("Automatically manage signing") }
        }
        guard let box = nodes.first(where: {
            $0.role == "AXCheckBox" && $0.label.contains("Automatically manage signing")
        }) else { throw SigningRepairError.elementNotFound(step: "Automatically manage signing") }
        if isOn(box) { return }
        guard press(box) else { throw SigningRepairError.automaticSigningDisabled }
        try await Task.sleep(for: .milliseconds(800))
        let after = scan(pid: pid, state: state).first {
            $0.role == "AXCheckBox" && $0.label.contains("Automatically manage signing")
        }
        guard let after, isOn(after) else { throw SigningRepairError.automaticSigningDisabled }
    }

    private func isOn(_ node: Node) -> Bool { ["1", "true", "True"].contains(node.value) }

    private func selectTeamIfNeeded(pid: pid_t, state: State, deadline: Date) async throws {
        let nodes = try await wait(pid: pid, state: state, deadline: deadline, timeout: 20, step: "Team") { nodes in
            nodes.contains { teamPopup($0) != nil }
        }
        guard let popup = nodes.compactMap({ teamPopup($0) }).first else {
            throw SigningRepairError.elementNotFound(step: "Team")
        }
        let current = popup.value.trimmingCharacters(in: .whitespaces)
        if !current.isEmpty, current != "None" { return }   // a team is already chosen; never change it
        guard press(popup) else { throw SigningRepairError.elementNotFound(step: "Team") }
        let menu = try await wait(pid: pid, state: state, deadline: deadline, timeout: 10, step: "Teamメニュー") { nodes in
            nodes.contains { $0.role == "AXMenuItem" }
        }
        let items = menu.filter { $0.role == "AXMenuItem" }
        let personal = items.filter { $0.label.contains("(Personal Team)") }
        if personal.count > 1 {
            pressEscape()
            throw SigningRepairError.teamSelectionAmbiguous
        }
        guard let choice = personal.first else {
            pressEscape()
            if items.contains(where: { $0.label.contains("Add an Account") || $0.label.contains("アカウントを追加") }) {
                throw SigningRepairError.signInRequired
            }
            throw SigningRepairError.elementNotFound(step: "Personal Team")
        }
        guard press(choice) else { throw SigningRepairError.elementNotFound(step: "Personal Team") }
        try await Task.sleep(for: .milliseconds(800))
    }

    /// The Team popup of the signing editor: a popup whose label names the team or whose value is the placeholder.
    private func teamPopup(_ node: Node) -> Node? {
        guard node.role == "AXPopUpButton" else { return nil }
        let value = node.value.trimmingCharacters(in: .whitespaces)
        if node.label.contains("Team") || value == "None" || value.contains("(Personal Team)") { return node }
        return nil
    }

    private func profileUsable(_ request: SigningRepairRequest, seconds: TimeInterval) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while true {
            if ProvisioningProfileRenewal.status(bundleIdentifier: request.bundleIdentifier).isUsable { return true }
            if Date() >= end { return false }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private func runInXcode(_ request: SigningRepairRequest, pid: pid_t, state: State, deadline: Date) async throws {
        let nodes = scan(pid: pid, state: state)
        try checkBlockingSheets(nodes)
        // Never run to a simulator or this Mac by mistake: the destination must name the device.
        guard nodes.contains(where: { $0.label.contains(request.deviceName) || $0.value.contains(request.deviceName) }) else {
            throw SigningRepairError.elementNotFound(step: "実行先")
        }
        guard pressMenu(pid: pid, menu: ["Product"], item: ["Run", "実行"]) else {
            throw SigningRepairError.elementNotFound(step: "Product > Run")
        }
    }

    @discardableResult
    private func pressMenu(pid: pid_t, menu: [String], item: [String]) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        guard let menuBar = attribute(app, kAXMenuBarAttribute) else { return false }
        guard let menuItem = children(menuBar).first(where: { menu.contains(string($0, kAXTitleAttribute)) }) else {
            return false
        }
        AXUIElementPerformAction(menuItem, kAXPressAction as CFString)
        let entries = children(menuItem).flatMap { string($0, kAXRoleAttribute) == "AXMenu" ? children($0) : [$0] }
        guard let entry = entries.first(where: { item.contains(string($0, kAXTitleAttribute)) }),
              bool(entry, kAXEnabledAttribute) != false else {
            pressEscape()
            return false
        }
        return AXUIElementPerformAction(entry, kAXPressAction as CFString) == .success
    }

    private func pressEscape() {
        for down in [true, false] {
            CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Observation

    private final class State: @unchecked Sendable {
        var labels: [String] = []
    }

    private struct Node {
        let element: AXUIElement
        let role: String
        let label: String
        let value: String
        let enabled: Bool
        let inSheet: Bool
    }

    /// Polls the whole Xcode tree (every window and sheet, menu items and outlines included) until `ready` holds.
    private func wait(pid: pid_t, state: State, deadline: Date, timeout: TimeInterval, step: String,
                      ready: ([Node]) -> Bool) async throws -> [Node] {
        let end = min(deadline, Date().addingTimeInterval(timeout))
        while true {
            let nodes = scan(pid: pid, state: state)
            try checkBlockingSheets(nodes)
            if ready(nodes) { return nodes }
            if Date() >= end { throw SigningRepairError.timedOut(step: step) }
            try await Task.sleep(for: .milliseconds(500))
        }
    }

    /// A sign-in sheet or a keychain prompt is the person's to answer; the repair stops and says so.
    private func checkBlockingSheets(_ nodes: [Node]) throws {
        let sheet = nodes.filter(\.inSheet)
        guard !sheet.isEmpty else { return }
        let text = sheet.map { $0.label + " " + $0.value }.joined(separator: " ")
        if text.localizedCaseInsensitiveContains("keychain") || text.contains("キーチェーン") {
            throw SigningRepairError.keychainPrompt
        }
        if sheet.contains(where: { $0.role == "AXSecureTextField" })
            || text.localizedCaseInsensitiveContains("sign in") || text.contains("サインイン") {
            throw SigningRepairError.signInRequired
        }
    }

    private func scan(pid: pid_t, state: State) -> [Node] {
        let app = AXUIElementCreateApplication(pid)
        var nodes: [Node] = []
        var queue: [(AXUIElement, Int, Bool)] = windows(app).map { ($0, 0, false) }
        var index = 0
        while index < queue.count, nodes.count < 5_000 {
            let (element, depth, inSheet) = queue[index]; index += 1
            let role = string(element, kAXRoleAttribute)
            let label = [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute]
                .map { string(element, $0) }.first { !$0.isEmpty } ?? ""
            let value = role == "AXSecureTextField" ? "" : string(element, kAXValueAttribute)
            nodes.append(Node(element: element, role: role, label: label, value: value,
                              enabled: bool(element, kAXEnabledAttribute) ?? true, inSheet: inSheet))
            guard depth < 14 else { continue }
            let childInSheet = inSheet || role == "AXSheet" || role == "AXDialog"
            queue.append(contentsOf: children(element).prefix(120).map { ($0, depth + 1, childInSheet) })
        }
        state.labels = Self.sanitizedLabels(nodes.map { $0.label.isEmpty ? $0.value : $0.label })
        return nodes
    }

    /// Labels for the journal, with team identifiers, account names, and addresses scrubbed out.
    static func sanitizedLabels(_ labels: [String]) -> [String] {
        var seen = Set<String>()
        return labels.compactMap { label in
            var text = label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            if text.contains("(Personal Team)") { text = "Personal Team項目" }
            text = text.replacingOccurrences(of: #"[A-Z0-9]{10}"#, with: "〈team〉", options: .regularExpression)
            text = text.replacingOccurrences(of: #"[\w.+-]+@[\w-]+\.[\w.]+"#, with: "〈account〉",
                                             options: .regularExpression)
            text = String(text.prefix(60))
            return seen.insert(text).inserted ? text : nil
        }.prefix(80).map { $0 }
    }

    private func windows(_ app: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success else {
            return [app]
        }
        let windows = value as? [AXUIElement] ?? []
        return windows.isEmpty ? [app] : windows
    }

    private func press(_ node: Node) -> Bool {
        node.enabled && AXUIElementPerformAction(node.element, kAXPressAction as CFString) == .success
    }

    private func pressOrAncestor(_ node: Node) -> Bool {
        var element: AXUIElement? = node.element
        for _ in 0..<5 {
            guard let current = element else { return false }
            if AXUIElementPerformAction(current, kAXPressAction as CFString) == .success { return true }
            if AXUIElementSetAttributeValue(current, kAXSelectedAttribute as CFString, kCFBooleanTrue) == .success,
               ["AXRow", "AXCell"].contains(string(current, kAXRoleAttribute)) { return true }
            element = attribute(current, kAXParentAttribute)
        }
        return false
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success, let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func children(_ element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else {
            return []
        }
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
}
